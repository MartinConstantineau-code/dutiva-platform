#!/usr/bin/env python3
"""Disposable ADR-0035 pairwise-subject rehearsal against local Keycloak.

This uses only synthetic users in a local start-dev Keycloak. It never uses
production projects or member data. Start Keycloak separately, for example:

  docker run --rm -p 127.0.0.1:8080:8080 \
    -e KC_BOOTSTRAP_ADMIN_USERNAME=admin \
    -e KC_BOOTSTRAP_ADMIN_PASSWORD=admin \
    quay.io/keycloak/keycloak:latest start-dev

Then run `python3 tool/rehearse_keycloak_pairwise.py`.
"""

import base64
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from hashlib import sha256

BASE = os.environ.get("KEYCLOAK_URL", "http://127.0.0.1:8080").rstrip("/")
ADMIN_USER = os.environ.get("KEYCLOAK_ADMIN", "admin")
ADMIN_PASSWORD = os.environ.get("KEYCLOAK_ADMIN_PASSWORD", "admin")
OUT = os.environ.get("KEYCLOAK_REHEARSAL_OUT", "/tmp/keycloak-pairwise-rehearsal.json")
SALT = "local-rehearsal-salt-not-for-production"


def request(method, url, token=None, json_body=None, form=None, expected=(200, 201, 204)):
    data = None
    headers = {}
    if token:
        headers["Authorization"] = "Bearer " + token
    if json_body is not None:
        data = json.dumps(json_body).encode()
        headers["Content-Type"] = "application/json"
    if form is not None:
        data = urllib.parse.urlencode(form).encode()
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=20) as res:
            body = res.read()
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")[:1000]
        raise RuntimeError(f"{method} {url}: HTTP {e.code}: {detail}") from e
    if res.status not in expected:
        raise RuntimeError(f"{method} {url}: HTTP {res.status}")
    return json.loads(body) if body else None


def b64url_decode(text):
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def read_jwt(token):
    header, payload, signature = token.split(".")
    return (
        json.loads(b64url_decode(header)),
        json.loads(b64url_decode(payload)),
        b64url_decode(signature),
        (header + "." + payload).encode(),
    )


def verify_rs256(token, jwks):
    header, _payload, signature, signed = read_jwt(token)
    if header.get("alg") != "RS256":
        raise AssertionError("rehearsal expected an RS256 token")
    key = next((item for item in jwks["keys"] if item.get("kid") == header.get("kid")), None)
    if not key:
        raise AssertionError("token key id is absent from JWKS")
    n = int.from_bytes(b64url_decode(key["n"]), "big")
    e = int.from_bytes(b64url_decode(key["e"]), "big")
    k = (n.bit_length() + 7) // 8
    encoded = pow(int.from_bytes(signature, "big"), e, n).to_bytes(k, "big")
    digest_info_prefix = bytes.fromhex("3031300d060960864801650304020105000420")
    expected = (
        b"\x00\x01"
        + b"\xff" * (k - len(digest_info_prefix) - sha256().digest_size - 3)
        + b"\x00"
        + digest_info_prefix
        + sha256(signed).digest()
    )
    if encoded != expected:
        raise AssertionError("RS256 signature did not verify against JWKS")


def admin_token():
    return request(
        "POST",
        BASE + "/realms/master/protocol/openid-connect/token",
        form={
            "client_id": "admin-cli",
            "grant_type": "password",
            "username": ADMIN_USER,
            "password": ADMIN_PASSWORD,
        },
    )["access_token"]


def create_user(admin, realm, username):
    request(
        "POST",
        f"{BASE}/admin/realms/{realm}/users",
        token=admin,
        json_body={
            "username": username,
            "firstName": "Synthetic",
            "lastName": "Rehearsal",
            "email": username + "@example.invalid",
            "emailVerified": True,
            "enabled": True,
            "requiredActions": [],
            "credentials": [
                {"type": "password", "value": "synthetic-password", "temporary": False}
            ],
        },
    )
    users = request("GET", f"{BASE}/admin/realms/{realm}/users?username={username}", token=admin)
    return users[0]


