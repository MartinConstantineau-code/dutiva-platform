#!/usr/bin/env python3
"""Endpoint-neutral DLS1 conformance runner for Library synchronization.

Runs the machine-readable case corpus
`docs/specs/library-sync-conformance-cases.json` against one endpoint
binding and emits a stable JSON report. The runner has no Supabase SDK
dependency: member operations are plain HTTPS/HTTP POSTs, and deployment
bindings are inputs, not protocol semantics.

Profiles:
    reference-local   boots the host-only disposable arrangement from
                      tool/library_sync_reference_fixture.py (scratch
                      PostgreSQL, pinned PostgREST, shape proxy, SigV4 object
                      double, Deno edge handlers from source)

Usage:
    py -3 tool/library_sync_conformance.py --profile reference-local \
        --report temp/library-conformance-report.json [--case <id>]...

A report with only HTTP 2xx results is not conformance evidence: every
expectation — including refusals — is compared exactly, and the report
records each case's stable refusal or durable outcome evidence.

Evidence limits: docs/backend/library-sync-conformance.md section 8. A pass
here is a gate for client integration, not production authorization.
"""

import argparse
import base64
import json
from pathlib import Path
import sys
import uuid
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "docs/specs/library-sync-conformance-cases.json"
sys.path.insert(0, str(ROOT / "tool"))

LABEL_A = base64.b64encode(b"\x41" * 40).decode()
LABEL_B = base64.b64encode(b"\x42" * 40).decode()
RECOVERY = base64.b64encode(b"\x43" * 48).decode()

CASE_UUID_NAMESPACE = uuid.UUID("d151a11c-0000-4a00-9000-d15100000001")


def case_uuid(case_id, name):
    return str(uuid.uuid5(CASE_UUID_NAMESPACE, f"{case_id}:{name}"))


