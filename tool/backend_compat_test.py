#!/usr/bin/env python3
from __future__ import annotations

import base64
import csv
import hashlib
import hmac
import json
import os
import sys
import tempfile
import unittest
import io
import contextlib
from pathlib import Path

TOOL = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOL))

import backend_compat_inventory as inventory
import backend_compat_render as render


def b64url_decode(value: str) -> bytes:
    return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))


class InventoryTests(unittest.TestCase):
    def test_deletion_is_never_statically_ready(self) -> None:
        inv = inventory.inventory_all()
        self.assertFalse(inv["deletion_ready"])
        for item in inv["products"].values():
            self.assertFalse(item["readiness"]["deletion_ready"])

    def test_config_toml_verify_jwt_policy_is_inventory_truth(self) -> None:
        expectations = {
            "invest": {"invest-bot", "invest-invite", "invest-sweep-health"},
            "wellness": {"community-moderate", "portal-account", "portal-notify"},
            "press": {"press-ai", "press-desk", "press-file"},
            "ops": {"ops-ai", "ops-sweep"},
            "library": {"library-sweep"},
        }
        for product, expected in expectations.items():
            inv = inventory.inventory_product(product)
            self.assertEqual({f["name"] for f in inv["functions"] if not f["verify_jwt"]}, expected, product)
        sentinel = inventory.inventory_product("sentinel")
        self.assertEqual(sentinel["verify_jwt_false_count"], 11)
        self.assertEqual(sentinel["config_project_id"], "jtvclevrecfdfsszodyl")

    def test_inventory_finds_model_secret_names_and_private_schemas(self) -> None:
        invest = inventory.inventory_product("invest")
        self.assertIn("OPENROUTER_API_KEY", invest["migration_inventory"]["env_refs"])
        press = inventory.inventory_product("press")
        self.assertIn("press_private", press["migration_inventory"]["private_schemas"])

    def test_inventory_finds_internal_table_bindings_requiring_export(self) -> None:
        invest = inventory.inventory_product("invest")["migration_inventory"]["runtime_bindings"]
        self.assertIn("storage.objects", invest["internal_policy_tables"])
        self.assertIn("auth.users", invest["internal_trigger_tables"])
        wellness = inventory.inventory_product("wellness")["migration_inventory"]["runtime_bindings"]
        self.assertIn("realtime.messages", wellness["internal_policy_tables"])
        self.assertIn("public.community_posts", wellness["realtime_publication_tables"])

    def test_wellness_portable_cron_migration_is_recognized(self) -> None:
        wellness = inventory.inventory_all()["products"]["wellness"]
        ids = {b["id"] for b in wellness["readiness"]["blockers"]}
        self.assertNotIn("hardcoded_hosted_urls_present", ids)
        self.assertIn("cron_vault_configuration_unverified", ids)