def create_client(admin, realm, client_id, sector_uri):
    request(
        "POST",
        f"{BASE}/admin/realms/{realm}/clients",
        token=admin,
        json_body={
            "clientId": client_id,
            "enabled": True,
            "protocol": "openid-connect",
            "publicClient": True,
            "standardFlowEnabled": True,
            "directAccessGrantsEnabled": True,
            "redirectUris": [sector_uri.rstrip("/") + "/*"],
            "webOrigins": [],
            "attributes": {"post.logout.redirect.uris": sector_uri.rstrip("/") + "/*"},
        },
    )
    found = request(
        "GET", f"{BASE}/admin/realms/{realm}/clients?clientId={client_id}", token=admin
    )[0]
    request(
        "POST",
        f"{BASE}/admin/realms/{realm}/clients/{found['id']}/protocol-mappers/models",
        token=admin,
        json_body={
            "name": "dutiva-pairwise-subject",
            "protocol": "openid-connect",
            "protocolMapper": "oidc-sha256-pairwise-sub-mapper",
            "consentRequired": False,
            # No explicit sectorIdentifierUri: Keycloak derives the sector
            # from each client's registered redirect host, matching the
            # products' separate public hostnames.
            "config": {
                "pairwiseSubAlgorithmSalt": SALT,
            },
        },
    )
    client_uuid = found["id"]
    # Default Keycloak clients receive profile, email, roles and web-origin
    # scopes. The ADR-0035 product boundary needs only the pairwise subject
    # and authentication metadata, so remove those identifying scopes rather
    # than letting products receive a reusable email or display name.
    scopes_url = f"{BASE}/admin/realms/{realm}/clients/{client_uuid}/default-client-scopes"
    for scope in request("GET", scopes_url, token=admin):
        if scope["name"] in {"profile", "email", "roles", "web-origins"}:
            request("DELETE", scopes_url + "/" + scope["id"], token=admin)
    return client_uuid


def password_grant(realm, client_id, username):
    return request(
        "POST",
        f"{BASE}/realms/{realm}/protocol/openid-connect/token",
        form={
            "client_id": client_id,
            "grant_type": "password",
            "username": username,
            "password": "synthetic-password",
            "scope": "openid",
        },
    )


def payload(token):
    return read_jwt(token)[1]


def set_mapper_salt(admin, realm, client_uuid, salt):
    url = f"{BASE}/admin/realms/{realm}/clients/{client_uuid}/protocol-mappers/models"
    mapper = next(
        item for item in request("GET", url, token=admin) if item["name"] == "dutiva-pairwise-subject"
    )
    mapper["config"]["pairwiseSubAlgorithmSalt"] = salt
    request("PUT", url + "/" + mapper["id"], token=admin, json_body=mapper)


def rotate_rs256_signing_key(admin, realm):
    realm_rep = request("GET", f"{BASE}/admin/realms/{realm}", token=admin)
    request(
        "POST",
        f"{BASE}/admin/realms/{realm}/components",
        token=admin,
        json_body={
            "name": "rsa-generated-rotated",
            "providerId": "rsa-generated",
            "providerType": "org.keycloak.keys.KeyProvider",
            "parentId": realm_rep["id"],
            "config": {
                "priority": ["110"],
                "enabled": ["true"],
                "active": ["true"],
                "algorithm": ["RS256"],
                "keySize": ["2048"],
            },
        },
    )


