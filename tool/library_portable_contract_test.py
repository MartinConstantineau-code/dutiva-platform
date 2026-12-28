"""Portable Library endpoint boundary checks."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PORTABLE = ROOT / "backends" / "library" / "portable"


class LibraryPortableContractTest(unittest.TestCase):
    def test_migration_runner_is_atomic_and_orders_compatibility_before_schema(self):
        script = (PORTABLE / "migrate.sh").read_text()
        self.assertIn("--single-transaction", script)
        self.assertIn("ON_ERROR_STOP=1", script)
        compat = script.index("0000_postgres_compat.sql")
        migrations = script.index('supabase/migrations"/*.sql')
        identity = script.index("9999_portable_identity.sql")
        self.assertLess(compat, migrations)
        self.assertLess(migrations, identity)
        self.assertIn('combined="$(mktemp)"', script)
        self.assertLess(script.index('>"$combined"'), script.index('psql "$1"'))

    def test_portable_runtime_has_no_supabase_client_dependency(self):
        for path in (PORTABLE / "functions").glob("*.ts"):
            if path.name.endswith("_test.ts"):
                continue
            source = path.read_text()
            self.assertNotIn("@supabase/supabase-js", source, path.name)
            self.assertNotIn("createClient", source, path.name)

    def test_identity_state_stores_only_pairing_and_credential_hashes(self):
        sql = (PORTABLE / "sql" / "9999_portable_identity.sql").read_text()
        self.assertIn("pairing_hash text primary key", sql)
        self.assertIn("credential_hash text not null unique", sql)
        self.assertNotIn("library_portable_tokens", sql)
        self.assertNotRegex(sql, re.compile(r"\b(?:pairing|credential)_secret\s+text\b"))
        self.assertIn("references auth.users(id) on delete cascade", sql)
        self.assertIn("library_portable_provision_pairing", sql)
        self.assertIn("insert into public.shelf_accounts(user_id)", sql)
        self.assertIn("update public.library_portable_credentials", sql)

    def test_compatibility_shim_is_supabase_shape_not_supabase_service(self):
        sql = (PORTABLE / "sql" / "0000_postgres_compat.sql").read_text()
        for required in ("create schema if not exists auth", "auth.jwt_claims", "auth.uid", "auth.role"):
            self.assertIn(required, sql)
        self.assertNotIn("supabase.co", sql.lower())
        self.assertNotIn("pg_net", sql)

    def test_server_exposes_exact_portable_surfaces(self):
        server = (PORTABLE / "functions" / "server.ts").read_text()
        for surface in ("'/pairing'", "'/sync'", "'/storage'", "'/sweep'", "'/health'"):
            self.assertIn(surface, server)
        self.assertIn("LIBRARY_PG_URL is required", server)
        self.assertNotIn("service_role_key", server.lower())

    def test_postgres_connection_does_not_inherit_database_datestyle(self):
        backend = (PORTABLE / "functions" / "postgres_backend.ts").read_text()
        self.assertIn("DateStyle: 'ISO'", backend)

    def test_bootstrap_provisioning_tool_never_stores_plaintext(self):
        tool = (PORTABLE / "provision_pairing.py").read_text()
        self.assertIn("hashlib.sha256(secret).hexdigest()", tool)
        self.assertIn("library_portable_provision_pairing", tool)
        self.assertNotIn("pairing_text',", tool)
        self.assertIn("shown once", tool)

    def test_client_probe_includes_two_device_interactive_sync(self):
        probe = (ROOT / "tool/library_portable_client_probe.py").read_text()
        self.assertIn("library-portable-interactive-sync-probe", probe)
        self.assertIn("LIBRARY_PORTABLE_SECOND_PAIRING_SECRET", probe)


if __name__ == "__main__":
    unittest.main()