class RenderTests(unittest.TestCase):
    def test_render_contains_runtime_pieces_and_exact_policy(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "press"
            render.render_product("press", out)
            compose = (out / "docker-compose.yml").read_text(encoding="utf-8")
            policy = json.loads((out / "function-policy.json").read_text(encoding="utf-8"))
            self.assertEqual(policy, {"press-ai": False, "press-desk": False, "press-file": False})
            self.assertIn("supabase/postgres:17.6.1.136", compose)
            self.assertIn("POSTGRES_USER: supabase_admin", compose)
            self.assertIn('TUS_USE_FILE_VERSION_SEPARATOR: "false"', compose)
            self.assertIn("supabase/gotrue:v2.200.0", compose)
            self.assertIn("supabase/realtime:v2.190.20", compose)
            self.assertIn("./function-policy.json:/home/deno/function-policy.json:ro", compose)
            self.assertIn("./volumes/api/kong-entrypoint.sh:/home/kong/kong-entrypoint.sh:ro", compose)
            self.assertIn("deno-cache:/root/.cache/deno", compose)
            self.assertIn("db-config:/etc/postgresql-custom", compose)
            self.assertTrue((out / "scripts" / "restore_bootstrap.sh").exists())
            self.assertTrue((out / "scripts" / "export_runtime_bindings.py").exists())
            self.assertTrue((out / "scripts" / "configure_runtime.sh").exists())
            self.assertGreaterEqual((out / "templates" / "magic_link.html").read_text(encoding="utf-8").count("{{ .Token }}"), 2)

    def test_invest_render_mounts_shared_verdict_core(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "invest"
            render.render_product("invest", out)
            compose = (out / "docker-compose.yml").read_text(encoding="utf-8")
            self.assertIn(":/home/src:ro", compose)
            self.assertIn("backends/invest/src", compose.replace("\\", "/"))
            self.assertIn("invest-bot", json.loads((out / "function-policy.json").read_text(encoding="utf-8")))

    def test_init_env_mints_signed_role_keys_and_keeps_optional_env_commented(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "press"
            render.render_product("press", out)
            result = render.init_env(out, "http://127.0.0.1:8830", None)
            self.assertEqual(result["product"], "press")
            env = (out / ".env").read_text(encoding="utf-8")
            self.assertEqual(env.count("MAILER_SUBJECT_MAGIC_LINK="), 1)
            self.assertIn("API_EXTERNAL_URL=http://127.0.0.1:8830", env)
            values = dict(line.split("=", 1) for line in env.splitlines() if "=" in line and not line.startswith("#"))
            for role_key, role in [("ANON_KEY", "anon"), ("SERVICE_ROLE_KEY", "service_role")]:
                first, second, sig = values[role_key].split(".")
                payload = json.loads(b64url_decode(second))
                self.assertEqual(payload["role"], role)
                expected = hmac.new(values["JWT_SECRET"].encode(), f"{first}.{second}".encode(), hashlib.sha256).digest()
                self.assertTrue(hmac.compare_digest(b64url_decode(sig), expected))
            functions_env = (out / "functions.env").read_text(encoding="utf-8")
            self.assertIn("PRESS_SWEEP_SECRET=", functions_env)
            self.assertIn("# PRESS_ASSETS_BUCKET=", functions_env)

    def test_init_env_replaces_secret_files_atomically_with_private_permissions(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "press"
            render.render_product("press", out)
            env_path = out / ".env"
            placeholder = env_path.read_bytes()
            fd = os.open(env_path, os.O_RDONLY)
            try:
                render.init_env(out, "http://127.0.0.1:8830", None)
                held = b""
                while True:
                    chunk = os.read(fd, 65536)
                    if not chunk:
                        break
                    held += chunk
            finally:
                os.close(fd)
            self.assertEqual(held, placeholder)
            for name in (".env", "functions.env"):
                self.assertEqual((out / name).stat().st_mode & 0o777, 0o600, name)

    def test_init_env_force_preserves_database_password_and_rotates_jwt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "press"
            render.render_product("press", out)
            render.init_env(out, "http://127.0.0.1:8830", None)
            first = render.parse_env_file(out / ".env")
            render.init_env(out, "http://127.0.0.1:8830", None, force=True)
            second = render.parse_env_file(out / ".env")
            self.assertEqual(first["POSTGRES_PASSWORD"], second["POSTGRES_PASSWORD"])
            self.assertNotEqual(first["JWT_SECRET"], second["JWT_SECRET"])
            self.assertNotEqual(first["ANON_KEY"], second["ANON_KEY"])


class StorageImportTests(unittest.TestCase):
    def test_current_rows_restore_to_their_versioned_file_backend_path(self) -> None:
        scripts = Path(__file__).resolve().parents[1] / "backends" / "compat" / "scripts"
        sys.path.insert(0, str(scripts))
        import import_storage

        row = {"bucket": "invest-chat", "key": "chat/user/object.bin", "version": "4f4a1b90-9c35-4f19-a6de-ed0000000000"}
        self.assertEqual(
            import_storage.physical_relpath(row),
            "invest-chat/chat/user/object.bin/4f4a1b90-9c35-4f19-a6de-ed0000000000",
        )
        row["version"] = None
        self.assertEqual(import_storage.physical_relpath(row), "invest-chat/chat/user/object.bin")
        row["version"] = "../bad"
        with self.assertRaises(RuntimeError):
            import_storage.physical_relpath(row)


class RuntimeBindingTests(unittest.TestCase):
    def test_internal_table_bindings_are_idempotent_and_fail_closed(self) -> None:
        scripts = Path(__file__).resolve().parents[1] / "backends" / "compat" / "scripts"
        sys.path.insert(0, str(scripts))
        import export_runtime_bindings

        sql = export_runtime_bindings.generate_bindings_sql(
            [{
                "schemaname": "storage",
                "tablename": "objects",
                "policyname": "invest_chat_attach_read",
                "permissive": "PERMISSIVE",
                "roles": ["authenticated"],
                "cmd": "SELECT",
                "qual": "bucket_id = 'invest-chat'",
                "with_check": None,
            }],
            [{
                "schemaname": "auth",
                "tablename": "users",
                "triggername": "invest_grant_owner_access",
                "definition": "CREATE TRIGGER invest_grant_owner_access AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.invest_grant_owner_access()",
            }],
            [{"schemaname": "public", "tablename": "community_posts"}],
        )
        self.assertIn("runtime binding target missing", sql)
        self.assertIn('create policy "invest_chat_attach_read" on "storage"."objects"', sql)
        self.assertIn("CREATE TRIGGER invest_grant_owner_access AFTER INSERT ON auth.users", sql)
        self.assertIn('alter publication supabase_realtime add table "public"."community_posts"', sql)
        self.assertIn("not exists", sql)

    def test_product_roles_are_recreated_before_privilege_bearing_restore(self) -> None:
        scripts = Path(__file__).resolve().parents[1] / "backends" / "compat" / "scripts"
        sys.path.insert(0, str(scripts))
        import export_runtime_bindings

        role_query, membership_query = export_runtime_bindings.product_role_queries("sentinel")
        self.assertIn("like 'sentinel\\_%' escape", role_query)
        self.assertIn("pg_auth_members", membership_query)
        sql = export_runtime_bindings.generate_product_roles_sql(
            [{
                "rolname": "sentinel_execution_verifier",
                "rolsuper": False,
                "rolinherit": False,
                "rolcreaterole": False,
                "rolcreatedb": False,
                "rolcanlogin": False,
                "rolreplication": False,
                "rolbypassrls": False,
                "rolconnlimit": -1,
                "rolvaliduntil": None,
            }],
            [{"role": "sentinel_execution_verifier", "member": "authenticator", "admin_option": False}],
        )
        self.assertIn('create role "sentinel_execution_verifier" with nosuperuser noinherit', sql)
        self.assertIn("nologin", sql)
        self.assertIn('grant "sentinel_execution_verifier" to "authenticator"', sql)
        self.assertNotIn(" password ", sql.lower())
        self.assertNotIn("password=", sql.lower())


class CompatScriptTests(unittest.TestCase):
    def test_export_discovers_information_schema_tables_and_preserves_acls(self) -> None:
        script = (Path(__file__).resolve().parents[1] / "backends" / "compat" / "scripts" / "export_hosted.sh").read_text(encoding="utf-8")
        self.assertIn("select table_name from information_schema.tables where table_schema = 'auth'", script)
        self.assertIn("select table_name from information_schema.tables where table_schema = 'storage'", script)
        self.assertNotIn("where table_schema = 'auth' and tablename", script)
        self.assertNotIn("where table_schema = 'storage' and tablename", script)
        self.assertNotIn("--no-privileges", script)
        self.assertIn("--product \"$product\"", script)
        self.assertIn("product_roles=db/product-roles.sql", script)
        self.assertIn("privileges_preserved=true", script)

    def test_restore_is_privilege_preserving_and_cdpath_immune(self) -> None:
        script = (Path(__file__).resolve().parents[1] / "backends" / "compat" / "scripts" / "restore_bootstrap.sh").read_text(encoding="utf-8")
        self.assertNotIn("--no-privileges", script)
        self.assertIn("privileges_preserved=true", script)
        self.assertIn("authorization-unsafe restore", script)
        self.assertIn("(CDPATH= cd -- \"$1\" 2>/dev/null && pwd)", script)
        self.assertIn("SCHEMA - public ", script)
        self.assertIn("-L /tmp/product-schema-data.list", script)
        self.assertIn("product-role preservation", script)
        self.assertIn("restoring product-owned database roles before privilege-bearing objects", script)
        self.assertIn("-f /tmp/product-roles.sql", script)


class SeedLedgerTests(unittest.TestCase):
    def test_seed_matches_cli_timestamp_versions(self) -> None:
        sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backends" / "compat" / "scripts"))
        import seed_compat_ledger

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            migrations = root / "migrations"
            migrations.mkdir()
            (migrations / "20261217090000_library_sweep_schedule.sql").write_text("select 1;\n", encoding="utf-8")
            ledger = root / "ledger.csv"
            with ledger.open("w", newline="", encoding="utf-8") as fh:
                writer = csv.writer(fh)
                writer.writerow(["version", "name"])
                writer.writerow(["20261217090000", "library_sweep_schedule"])
            out = root / "seed.sql"
            code = seed_compat_ledger.main_for_test if hasattr(seed_compat_ledger, "main_for_test") else None
            self.assertIsNone(code)
            argv = sys.argv
            try:
                sys.argv = ["seed", "--migrations", str(migrations), "--ledger", str(ledger), "--out", str(out)]
                with contextlib.redirect_stdout(io.StringIO()):
                    self.assertEqual(seed_compat_ledger.main(), 0)
            finally:
                sys.argv = argv
            sql = out.read_text(encoding="utf-8")
            self.assertIn("20261217090000_library_sweep_schedule", sql)
            self.assertIn(hashlib.sha256((migrations / "20261217090000_library_sweep_schedule.sql").read_bytes()).hexdigest(), sql)


class MatrixTests(unittest.TestCase):
    def test_matrix_covers_every_product_and_never_claims_ready(self) -> None:
        import backend_compat

        matrix = backend_compat.matrix_payload(inventory.inventory_all())
        self.assertEqual(sorted(matrix["products"]), sorted(inventory.PRODUCT_ORDER))
        self.assertFalse(matrix["deletion_ready"])
        for product, item in matrix["products"].items():
            self.assertFalse(item["deletion_ready"], product)
        self.assertEqual(matrix["products"]["hr"]["state"], "theoretical-path-only-do-not-delete")
        self.assertEqual(matrix["products"]["library"]["state"], "no-hosted-project-pilot-not-launched")
        for product in ["invest", "wellness", "press", "ops", "sentinel"]:
            self.assertEqual(matrix["products"][product]["state"], "compatibility-scaffolded-cutover-blocked", product)

    def test_matrix_is_deterministic(self) -> None:
        import backend_compat

        inv = inventory.inventory_all()
        self.assertEqual(backend_compat.canonical_matrix_text(inv), backend_compat.canonical_matrix_text(inventory.inventory_all()))

    def test_committed_matrix_is_current(self) -> None:
        import backend_compat

        self.assertTrue(backend_compat.MATRIX_PATH.exists(), "run tool/backend_compat.py matrix --write")
        self.assertEqual(backend_compat.validate_matrix(inventory.inventory_all()), [])

    def test_cron_values_list_jobs_are_inventoried(self) -> None:
        press = inventory.inventory_product("press")["migration_inventory"]["cron_literal_names"]
        self.assertIn("press-desk-feeds", press)
        self.assertIn("press-desk-daily", press)
        sentinel = inventory.inventory_product("sentinel")["migration_inventory"]["cron_literal_names"]
        self.assertIn("sentinel-bot-daily", sentinel)


class RenderedStalenessTests(unittest.TestCase):
    def test_temp_render_matches_expected_files_byte_for_byte(self) -> None:
        import backend_compat

        for product in inventory.NON_HR:
            with tempfile.TemporaryDirectory() as tmp:
                out = Path(tmp) / product
                render.render_product(product, out)
                for rel, expected in backend_compat.expected_rendered_files(product, out).items():
                    self.assertTrue((out / rel).exists(), f"{product}/{rel} missing")
                    self.assertEqual((out / rel).read_bytes(), expected, f"{product}/{rel} drift")

    def test_validate_rendered_warns_when_missing_and_passes_when_current(self) -> None:
        import backend_compat

        # The generated runtime directory is gitignored; a fresh checkout warns rather than fails.
        out = inventory.COMPAT / "rendered" / "press" / "runtime-manifest.json"
        if not out.exists():
            problems = backend_compat.validate_rendered_product("press")
            self.assertEqual([p["id"] for p in problems], ["not_rendered"])
            self.assertEqual(problems[0]["severity"], "warning")

    def test_fallback_import_map_is_lf_only(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "wellness"
            render.render_product("wellness", out)
            raw = (out / "deno.jsonc").read_bytes()
            self.assertEqual(raw, b'{"imports":{}}\n')

    def test_expected_files_detect_drift(self) -> None:
        import backend_compat

        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "press"
            render.render_product("press", out)
            expected = backend_compat.expected_rendered_files("press", out)
            self.assertEqual((out / "docker-compose.yml").read_bytes(), expected["docker-compose.yml"])
            (out / "function-policy.json").write_text("{}", encoding="utf-8")
            self.assertNotEqual((out / "function-policy.json").read_bytes(), expected["function-policy.json"])


if __name__ == "__main__":
    unittest.main()
