#!/usr/bin/env python3
"""Synthetic ADR-0035 account-link lifecycle rehearsal for local Keycloak.

Uses a mock product verifier and disposable synthetic realm/users only. Run a
local start-dev Keycloak as documented in rehearse_keycloak_pairwise.py first.
"""

import json
import time
import urllib.error

from rehearse_keycloak_pairwise import (
    BASE,
    OUT,
    admin_token,
    create_client,
    create_user,
    password_grant,
    payload,
    request,
)

import uuid


class MockProduct:
    def __init__(self, client_id):
        self.client_id = client_id
        self.links = {}
        self.accounts = {"local-member": {"erased": False}}

    def validate(self, grant):
        claims = payload(grant["id_token"])
        identifying = {"email", "email_verified", "name", "given_name", "family_name", "preferred_username", "oid"}
        return claims.get("aud") == self.client_id and claims.get("sub") and not identifying.intersection(claims)

    def link(self, local_user, grant):
        if not self.validate(grant):
            return "invalid"
        sub = payload(grant["access_token"])["sub"]
        existing = self.links.get(sub)
        if existing == local_user:
            return "idempotent"
        if existing:
            return "collision"
        self.links[sub] = local_user
        return "linked"

    def sign_in(self, grant):
        if not self.validate(grant):
            return None
        return self.links.get(payload(grant["access_token"])["sub"])

    def unlink_subject(self, grant):
        if self.validate(grant):
            self.links.pop(payload(grant["access_token"])["sub"], None)

    def erase_account(self, grant):
        self.unlink_subject(grant)
        self.accounts["local-member"]["erased"] = True


def direct_grant(realm, client_id, scope="openid"):
    body = {
        "client_id": client_id,
        "grant_type": "password",
        "username": "synthetic-member",
        "password": "synthetic-password",
        "scope": scope,
    }
    return request(
        "POST",
        f"{BASE}/realms/{realm}/protocol/openid-connect/token",
        form=body,
    )


def main():
    admin = admin_token()
    realm = "dutiva-link-rehearsal-" + uuid.uuid4().hex[:8]
    request("POST", BASE + "/admin/realms", token=admin, json_body={"realm": realm, "enabled": True})
    central = create_user(admin, realm, "synthetic-member")
    create_client(admin, realm, "product-a-rehearsal", "https://a.example.invalid")
    create_client(admin, realm, "product-b-rehearsal", "https://b.example.invalid")

    product_a = MockProduct("product-a-rehearsal")
    product_b = MockProduct("product-b-rehearsal")
    grant_a = direct_grant(realm, "product-a-rehearsal")
    grant_b = direct_grant(realm, "product-b-rehearsal")
    try:
        scoped = direct_grant(realm, "product-a-rehearsal", "openid profile email")
        scope_detail = scoped.get("scope")
    except Exception:
        scoped = None
        scope_detail = "profile/email scope request rejected"

    checks = []

    def check(name, ok, detail):
        checks.append({"name": name, "ok": bool(ok), "detail": detail})

    first_link = product_a.link("local-member", grant_a)
    retry_link = product_a.link("local-member", grant_a)
    collision = product_a.link("other-local-member", grant_a)
    check("first product link succeeds", first_link == "linked", first_link)
    check("link retry is idempotent", retry_link == "idempotent", retry_link)
    check("same pairwise subject cannot link another local account", collision == "collision", collision)
    check("linked federated sign-in resolves the local account", product_a.sign_in(grant_a) == "local-member", "pairwise subject lookup")
    check("second product accepts the same person with a different subject", product_b.link("local-member", grant_b) == "linked" and payload(grant_a["id_token"])["sub"] != payload(grant_b["id_token"])["sub"], "sub-A != sub-B")
    check("product A token cannot replay into product B", not product_b.validate(grant_a), "audience rejection")
    check("scope creep is rejected or still omits identifying claims", scoped is None or (product_a.validate(scoped) and scoped.get("scope") == "openid"), scope_detail)

    product_a.unlink_subject(grant_a)
    check("product unlink removes federated resolution", product_a.sign_in(grant_a) is None, "requires explicit relink")
    check("relinking remains an explicit gesture", product_a.link("local-member", grant_a) == "linked", "explicit relink")

    try:
        consents = request("GET", f"{BASE}/admin/realms/{realm}/users/{central['id']}/consents", token=admin)
    except Exception as e:
        consents = None
        consent_detail = "admin consent endpoint unavailable"
    else:
        consent_detail = f"{len(consents)} consent records visible"
    check("provider exposes a manageable consent/link record", bool(consents), consent_detail)

    product_a.erase_account(grant_a)
    check("product erasure removes local account and pairwise link", product_a.sign_in(grant_a) is None and product_a.accounts["local-member"]["erased"], "product-scoped only")

    request("DELETE", f"{BASE}/admin/realms/{realm}/users/{central['id']}", token=admin)
    try:
        direct_grant(realm, "product-a-rehearsal")
        erased_login_works = True
    except Exception:
        erased_login_works = False
    check("whole central-identity erasure stops new federated sign-in", not erased_login_works, "central user deleted")
    check("central erasure does not cascade into the mock product", product_b.accounts["local-member"]["erased"] is False, "product B untouched")

    result = {
        "started": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "realm": realm,
        "synthetic_only": True,
        "checks": checks,
        "interpretation": [
            "The mock proves product-side linking, replay and minimization rules.",
            "Direct grants do not prove browser consent revocation; the provider link-lifecycle mechanism remains open unless manageable consent records appear.",
        ],
    }
    out = OUT.replace("pairwise", "lifecycle")
    with open(out, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=2)
        f.write("\n")
    for item in checks:
        print(("PASS" if item["ok"] else "FAIL") + " " + item["name"] + " — " + item["detail"])
    print("Rehearsal result written to " + out)
    return 1 if any(not item["ok"] for item in checks) else 0


if __name__ == "__main__":
    raise SystemExit(main())
