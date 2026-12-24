#!/usr/bin/env python3
"""Remote/Supabase feature-gate parity regression guard.

A trait default that answers Offline is useful in a fake remote, never in the
real Supabase adapter. Compile checks cannot tell whether a product build used
the concrete implementation or that default: both typecheck. This guard scans
the trait and the real implementation before tests and requires identical cfg
gates for every implemented shared method.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REMOTE = ROOT / "core/dutiva-core/src/remote.rs"
SUPABASE = ROOT / "core/dutiva-core/src/supabase.rs"
FN = re.compile(r"\s*fn\s+([A-Za-z0-9_]+)")
OFFLINE = re.compile(r"Err\(\s*(?:crate::)?(?:error::)?CoreError::Offline")


def read_cfg(lines, start):
    """Read one possibly multiline cfg attribute as whitespace-free text."""
    parts = []
    balance = 0
    i = start
    while i < len(lines):
        part = lines[i].strip()
        parts.append(part)
        balance += part.count("(") - part.count(")")
        i += 1
        if balance <= 0 and part.endswith("]"):
            break
    return re.sub(r"\s+", "", "".join(parts)), i


def scan_methods(lines):
    """Return method entries in file order.

    Only cfg attributes adjacent to the method are retained. A non-attribute
    syntax line clears the pending attrs, so a feature gate from an earlier
    method can never be attributed accidentally to the next one.
    """
    entries = []
    pending = []
    i = 0
    while i < len(lines):
        stripped = lines[i].strip()
        if stripped.startswith("#[cfg("):
            attr, i = read_cfg(lines, i)
            pending.append(attr)
            continue
        match = FN.match(lines[i])
        if match:
            entries.append({
                "name": match.group(1),
                "line": i + 1,
                "cfgs": tuple(pending),
            })
            pending = []
        elif stripped.startswith("#["):
            pass
        elif stripped:
            pending = []
        i += 1

    for index, entry in enumerate(entries):
        end = entries[index + 1]["line"] - 1 if index + 1 < len(entries) else len(lines)
        body = "\n".join(lines[entry["line"] - 1:end])
        offline = OFFLINE.search(body)
        # A provided convenience method may propagate Offline after calling
        # another trait method; that is not the unimplemented stub this guard
        # rejects. The stubs discard their arguments and return Offline
        # without using self.
        before_offline = body[:offline.start()] if offline else ""
        entry["offline_default"] = bool(
            offline and not re.search(r"\bself\.[A-Za-z_]", before_offline)
        )
    return entries


def load_sources():
    remote_lines = REMOTE.read_text(encoding="utf-8").splitlines()
    supabase_lines = SUPABASE.read_text(encoding="utf-8").splitlines()
    impl_start = next(
        i for i, line in enumerate(supabase_lines)
        if line.startswith("impl Remote for Supabase")
    )
    test_start = next(
        (i for i, line in enumerate(supabase_lines[impl_start:], impl_start)
         if line.startswith("#[cfg(test)]")),
        len(supabase_lines),
    )
    return scan_methods(remote_lines), scan_methods(supabase_lines[impl_start:test_start])


def parity_errors(remote_entries, supabase_entries):
    remote = {entry["name"]: entry for entry in remote_entries}
    supabase = {entry["name"]: entry for entry in supabase_entries}
    errors = []
    for name in sorted(set(remote) & set(supabase)):
        if remote[name]["cfgs"] != supabase[name]["cfgs"]:
            errors.append(
                f"{name}: remote.rs:{remote[name]['line']} gates "
                f"{remote[name]['cfgs'] or '(none)'} but supabase.rs:"
                f"{supabase[name]['line']} gates "
                f"{supabase[name]['cfgs'] or '(none)'}"
            )
    for name, entry in sorted(remote.items()):
        if name not in supabase and entry["offline_default"]:
            errors.append(
                f"{name}: remote.rs:{entry['line']} has an Offline default "
                "but the real Supabase adapter has no implementation"
            )
    return errors


class RemoteFeatureParityTest(unittest.TestCase):
    def test_real_adapter_matches_trait_feature_gates(self):
        remote, supabase = load_sources()
        self.assertGreaterEqual(len(remote), 100)
        self.assertGreaterEqual(len(supabase), 100)
        self.assertEqual([], parity_errors(remote, supabase))

    def test_parity_checker_detects_a_missing_invest_gate(self):
        remote, supabase = load_sources()
        mutated = []
        for entry in supabase:
            copy = dict(entry)
            if copy["name"] == "get_rows":
                copy["cfgs"] = tuple(
                    gate.replace(',feature="invest"', '') for gate in copy["cfgs"]
                )
            mutated.append(copy)
        errors = parity_errors(remote, mutated)
        self.assertTrue(any("get_rows" in error for error in errors), errors)


if __name__ == "__main__":
    unittest.main(verbosity=2)
