#!/usr/bin/env python3
"""Mutation-sensitive tests for the cross-product isolation guard."""
import plistlib
import unittest
from pathlib import Path

from check_cross_product_isolation import (
    android_product_errors,
    check_tree,
    ios_bundle_errors,
    ios_entitlement_errors,
    ios_project_errors,
    web_core_errors,
    web_service_worker_errors,
    wellness_own_server_errors,
)

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = '<manifest xmlns:android="http://schemas.android.com/apk/res/android" />'


class CrossProductIsolationTest(unittest.TestCase):
    def test_live_source_tree_passes(self):
        self.assertEqual([], check_tree(ROOT))

    def test_android_shared_user_id_is_rejected(self):
        bad = MANIFEST.replace(' />', ' android:sharedUserId="ca.dutiva.shared" />')
        errors = android_product_errors(
            'invest',
            'applicationId = "ca.dutiva.invest"',
            {'android/app/src/main/AndroidManifest.xml': bad},
        )
        self.assertTrue(any('sharedUserId' in error for error in errors), errors)

    def test_android_wrong_or_extra_application_id_is_rejected(self):
        for gradle in (
            'applicationId = "ca.dutiva.wellness"',
            'applicationId = "ca.dutiva.invest"\napplicationId = "ca.dutiva.invest"',
            '',
        ):
            with self.subTest(gradle=gradle):
                self.assertTrue(
                    android_product_errors('invest', gradle, {'android/app/src/main/AndroidManifest.xml': MANIFEST})
                )

    def test_ios_shared_keychain_and_app_group_are_rejected(self):
        for key in ('keychain-access-groups', 'com.apple.security.application-groups'):
            with self.subTest(key=key):
                data = plistlib.dumps({key: ['ca.dutiva.shared']})
                self.assertTrue(ios_entitlement_errors('invest', 'Runner.entitlements', data))

    def test_ios_associated_domains_and_push_remain_allowed(self):
        data = plistlib.dumps({
            'com.apple.developer.associated-domains': ['applinks:invest.dutiva.ca'],
            'aps-environment': 'development',
        })
        self.assertEqual([], ios_entitlement_errors('invest', 'Runner.entitlements', data))

    def test_ios_bundle_id_mutations_are_rejected(self):
        source = (ROOT / 'apps/invest/ios/Runner.xcodeproj/project.pbxproj').read_text(encoding='utf-8')
        self.assertEqual([], ios_bundle_errors('invest', source))
        foreign = source.replace('ca.dutiva.dutivaInvest;', 'ca.dutiva.dutivaWellness;')
        self.assertTrue(ios_bundle_errors('invest', foreign))
        missing = source.replace('ca.dutiva.dutivaInvest;', 'ca.dutiva.dutivaInvest.RunnerTests;')
        self.assertTrue(ios_bundle_errors('invest', missing))

    def test_ios_project_capability_marker_is_rejected(self):
        self.assertTrue(ios_project_errors('invest', 'com.apple.KeychainSharing = enabled;'))

    def test_browser_vault_product_binding_mutations_are_rejected(self):
        source = (ROOT / 'apps/invest/lib/web_core.dart').read_text(encoding='utf-8')
        self.assertEqual([], web_core_errors('invest', source))
        for bad in (
            source.replace("const webVaultName = 'invest';", "const webVaultName = 'wellness';"),
            source.replace('name: webVaultName,', "name: 'wellness',"),
        ):
            with self.subTest(bad=bad[:100]):
                self.assertTrue(web_core_errors('invest', bad))

    def test_service_worker_product_cache_mutations_are_rejected(self):
        source = (ROOT / 'apps/invest/web/sw.js').read_text(encoding='utf-8')
        self.assertEqual([], web_service_worker_errors('invest', source))
        bad = source.replace("'dutiva-invest-' + VERSION", "'dutiva-wellness-' + VERSION")
        self.assertTrue(web_service_worker_errors('invest', bad))

    def test_wellness_own_server_vault_must_stay_product_prefixed(self):
        source = (ROOT / 'apps/wellness/lib/own_server.dart').read_text(encoding='utf-8')
        self.assertEqual([], wellness_own_server_errors(source))
        bad = source.replace("'wellness-${serverTag(own.url)}'", "'member-${serverTag(own.url)}'")
        self.assertTrue(wellness_own_server_errors(bad))


if __name__ == '__main__':
    unittest.main(verbosity=2)
