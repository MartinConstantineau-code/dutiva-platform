#!/usr/bin/env python3
"""Replay the HR/Careers migration history on a disposable PostgreSQL database.

Uses PGHOST/PGPORT/PGUSER/PGDATABASE from the caller. The caller owns database
creation and destruction; this script never connects to an external service.
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HR = ROOT / "backends/hr/supabase"
SHIMS = ROOT / "tool/backend_hr_local_shims.sql"

UNAVAILABLE_EXTENSIONS = ("pg_cron", "pg_net", "supabase_vault", "wrappers")
EXTENSION_RE = re.compile(
    r"^\s*create\s+extension(?:\s+if\s+not\s+exists)?\s+\"?("
    + "|".join(UNAVAILABLE_EXTENSIONS)
    + r")\"?[^;]*;",
    re.IGNORECASE | re.MULTILINE,
)
MANUAL_BASELINE = {
    "user_roles",
    "admin_users",
    "organizations",
    "organization_members",
    "admin_beta_access",
    "beta_signups",
    "ai_telemetry_events",
}
CREATE_TABLE_RE = re.compile(
    r"create\s+table\s+(?:if\s+not\s+exists\s+)?(?:\"public\"|public)\.\s*\"?([a-z_][\w]*)\"?"
    r"|create\s+table\s+(?:if\s+not\s+exists\s+)?\"?([a-z_][\w]*)\"?",
    re.IGNORECASE,
)
SCHEMA_TABLE_RE = re.compile(
    r'CREATE TABLE IF NOT EXISTS "public"\."([a-z_][\w]*)" \(.*?\n\);',
    re.DOTALL,
)
ADD_CONSTRAINT_RE = re.compile(
    r'add\s+constraint\s+(?:if\s+not\s+exists\s+)?"?([a-z_][\w]*)"?',
    re.IGNORECASE,
)
SCHEMA_KEY_RE = re.compile(
    r'ALTER TABLE ONLY "public"\."([a-z_][\w]*)"\s*\n\s+ADD CONSTRAINT "([a-z_][\w]*)" ((?:PRIMARY KEY|UNIQUE)\b[^;]*);',
    re.DOTALL,
)
ALTER_TABLE_STMT_RE = re.compile(
    r'alter\s+table\s+(?:if\s+exists\s+)?(?:only\s+)?(?:(?:"public"|public)\.\s*)?"?([a-z_][\w]*)"?([^;]*);',
    re.IGNORECASE | re.DOTALL,
)
ADD_COLUMN_RE = re.compile(
    r'\badd\s+column\s+(?:if\s+not\s+exists\s+)?"?([a-z_][\w]*)"?',
    re.IGNORECASE,
)


def migration_added_constraints() -> set[str]:
    names = set()
    for root in (HR / "migrations", HR / "legacy-migrations"):
        for path in root.glob("*.sql"):
            names.update(name.lower() for name in ADD_CONSTRAINT_RE.findall(path.read_text(encoding="utf-8")))
    return names


def migration_added_columns() -> dict[str, set[str]]:
    columns: dict[str, set[str]] = {}
    for root in (HR / "migrations", HR / "legacy-migrations"):
        for path in root.glob("*.sql"):
            body = path.read_text(encoding="utf-8")
            for table, statement in ALTER_TABLE_STMT_RE.findall(body):
                added = {name.lower() for name in ADD_COLUMN_RE.findall(statement)}
                if added:
                    columns.setdefault(table.lower(), set()).update(added)
    return columns


def without_later_schema_evolution(
    statement: str,
    table: str,
    constraint_names: set[str],
    added_columns: dict[str, set[str]],
) -> str:
    lines = statement.splitlines()
    later_columns = added_columns.get(table.lower(), set())
    kept = []
    for line in lines:
        column_match = re.match(r'\s*"([a-z_][\w]*)"', line, re.IGNORECASE)
        if column_match and column_match.group(1).lower() in later_columns:
            continue
        match = re.search(r'CONSTRAINT "([a-z_][\w]*)"', line, re.IGNORECASE)
        if match and match.group(1).lower() in constraint_names:
            continue
        if "CHECK" in line.upper() and any(f'"{column}"' in line for column in later_columns):
            continue
        kept.append(line)
    for index in range(len(kept) - 1, -1, -1):
        stripped = kept[index].strip()
        if not stripped or stripped == ");":
            continue
        if kept[index].rstrip().endswith(","):
            kept[index] = kept[index].rstrip()[:-1]
        break
    return "\n".join(kept)


def migration_created_tables(root: Path | None = None) -> set[str]:
    created = set()
    roots = (root,) if root is not None else (HR / "migrations", HR / "legacy-migrations")
    for root in roots:
        for path in root.glob("*.sql"):
            for match in CREATE_TABLE_RE.findall(path.read_text(encoding="utf-8").lower()):
                created.update(group for group in match if group)
    return created


def predecessor_tables() -> set[str]:
    schema = (HR / "schema.sql").read_text(encoding="utf-8")
    created = migration_created_tables()
    return {
        match.group(1)
        for match in SCHEMA_TABLE_RE.finditer(schema)
        if match.group(1) not in created and match.group(1) not in MANUAL_BASELINE
    }


def predecessor_baseline_sql(directory: Path) -> Path:
    """Extract the pre-repository table inventory from the final schema snapshot.

    The HR source repo explicitly documents a predecessor production schema:
    dozens of tables existed before migration 0001 and therefore have no CREATE
    migration. schema.sql is the final production snapshot, so its table DDL is
    the best pinned evidence for those objects. Only tables never created by a
    migration are extracted; migration-created tables still prove their full
    evolution. pgvector is unavailable on stock PostgreSQL here, so the one
    legacy vector column is represented as an array for replay only.
    """
    created = migration_created_tables()
    legacy_created = migration_created_tables(HR / "legacy-migrations")
    later_constraints = migration_added_constraints()
    later_columns = migration_added_columns()
    schema = (HR / "schema.sql").read_text(encoding="utf-8")
    statements = []
    extracted_tables = set()
    for match in SCHEMA_TABLE_RE.finditer(schema):
        table = match.group(1)
        if (table in created and table not in legacy_created) or table in MANUAL_BASELINE:
            continue
        statement = match.group(0).replace('"extensions"."vector"(384)', 'double precision[]')
        statements.append(without_later_schema_evolution(statement, table, later_constraints, later_columns))
        extracted_tables.add(table)

    key_statements = []
    for table, constraint, definition in SCHEMA_KEY_RE.findall(schema):
        if table not in extracted_tables or constraint.lower() in later_constraints:
            continue
        key_statements.append(
            f'ALTER TABLE ONLY "public"."{table}"\n    ADD CONSTRAINT "{constraint}" {definition};'
        )

    function_statements = []
    for function_name in ("admin_list_users", "admin_list_organizations"):
        function_match = re.search(
            r'(CREATE OR REPLACE FUNCTION "public"\."' + function_name + r'"\(.*?\n\$\$;)',
            schema,
            re.DOTALL,
        )
        if function_match:
            function_statements.append(function_match.group(1))

    out = directory / "0000_predecessor_baseline.extracted.sql"
    out.write_text(
        "-- extracted from backends/hr/supabase/schema.sql for local archaeological replay\n"
        + "\n\n".join(statements)
        + "\n\n-- predecessor primary/unique keys\n"
        + "\n\n".join(key_statements)
        + "\n\n-- predecessor functions documented by migration 0158\n"
        + "\n\n".join(function_statements)
        + "\n",
        encoding="utf-8",
    )
    print(f"predecessor baseline tables extracted: {len(statements)}", flush=True)
    return out


def psql_file(path: Path, database: str | None = None) -> None:
    env = os.environ.copy()
    env["PGDATABASE"] = database if database is not None else env.get("PGDATABASE", "postgres")
    print(f"applying {path.name}", flush=True)
    subprocess.run(
        ["psql", "-X", "-v", "ON_ERROR_STOP=1", "-f", str(path)],
        env=env,
        check=True,
    )


def rewritten_sql(path: Path, directory: Path, baseline_tables: set[str] | None = None) -> Path:
    body = path.read_text(encoding="utf-8")
    body = EXTENSION_RE.sub(lambda m: "-- local shim replaces extension " + m.group(1), body)
    if baseline_tables:
        stubs = []
        for policy, table in re.findall(
            r'alter\s+policy\s+"([^"]+)"\s+on\s+public\.([a-z_][\w]*)',
            body,
            flags=re.IGNORECASE,
        ):
            if table not in baseline_tables:
                continue
            policy_sql = policy.replace("'", "''")
            policy_ident = policy.replace('"', '""')
            stubs.append(
                "do $baseline_policy$\n"
                "begin\n"
                "  if not exists (select 1 from pg_policies where schemaname = 'public' "
                f"and tablename = '{table}' and policyname = '{policy_sql}') then\n"
                f"    execute 'create policy \"{policy_ident}\" on public.{table} "
                "for all to authenticated using (true) with check (true)';\n"
                "  end if;\n"
                "end $baseline_policy$;\n"
            )
        if stubs:
            body = "-- predecessor RLS policy inventory reconstructed for replay\n" + "".join(stubs) + body
    if path.name == "0058_match_advisor_guidance_quote_lexemes.sql":
        # This recovered production-only fix predates the sequence slot it
        # was archived under. In filename order it meets the 8-column OUT
        # shape introduced by 0024/0029, while its own text uses the older
        # 6-column shape. The later 0071 migration drops and recreates the
        # function either way; this drop makes the archaeological replay
        # deterministic without changing the final schema.
        body = "drop function if exists public.match_advisor_guidance(text, integer);\n" + body
    elif path.name == "0059_advisor_guidance_chunks_touch_updated_at.sql":
        # Recovered verbatim production history, but its trigger body was
        # subsequently incorporated into 0022. Applying both in filename
        # order creates the same trigger twice; the file itself warns that
        # it is not idempotent. The replay keeps one exact copy.
        body = "-- replayed through 0022_advisor_guidance_chunks.sql; see 0059 archive note\nselect '0059 duplicate trigger skipped';\n"
    out = directory / path.name
    out.write_text(body, encoding="utf-8")
    return out


def main() -> int:
    mode = sys.argv[1] if len(sys.argv) > 1 else "verify"
    migrations = sorted((HR / "migrations").glob("*.sql"))
    legacy = sorted((HR / "legacy-migrations").glob("*.sql"))
    if not migrations or not legacy:
        print("HR migration inventory is incomplete", file=sys.stderr)
        return 2

    psql_file(SHIMS)
    with tempfile.TemporaryDirectory(prefix="hr-sql-replay-") as tmp:
        tmpdir = Path(tmp)
        psql_file(predecessor_baseline_sql(tmpdir))
        # These six recovered files are the remaining DDL record for the
        # pre-repo production baseline. They are outside migrations/ in the
        # source repo, so replaying them here is test archaeology only, never
        # deployment.
        for path in legacy:
            psql_file(rewritten_sql(path, tmpdir))
        baseline_tables = predecessor_tables() | MANUAL_BASELINE | migration_created_tables(HR / "legacy-migrations")
        for path in migrations:
            psql_file(rewritten_sql(path, tmpdir, baseline_tables))

    if mode == "schema-only":
        pass
    elif mode == "candidate-reservations":
        psql_file(HR / "tests/candidate_submission_reservations.test.sql")
    elif mode == "verify":
        psql_file(HR / "tests/personal_account_erasure.test.sql")
        psql_file(HR / "tests/signing_submission_validation.test.sql")
        psql_file(HR / "tests/signature_send_atomic.test.sql")
        psql_file(HR / "tests/job_posting_salary_checks.test.sql")
        psql_file(HR / "tests/compliance_write_roles.test.sql")
        psql_file(HR / "tests/retired_portal_boundary.test.sql")
        psql_file(HR / "tests/candidate_agent_model_claims.test.sql")
        psql_file(HR / "tests/recipient_order_guard.test.sql")
        psql_file(HR / "tests/signing_ip_header_trust.test.sql")
        psql_file(HR / "tests/signature_write_boundary.test.sql")
        psql_file(HR / "tests/signing_invite_recovery.test.sql")
        psql_file(HR / "tests/hiring_application_admin_writes.test.sql")
        psql_file(HR / "tests/personal_erasure_predecessor_rows.test.sql")
        psql_file(HR / "tests/candidate_submission_reservations.test.sql")
        psql_file(HR / "tests/candidate_row_sync_concurrency.test.sql")
        psql_file(HR / "tests/hr_application_status_sync.test.sql")
        psql_file(HR / "tests/hr_compliance_row_sync.test.sql")
        psql_file(HR / "tests/hr_admin_compliance_row_sync.test.sql")
        psql_file(HR / "tests/hr_employee_case_row_sync.test.sql")
        psql_file(HR / "tests/hr_schema_record_row_sync.test.sql")
        psql_file(HR / "tests/hr_memory_fact_row_sync.test.sql")
        psql_file(HR / "tests/hr_organization_row_sync.test.sql")
        psql_file(HR / "tests/hr_document_row_sync.test.sql")
    else:
        print(f"unknown mode {mode!r}", file=sys.stderr)
        return 2
    print("hr full migration replay passed", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