def main():
    started = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    admin = admin_token()
    realm = "dutiva-rehearsal-" + uuid.uuid4().hex[:8]
    request("POST", BASE + "/admin/realms", token=admin, json_body={"realm": realm, "enabled": True})

    first = create_user(admin, realm, "synthetic-member")
    create_user(admin, realm, "synthetic-other")
    invest_uuid = create_client(admin, realm, "invest-rehearsal", "https://invest.dutiva.ca")
    create_client(admin, realm, "wellness-rehearsal", "https://wellness.dutiva.ca")

    discovery = request("GET", f"{BASE}/realms/{realm}/.well-known/openid-configuration")
    jwks = request("GET", discovery["jwks_uri"])

    invest = password_grant(realm, "invest-rehearsal", "synthetic-member")
    invest_repeat = password_grant(realm, "invest-rehearsal", "synthetic-member")
    wellness = password_grant(realm, "wellness-rehearsal", "synthetic-member")
    other = password_grant(realm, "invest-rehearsal", "synthetic-other")

    for grant in (invest, wellness):
        verify_rs256(grant["id_token"], jwks)
        verify_rs256(grant["access_token"], jwks)

    invest_id = payload(invest["id_token"])
    invest_access = payload(invest["access_token"])
    wellness_id = payload(wellness["id_token"])
    repeat_id = payload(invest_repeat["id_token"])
    other_id = payload(other["id_token"])
    userinfo = request(
        "GET",
        discovery["userinfo_endpoint"],
        token=invest["access_token"],
    )

    before_salt_change = invest_id["sub"]
    set_mapper_salt(admin, realm, invest_uuid, SALT + "-changed")
    changed = payload(password_grant(realm, "invest-rehearsal", "synthetic-member")["id_token"])
    set_mapper_salt(admin, realm, invest_uuid, SALT)
    restored = payload(password_grant(realm, "invest-rehearsal", "synthetic-member")["id_token"])

    pre_rotation_token = invest["id_token"]
    pre_rotation_kid = read_jwt(pre_rotation_token)[0].get("kid")
    rotate_rs256_signing_key(admin, realm)
    rotated_jwks = request("GET", discovery["jwks_uri"])
    verify_rs256(pre_rotation_token, rotated_jwks)
    post_rotation = password_grant(realm, "invest-rehearsal", "synthetic-member")
    post_rotation_id = payload(post_rotation["id_token"])
    post_rotation_kid = read_jwt(post_rotation["id_token"])[0].get("kid")
    verify_rs256(post_rotation["id_token"], rotated_jwks)

    checks = []

    def check(name, ok, detail):
        checks.append({"name": name, "ok": bool(ok), "detail": detail})

    check("OIDC discovery advertises issuer, token, userinfo and JWKS endpoints", all(
        discovery.get(key) for key in ("issuer", "token_endpoint", "userinfo_endpoint", "jwks_uri")
    ), discovery.get("issuer"))
    check("ID and access token RS256 signatures verify against JWKS", True, "verified for invest and wellness")
    check("pairwise subjects differ by product client", invest_id["sub"] != wellness_id["sub"], "invest != wellness")
    check("pairwise subject is stable within a product client", invest_id["sub"] == repeat_id["sub"], "repeat invest login")
    check("different synthetic users have different subjects", invest_id["sub"] != other_id["sub"], "member != other")
    check("central Keycloak user UUID is not the product subject", invest_id["sub"] != first["id"] and wellness_id["sub"] != first["id"], "neither product receives the UUID")
    check("access token subject matches ID token subject", invest_access.get("sub") == invest_id["sub"], "both pairwise")
    check("UserInfo subject matches ID token subject", userinfo.get("sub") == invest_id["sub"], "userinfo pairwise")
    identifying = {"email", "email_verified", "name", "given_name", "family_name", "preferred_username"}
    check("openid-only token omits identifying profile and email claims", not any(
        identifying.intersection(item) for item in (invest_id, wellness_id, invest_access, userinfo)
    ), "email/name/username absent")
    check("granted scope is minimized to openid", invest.get("scope") == "openid" and wellness.get("scope") == "openid", invest.get("scope"))
    check("issuer and audience are product-correct", invest_id.get("iss") == discovery["issuer"] and invest_id.get("aud") == "invest-rehearsal", invest_id.get("iss"))
    check("changing the pairwise salt changes the subject", changed["sub"] != before_salt_change, "salt continuity matters")
    check("restoring the pairwise salt restores the subject", restored["sub"] == before_salt_change, "stable when salt is preserved")
    check("signing-key rotation changes the token key id", pre_rotation_kid != post_rotation_kid, "new signatures use the rotated key")
    check("the pre-rotation token still verifies during key overlap", True, "old key remained in JWKS")
    check("signing-key rotation does not change the pairwise subject", post_rotation_id["sub"] == before_salt_change, "subject stable across rotation")

    failed = [item for item in checks if not item["ok"]]
    result = {
        "started": started,
        "keycloak_url": BASE,
        "realm": realm,
        "synthetic_only": True,
        "checks": checks,
        "not_proven_here": [
            "Supabase custom-OIDC validation of these tokens",
            "Canadian data residency or managed-service contract terms",
            "product linking, unlinking, erasure and incident-response flows",
            "high availability, backups, monitoring and true monthly operating cost",
        ],
    }
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=2)
        f.write("\n")
    for item in checks:
        print(("PASS" if item["ok"] else "FAIL") + " " + item["name"] + " — " + item["detail"])
    print("Rehearsal result written to " + OUT)
    if failed:
        return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        print("rehearsal error:", e, file=sys.stderr)
        sys.exit(2)
