#!/usr/bin/env python3
"""Check Library synchronization protocol golden vectors.

This is an independent implementation of the canonical padded-base64 and
payload-fingerprint rules in docs/specs/library-sync-protocol.md. It proves
that the checked-in vectors are internally exact; endpoint conformance still
needs runtime evidence against real implementations.
"""

import base64
import hashlib
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
VECTORS = ROOT / "docs" / "specs" / "library-sync-vectors.json"
B64_RE = re.compile(r"^[A-Za-z0-9+/]*={0,2}$")
UUID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-"
    r"[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)


def b64_value(char):
    if "A" <= char <= "Z":
        return ord(char) - 65
    if "a" <= char <= "z":
        return ord(char) - 71
    if "0" <= char <= "9":
        return ord(char) + 4
    if char == "+":
        return 62
    if char == "/":
        return 63
    raise ValueError("not base64")


def canonical_base64(value):
    if len(value) % 4 != 0 or not B64_RE.fullmatch(value):
        return False
    if value.endswith("=="):
        return (b64_value(value[-3]) & 0x0F) == 0
    if value.endswith("="):
        return (b64_value(value[-2]) & 0x03) == 0
    return True


def decode_canonical(value):
    if not canonical_base64(value):
        raise ValueError("not canonical padded base64")
    return base64.b64decode(value.encode("ascii"), validate=True)


def sha256_text(data):
    return hashlib.sha256(data).hexdigest()


def canonical_sync_write(row):
    return json.dumps(
        {
            "v": 2,
            "targetKind": row["targetKind"],
            "targetId": row["targetId"],
            "writeKind": row["writeKind"],
            "baseRevision": row["baseRevision"],
            "ciphertextSha256": row["ciphertextSha256"],
            "manifestId": row["manifestId"],
        },
        separators=(",", ":"),
    )


def canonical_rename(row):
    return json.dumps(
        {
            "v": 1,
            "targetDeviceId": row["targetDeviceId"],
            "ciphertextSha256": row["ciphertextSha256"],
        },
        separators=(",", ":"),
    )


def canonical_revocation(row):
    return json.dumps(
        {
            "v": 1,
            "action": "revoke_device",
            "targetDeviceId": row["targetDeviceId"],
        },
        separators=(",", ":"),
    )


def fail(message):
    raise AssertionError(message)


def check_base64(rows):
    names = set()
    for row in rows:
        name = row.get("name")
        if not name or name in names:
            fail(f"bad or duplicate base64 vector name: {name!r}")
        names.add(name)
        value = row.get("input")
        if not isinstance(value, str):
            fail(f"{name}: input is not a string")
        valid = canonical_base64(value)
        if valid != row.get("valid"):
            fail(f"{name}: expected valid={row.get('valid')}, got {valid}")
        if valid:
            decoded = base64.b64decode(value.encode("ascii"), validate=True).hex()
            if decoded != row.get("decodedHex"):
                fail(f"{name}: decoded bytes differ")
        elif "decodedHex" in row:
            fail(f"{name}: invalid vector carries decodedHex")


def check_uuids(rows):
    for row in rows:
        value = row["input"]
        if not UUID_RE.fullmatch(value):
            fail(f"UUID vector input is not hyphenated UUID text: {value!r}")
        if value.lower() != row["canonical"]:
            fail(f"UUID normalization differs for {value!r}")


def check_fingerprint(row):
    kind = row.get("kind")
    if "ciphertextBase64" in row:
        ciphertext = decode_canonical(row["ciphertextBase64"])
        ciphertext_hash = sha256_text(ciphertext)
        if ciphertext_hash != row.get("ciphertextSha256"):
            fail(f"{kind}: ciphertext digest differs")

    if kind == "syncWrite":
        canonical = canonical_sync_write(row)
    elif kind == "deviceRename":
        canonical = canonical_rename(row)
    elif kind == "deviceRevocation":
        canonical = canonical_revocation(row)
    elif kind == "recoveryEnvelope":
        if row["sha256"] != row["ciphertextSha256"]:
            fail("recovery envelope fingerprint must be the ciphertext digest")
        return
    else:
        fail(f"unknown fingerprint kind: {kind!r}")

    if canonical != row.get("canonicalJson"):
        fail(f"{kind}: canonical JSON differs")
    if sha256_text(canonical.encode("utf-8")) != row.get("sha256"):
        fail(f"{kind}: payload fingerprint differs")


def main():
    try:
        data = json.loads(VECTORS.read_text(encoding="utf-8"))
        if data.get("version") != 1:
            fail("vector file version must be 1")
        check_base64(data.get("canonicalBase64", []))
        check_uuids(data.get("uuidNormalization", []))
        fingerprints = data.get("fingerprints", [])
        if not fingerprints:
            fail("no fingerprint vectors")
        for row in fingerprints:
            check_fingerprint(row)
    except Exception as error:
        print(f"library_sync_vector_test: {error}", file=sys.stderr)
        return 1
    print(
        "library_sync_vector_test: "
        f"{len(data['canonicalBase64'])} base64, "
        f"{len(data['uuidNormalization'])} UUID and "
        f"{len(data['fingerprints'])} fingerprint vectors passed"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
