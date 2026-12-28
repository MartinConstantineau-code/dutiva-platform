#!/usr/bin/env python3
"""Provision one bootstrap DLP1 pairing secret without storing plaintext."""
import argparse
import base64
import hashlib
import os
import re
import secrets
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database-uri", default=os.environ.get("LIBRARY_PG_ADMIN_URL"))
    parser.add_argument("--member-id", required=True)
    parser.add_argument("--expires-minutes", type=int, default=10)
    args = parser.parse_args()
    if not args.database_uri:
        raise SystemExit("pass --database-uri or set LIBRARY_PG_ADMIN_URL")
    if not re.fullmatch(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", args.member_id):
        raise SystemExit("member id must be a lowercase UUID")
    if not 1 <= args.expires_minutes <= 24 * 60:
        raise SystemExit("expiry must be between 1 minute and 24 hours")

    secret = secrets.token_bytes(20)
    encoded = base64.b32encode(secret).decode().rstrip("=")
    pairing_text = "DLP1-" + "-".join(encoded[index:index + 4] for index in range(0, 32, 4))
    pairing_hash = hashlib.sha256(secret).hexdigest()
    subprocess.run(
        [
            "psql",
            args.database_uri,
            "-v",
            "ON_ERROR_STOP=1",
            "-q",
            "-c",
            "select public.library_portable_provision_pairing("
            f"'{args.member_id}', '{pairing_hash}', now() + interval '{args.expires_minutes} minutes');",
        ],
        check=True,
        stdout=subprocess.DEVNULL,
    )
    print("DLP1 bootstrap pairing secret (shown once):")
    print(pairing_text)
    print(f"member: {args.member_id}")
    print(f"expires: about {args.expires_minutes} minutes from now")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
