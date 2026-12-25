"""Deployment-auth boundary checks for public and in-band edge functions."""
import unittest
from pathlib import Path

from edge_config import ROOT, function_sections, missing_false

HR_FALSE = [
    "beta-cohort-status",
    "candidate-job-agent",
    "create-beta-signup",
    "create-public-support-ticket",
    "delete-personal-account",
    "inbound-email",
    "integration-webhook",
    "monitor-law-changes",
    "notify-signing-status",
    "organization-deletion-notify",
    "policy-review-scheduler",
    "purge-organizations",
    "record-score-snapshots",
    "report-error",
    "resend-webhook",
    "send-law-updates",
    "send-signing-invite",
    "signing-reminder-scheduler",
    "stripe-webhook",
    "support-analytics-event",
    "support-attachment-scan",
    "support-call-scheduler",
    "support-notify",
]

HR_MEMBER_JWT = [
    "advisor-agent-action",
    "advisor-chat",
    "advisor-safety-event",
    "candidate-ai",
    "create-advisor-pack-checkout",
    "create-checkout-session",
    "create-portal-session",
    "create-support-ticket",
    "export-audit-trail",
    "record-export",
    "send-org-invite",
    "set-service-status",
    "support-agent-action",
    "support-attachment-action",
    "support-confirm-call",
    "support-firstline",
    "workspace-integration",
]

CASES = {
    "press": (["press-ai", "press-desk", "press-file"], []),
    "ops": (["ops-ai", "ops-sweep"], []),
    "invest": (
        ["invest-bot", "invest-invite", "invest-sweep-health"],
        ["invest-ai"],
    ),
    "wellness": (
        ["portal-account", "community-moderate", "portal-notify"],
        ["community-review", "community-submit", "mira-chat", "portal-embed", "portal-voice"],
    ),
    "hr": (HR_FALSE, HR_MEMBER_JWT),
    "library": (["library-sweep"], ["library-storage", "library-sync"]),
}


class BackendEdgeConfigTest(unittest.TestCase):
    def test_every_function_has_a_reviewed_gateway_auth_boundary(self):
        for product, (in_band, member_jwt) in CASES.items():
            with self.subTest(product=product):
                root = ROOT / "backends" / product / "supabase"
                function_root = root / "functions"
                actual = sorted(
                    path.name
                    for path in function_root.iterdir()
                    if path.is_dir() and path.name not in {"_shared", "node_modules"}
                )
                self.assertEqual(sorted([*in_band, *member_jwt]), actual)
                config = root / "config.toml"
                self.assertEqual([], missing_false(config, in_band))
                sections = function_sections(config)
                stale = sorted(name for name in sections if name not in actual)
                self.assertEqual([], stale)

    def test_library_sign_in_email_carries_a_bilingual_code(self):
        root = ROOT / "backends" / "library" / "supabase"
        config = (root / "config.toml").read_text(encoding="utf-8")
        self.assertIn("[auth.email.template.magic_link]", config)
        self.assertIn('content_path = "./supabase/templates/magic_link.html"', config)
        template = (root / "templates" / "magic_link.html").read_text(encoding="utf-8")
        self.assertIn("{{ .Token }}", template)
        self.assertNotIn("{{ .ConfirmationURL }}", template)
        self.assertNotIn("<a", template.lower())
        self.assertIn("Your sign-in code is:", template)
        self.assertIn("Votre code de connexion est :", template)


if __name__ == "__main__":
    unittest.main()
