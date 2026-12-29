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


CONFORMANCE = ROOT / "docs" / "specs" / "library-sync-conformance-cases.json"
ADVERSARIAL = ROOT / "docs" / "specs" / "library-sync-adversarial-matrix.json"


def check_conformance_manifest():
    """Static structural validation of the conformance case corpus.

    This is not conformance evidence — the live runner is. It keeps the
    manifest machine-checkable and free of drift in the shapes the runner
    depends on, so a broken manifest fails fast in gates instead of
    confusing a live run.
    """
    data = json.loads(CONFORMANCE.read_text(encoding="utf-8"))
    if data.get("version") != 1:
        fail("conformance manifest version must be 1")
    cases = data.get("cases")
    if not isinstance(cases, list) or not cases:
        fail("conformance manifest has no cases")
    ids = set()
    for case in cases:
        case_id = case.get("id")
        if not case_id or case_id in ids:
            fail(f"bad or duplicate case id: {case_id!r}")
        ids.add(case_id)
        if not re.fullmatch(r"[a-z0-9]+(\.[a-z0-9-]+)+", case_id):
            fail(f"case id is not dotted-lowercase: {case_id!r}")
        if not isinstance(case.get("protocolSection"), str) or not case["protocolSection"]:
            fail(f"{case_id}: missing protocol section")
        capabilities = case.get("capabilities")
        if not isinstance(capabilities, list) or not all(
            isinstance(capability, str) and capability for capability in capabilities
        ):
            fail(f"{case_id}: capabilities must be a list of non-empty strings")
        if not isinstance(case.get("summary"), str) or not case["summary"]:
            fail(f"{case_id}: missing summary")
        depends = case.get("dependsOn")
        if not isinstance(depends, list) or not all(isinstance(dep, str) for dep in depends):
            fail(f"{case_id}: dependsOn must be a list of case ids")
    for case in cases:
        for dep in case.get("dependsOn", []):
            if dep not in ids:
                fail(f"{case['id']}: depends on unknown case {dep!r}")
            if dep == case["id"]:
                fail(f"{case['id']}: depends on itself")
    # dependencies must be acyclic: repeated relaxation reaches a fixed point
    # only when no cycle exists
    order = {case_id: 0 for case_id in ids}
    for _ in range(len(ids) + 1):
        moved = False
        for case in cases:
            depth = max(
                [order[dep] + 1 for dep in case.get("dependsOn", [])] or [0]
            )
            if depth != order[case["id"]]:
                order[case["id"]] = depth
                moved = True
        if not moved:
            break
    else:
        fail("case dependencies are cyclic")
    if any(order[case["id"]] >= len(ids) for case in cases):
        fail("case dependencies are cyclic")
    return len(cases)


def check_conformance_pg_override():
    runner = (ROOT / "tool" / "library_sync_conformance.py").read_text(encoding="utf-8")
    required = [
        'if os.environ.get("DUTIVA_PG_BIN"):',
        'os.environ["PATH"] = _pg_bin_dir + os.pathsep + os.environ.get("PATH", "")',
        "portable migrations, pairing provisioning, the reference shape",
    ]
    for fragment in required:
        if fragment not in runner:
            fail("conformance runner does not propagate DUTIVA_PG_BIN to child psql users")


def check_adversarial_matrix(case_ids):
    """Static structural validation of the adversarial detection matrix.

    Keeps the matrix machine-checkable and drift-free against the conformance
    manifest: anchor detections must reference real corpus cases, modes must
    match the harness implementation, and stated-limit entries must carry
    their honesty fields. Not adversarial evidence itself — the live harness
    is.
    """
    data = json.loads(ADVERSARIAL.read_text(encoding="utf-8"))
    if data.get("version") != 1:
        fail("adversarial matrix version must be 1")
    misordering = data.get("misordering")
    if not isinstance(misordering, dict) or not misordering:
        fail("adversarial matrix has no misordering modes")
    expected_modes = {"reverse-feed-rows", "reuse-feed-revisions", "false-completion", "rewrite-conflict"}
    if set(misordering) != expected_modes:
        fail(f"adversarial matrix modes drifted: {sorted(misordering)}")
    for mode, entry in misordering.items():
        if not isinstance(entry.get("violation"), str) or not entry["violation"]:
            fail(f"{mode}: missing violation description")
        if entry.get("corpusMustDetect") is not True:
            fail(f"{mode}: corpusMustDetect must be true")
        anchors = entry.get("anchorDetections")
        if not isinstance(anchors, list) or not anchors:
            fail(f"{mode}: anchorDetections must be a non-empty list")
        for anchor in anchors:
            if anchor not in case_ids:
                fail(f"{mode}: anchor {anchor!r} is not a conformance corpus case")
        if not isinstance(entry.get("anchorRationale"), str) or not entry["anchorRationale"]:
            fail(f"{mode}: missing anchor rationale")
        if entry.get("harnessErrorsAllowed") is not False:
            fail(f"{mode}: harnessErrorsAllowed must be false")
    stated = data.get("statedLimits")
    if not isinstance(stated, dict) or not stated:
        fail("adversarial matrix has no stated limits")
    for name, entry in stated.items():
        for field in ("violationClass", "statement", "hardeningPath"):
            if not isinstance(entry.get(field), str) or not entry[field]:
                fail(f"statedLimits.{name}: missing {field}")
        if "pass" in entry["statement"][:200] and "not a pass" not in entry["statement"]:
            fail(f"statedLimits.{name}: statement must not convert the limit into a pass")
    return len(misordering), len(stated)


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
        case_count = check_conformance_manifest()
        check_conformance_pg_override()
        case_ids = {case["id"] for case in json.loads(CONFORMANCE.read_text(encoding="utf-8"))["cases"]}
        mode_count, limit_count = check_adversarial_matrix(case_ids)
    except Exception as error:
        print(f"library_sync_vector_test: {error}", file=sys.stderr)
        return 1
    print(
        "library_sync_vector_test: "
        f"{len(data['canonicalBase64'])} base64, "
        f"{len(data['uuidNormalization'])} UUID and "
        f"{len(data['fingerprints'])} fingerprint vectors passed; "
        f"{case_count} conformance cases structurally valid; PostgreSQL override propagation present; "
        f"{mode_count} adversarial modes and {limit_count} stated limits valid"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