def post_operation(base_url, token, body, timeout=15):
    req = urllib.request.Request(
        base_url + "/",
        data=json.dumps(body).encode(),
        method="POST",
        headers={"content-type": "application/json", "authorization": f"Bearer {token}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as res:
            return res.status, json.loads(res.read()), None
    except urllib.error.HTTPError as err:
        try:
            return err.code, json.loads(err.read()), None
        except Exception:
            return err.code, {}, None
    except Exception as exc:  # transport uncertainty — never a pass
        return None, {}, f"{type(exc).__name__}: {exc}"


def subset_match(expected, actual):
    if isinstance(expected, dict):
        if not isinstance(actual, dict):
            return False
        return all(key in actual and subset_match(value, actual[key]) for key, value in expected.items())
    if isinstance(expected, list):
        return isinstance(actual, list) and len(expected) == len(actual) and all(
            subset_match(e, a) for e, a in zip(expected, actual)
        )
    return expected == actual


class CaseContext:
    def __init__(self, case_id):
        self.case_id = case_id
        self.ops = {}

    def substitute(self, value):
        if not isinstance(value, str) or not value.startswith("$"):
            return value
        if value == "$labelA":
            return LABEL_A
        if value == "$labelB":
            return LABEL_B
        if value == "$recovery":
            return RECOVERY
        if value in ("$deviceA", "$deviceB", "$deviceC"):
            return case_uuid(self.case_id, value[1:])
        if value.startswith("$op"):
            return case_uuid(self.case_id, value[1:])
        raise KeyError(f"unknown substitution {value}")

    def args(self, raw):
        return {key: self.substitute(value) for key, value in raw.items()}


def check_expect(expect, status, body):
    problems = []
    if "status" in expect and status != expect["status"]:
        problems.append(f"status {status} != {expect['status']}")
    if "error" in expect and body.get("error") != expect["error"]:
        problems.append(f"error {body.get('error')!r} != {expect['error']!r}")
    if "body" in expect and not subset_match(expect["body"], body):
        problems.append(f"body {body} missing {expect['body']}")
    return problems


def run_case(case, base_url, token):
    """Execute one manifest case; return its report entry."""
    ctx = CaseContext(case["id"])
    entry = {
        "id": case["id"],
        "section": case["section"],
        "outcome": "pass",
        "evidence": [],
        "problems": [],
    }

    def fail(problem):
        entry["outcome"] = "fail"
        entry["problems"].append(problem)

    for index, step in enumerate(case["steps"]):
        label = f"step{index + 1}"
        if "note" in step:
            entry["evidence"].append({"step": label, "note": step["note"]})
            continue

        if "sql" in step:
            entry["outcome"] = "error"
            entry["problems"].append("sql steps need a fixture control hook this runner invocation lacks")
            return entry

        if "op" in step or "repeat" in step or "mutate" in step:
            if "op" in step:
                action = step["op"]
                args = ctx.args(step.get("args", {}))
            else:
                source = step.get("repeat") or step.get("mutate")
                if source not in ctx.ops:
                    entry["outcome"] = "error"
                    entry["problems"].append(f"{label}: unknown source op {source!r}")
                    return entry
                action, args = ctx.ops[source]
                args = dict(args)
                if "mutate" in step:
                    for key, value in step.get("args", {}).items():
                        args[key] = ctx.substitute(value)
            body_args = dict(args)
            body_args["action"] = action
            status, body, transport = post_operation(base_url, token, body_args)
            evidence = {
                "step": label,
                "action": action,
                "status": status,
                "error": body.get("error"),
            }
            if transport:
                evidence["transportUncertainty"] = transport
                entry["evidence"].append(evidence)
                fail(f"{label}: transport uncertainty {transport} — no response is never a pass")
                continue
            expect = step.get("expect", {})
            problems = check_expect(expect, status, body)
            for key in ("outcome", "registered", "renamed", "revoked", "stored"):
                if key in body:
                    evidence[key] = body[key]
            entry["evidence"].append(evidence)
            for problem in problems:
                fail(f"{label}: {problem}")
            if "op" in step and "save" in step:
                ctx.ops[step["save"]] = (action, args)
            elif "op" in step:
                ctx.ops[f"implicit{index}"] = (action, args)
            continue

        entry["outcome"] = "error"
        entry["problems"].append(f"{label}: unknown step form")
        return entry

    return entry


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", default="reference-local")
    parser.add_argument("--report", required=True)
    parser.add_argument("--case", action="append", default=[])
    args = parser.parse_args()

    if args.profile != "reference-local":
        print(f"unknown profile {args.profile!r}: only reference-local is implemented", file=sys.stderr)
        raise SystemExit(2)

    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    cases = manifest["cases"]
    if args.case:
        wanted = set(args.case)
        cases = [case for case in cases if case["id"] in wanted]
        missing = wanted - {case["id"] for case in cases}
        if missing:
            print(f"unknown case ids: {sorted(missing)}", file=sys.stderr)
            raise SystemExit(2)

    from library_sync_reference_fixture import LibraryFixture

    report = {
        "profile": args.profile,
        "manifestVersion": manifest["version"],
        "protocol": manifest["protocol"],
        "cases": [],
    }
    with LibraryFixture() as fixture:
        binding = fixture.binding()
        report["binding"] = {k: v for k, v in binding.items() if k != "memberToken"}
        for case in cases:
            entry = run_case(case, binding["syncBaseUrl"], fixture.member_token)
            report["cases"].append(entry)

    for case in report["cases"]:
        if case["outcome"] == "pass" and all("note" in e for e in case["evidence"]):
            case["outcome"] = "noted"
    total = len(report["cases"])
    passed = sum(1 for c in report["cases"] if c["outcome"] == "pass")
    failed = sum(1 for c in report["cases"] if c["outcome"] == "fail")
    errored = sum(1 for c in report["cases"] if c["outcome"] == "error")
    noted = sum(1 for c in report["cases"] if c["outcome"] == "noted")
    report["summary"] = {
        "total": total, "pass": passed, "fail": failed, "error": errored, "noted": noted,
    }
    report["ok"] = failed == 0 and errored == 0 and total > 0

    report_path = Path(args.report)
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(report["summary"], sort_keys=True))
    for case in report["cases"]:
        if case["outcome"] != "pass":
            print(f"{case['outcome'].upper()} {case['id']}: {'; '.join(case['problems'])}")
    raise SystemExit(0 if report["ok"] else 1)


if __name__ == "__main__":
    main()
