#!/usr/bin/env python3
"""Saved-post paging evidence through real PostgREST.

The PostgreSQL and PostgREST containers are disposable loopback-only fixtures.
They prove the authenticated transport path; they are not a Supabase project,
production deployment, production migration or member-data test.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import tempfile
import threading
import time

import inbox_preview_paging_postgrest as inbox

base = inbox.base
ROOT = base.ROOT
MIGRATIONS = base.MIGRATIONS
TESTS = base.TESTS
POSTGRES_IMAGE = base.POSTGRES_IMAGE
POSTGREST_IMAGE = base.POSTGREST_IMAGE
JWT_SECRET = base.JWT_SECRET
USER_ID = base.USER_ID
AUTHOR_ID = base.OTHER_USER_ID
EMAIL = base.EMAIL
TOTAL = 201
OLDEST = "00000000-0000-4000-8000-000000000001"
NEWEST = "ffffffff-ffff-4fff-bfff-ffffffffffff"


def post_id(index: int) -> str:
    if index == TOTAL - 1:
        return NEWEST
    return f"00000000-0000-4000-8000-{index + 1:012x}"


def save_time(index: int) -> str:
    return f"2026-12-19T00:{index // 60:02d}:{index % 60:02d}Z"


def insert_fixture_rows(pg_port: int):
    base.psql(pg_port, "-c", f"""
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
  ('{USER_ID}', '{EMAIL}', now(),
   '{{"adult_declared":true,"adult_declaration_version":"2026-12-10"}}'::jsonb),
  ('{AUTHOR_ID}', 'saved-post-author@test.dev', now(),
   '{{"adult_declared":true,"adult_declaration_version":"2026-12-10"}}'::jsonb);
insert into public.portal_members (user_id, display_name) values
  ('{USER_ID}', 'reader'),
  ('{AUTHOR_ID}', 'writer')
on conflict (user_id) do nothing;
""")
    space = base.psql(
        pg_port,
        "-At",
        "-c",
        "select id from public.community_spaces where slug = 'open-floor';",
    ).stdout.strip()
    base.psql(pg_port, "-c", f"""
insert into public.community_space_members (space_id, member_id) values
  ('{space}', '{USER_ID}'),
  ('{space}', '{AUTHOR_ID}');
""")
    posts = []
    saves = []
    for index in range(TOTAL):
        pid = post_id(index)
        created = save_time(index)
        posts.append(
            f"('{pid}', '{space}', null, '{AUTHOR_ID}', 'writer', 'saved post {index}', "
            f"'published', '{created}', '{created}', 'square', '{AUTHOR_ID}')"
        )
        saves.append(f"('{pid}', '{USER_ID}', '{created}')")
    for start in range(0, TOTAL, 100):
        base.psql(
            pg_port,
            "-c",
            "insert into public.community_posts "
            "(id, space_id, parent_id, author_id, handle_text, body, status, created_at, published_at, audience, audience_owner_id) values\n"
            + ",\n".join(posts[start:start + 100])
            + ";",
        )
        base.psql(
            pg_port,
            "-c",
            "insert into public.community_saves (post_id, member_id, created_at) values\n"
            + ",\n".join(saves[start:start + 100])
            + ";",
        )


def run_core_probe(gateway_port: int):
    with tempfile.TemporaryDirectory(prefix="saved-posts-paging-probe-") as core_dir:
        probe = base.run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", "wellness-saved-posts-paging-probe",
            "--features", "wellness", "--",
            Path(core_dir) / "core.db", f"http://127.0.0.1:{gateway_port}", EMAIL,
            base.jwt(USER_ID, int(time.time()) + 3600, EMAIL), OLDEST, NEWEST,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"saved-post probe gave no result object\n{probe.stdout}") from error


def direct_saved_list(rest_port: int, token: str):
    status, rows = base.rest_rows(
        rest_port,
        token,
        "/community_saves?select=post_id&order=created_at.desc&limit=200",
    )
    return {
        "status": status,
        "rows": len(rows) if isinstance(rows, list) else None,
        "oldest_present": isinstance(rows, list) and any(row.get("post_id") == OLDEST for row in rows),
        "error": None if isinstance(rows, list) else rows,
    }


def main() -> int:
    for executable in ("docker", "psql", "cargo"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"saved-posts-pg-{suffix}"
    rest_name = f"saved-posts-rest-{suffix}"
    pg_port = base.free_port()
    rest_port = base.free_port()
    base.docker(
        "run", "--rm", "-d", "--name", pg_name,
        "-e", "POSTGRES_PASSWORD=postgres",
        "-p", f"127.0.0.1:{pg_port}:5432",
        POSTGRES_IMAGE,
    )
    gateway = None
    try:
        env = os.environ.copy()
        env["PGPASSWORD"] = "postgres"
        subprocess.run(
            ["bash", str(ROOT / "tool" / "wait_postgres.sh"), "127.0.0.1", str(pg_port), "postgres", "postgres"],
            check=True,
            env=env,
        )
        print("replaying Wellness migration history", flush=True)
        base.psql(pg_port, "-f", TESTS / "local_shims.sql")
        with tempfile.TemporaryDirectory(prefix="saved-posts-postgrest-sql-") as rewritten:
            rewrite_dir = Path(rewritten)
            for migration in sorted(MIGRATIONS.glob("*.sql")):
                target = rewrite_dir / migration.name
                target.write_text(base.local_rewrite(migration.read_text()), encoding="utf-8")
                base.psql(pg_port, "-f", target)
        print("Wellness migration replay passed", flush=True)
        insert_fixture_rows(pg_port)
        rest_password = secrets.token_urlsafe(18)
        base.psql(pg_port, "-c", "\n".join([
            f"create role authenticator login password '{rest_password}' noinherit;",
            "grant anon, authenticated to authenticator;",
            "grant select on public.community_posts to authenticated;",
            "grant select on public.community_saves to authenticated;",
            "grant select on public.community_holds to authenticated;",
        ]))
        rest_uri = f"postgresql://authenticator:{rest_password}@127.0.0.1:{pg_port}/postgres"
        base.docker(
            "run", "--rm", "-d", "--name", rest_name, "--network", "host",
            "-e", f"PGRST_DB_URI={rest_uri}",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={rest_port}",
            "-e", "PGRST_DB_MAX_ROWS=500",
            POSTGREST_IMAGE,
        )
        try:
            base.wait_for_postgrest(rest_port)
            token = base.jwt(USER_ID, int(time.time()) + 3600, EMAIL)
            direct = direct_saved_list(rest_port, token)
            if direct["status"] != 200 or direct["rows"] != 200 or direct["oldest_present"]:
                raise RuntimeError(f"direct capped saved-post fixture invalid: {direct!r}")
            print(f"saved-post direct capped fixture: {json.dumps(direct, sort_keys=True)}")

            base.CoreGateway.postgrest_port = rest_port
            gateway_port = base.free_port()
            gateway = base.http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), base.CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            probe = run_core_probe(gateway_port)
            print(f"saved-post core probe: {json.dumps(probe, sort_keys=True)}")
            expected = {
                "post_count": TOTAL,
                "oldest_present": True,
                "newest_first": True,
                "every_saved": True,
            }
            if probe != expected:
                raise RuntimeError(f"saved-post core probe mismatch: {probe!r} != {expected!r}")
            print("saved-post paging PostgreSQL/PostgREST integration passed", flush=True)
        finally:
            base.docker("rm", "-f", rest_name, check=False)
    finally:
        if gateway is not None:
            gateway.shutdown()
            gateway.server_close()
        base.docker("rm", "-f", pg_name, check=False)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
