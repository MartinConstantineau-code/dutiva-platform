#!/usr/bin/env python3
"""Regression checks that static contracts are executable merge gates."""

from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]

BACKEND_CONTRACTS = (
    'tool/backend_edge_config_test.py',
    'tool/sentinel_config_test.py',
    'tool/press_ops_migration_contract_test.py',
    'tool/hr_migration_contract_test.py',
    'tool/invest_migration_contract_test.py',
    'tool/wellness_migration_contract_test.py',
    'tool/library_migration_contract_test.py',
    'tool/migration_contract_scanner_test.py',
    'tool/request_envelope_contract_test.py',
    'tool/sentinel_migration_contract_test.py',
    'tool/check_cross_product_isolation.py',
    'tool/cross_product_isolation_test.py',
    'tool/check_backend_project_isolation.py',
    'tool/backend_project_isolation_test.py',
)

ACCEPTANCE_CONTRACTS = (
    'python3 tool/check_acceptance_index.py --matrix-only',
    'python3 tool/test_acceptance_index.py',
)

def without_comment_lines(source: str) -> str:
    return '\n'.join(line for line in source.splitlines() if not line.strip().startswith('//'))


DART_CONTRACTS = (
    'dart tool/check_docs.dart',
    'dart tool/gen_tokens.dart --check',
    'dart tool/gen_mira.dart --check',
    'dart tool/fr_review.dart --check',
    'dart tool/check_pwa.dart',
    'dart tool/frb_pool.dart --check',
)


def ci_job(ci: str, name: str) -> str | None:
    match = re.search(
        rf'^{re.escape(name)}:\n((?:  .*\n|\n)+)',
        ci,
        flags=re.MULTILINE,
    )
    return match.group(1) if match else None


class CiStaticContractsTest(unittest.TestCase):
    def test_shared_runner_job_executes_every_backend_static_contract(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        self.assertEqual(ci.count('backend-static-contracts:'), 1)
        job = ci_job(ci, 'backend-static-contracts')
        self.assertIsNotNone(job)
        self.assertIn('rules: *branch-or-merge-request', job)
        self.assertIn('stage: test', job)
        self.assertIn('image: python:3.13.5', job)
        for contract in BACKEND_CONTRACTS:
            self.assertIn(f'- python3 {contract}\n', job)
        self.assertIn('- python3 tool/check_copyable_text.py\n', job)
        self.assertIn('- python3 tool/check_copyable_text_test.py\n', job)
        self.assertIn('- python3 tool/ci_static_contracts_test.py\n', job)
        self.assertIn('- python3 tool/gate_scope_test.py\n', job)

    def test_shared_runner_job_executes_acceptance_index_contracts(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        self.assertEqual(ci.count('acceptance-index:'), 1)
        job = ci_job(ci, 'acceptance-index')
        self.assertIsNotNone(job)
        self.assertIn('rules: *branch-or-merge-request', job)
        self.assertIn('stage: test', job)
        self.assertIn('image: python:3.13.5', job)
        for contract in ACCEPTANCE_CONTRACTS:
            self.assertIn(f'- {contract}\n', job)

    def test_shared_runner_job_executes_pure_dart_static_contracts(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        self.assertEqual(ci.count('dart-static-contracts:'), 1)
        job = ci_job(ci, 'dart-static-contracts')
        self.assertIsNotNone(job)
        self.assertIn('rules: *branch-or-merge-request', job)
        self.assertIn('stage: test', job)
        self.assertIn('image: dart:3.14.3', job)
        self.assertIn('- apt-get update -qq && apt-get install -y -qq git > /dev/null\n', job)
        for contract in DART_CONTRACTS:
            self.assertIn(f'- {contract}\n', job)

    def test_library_sql_job_executes_metadata_measurement_contracts(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        job = ci_job(ci, 'backend-scratch-sql')
        self.assertIsNotNone(job)
        self.assertIn('bash tool/gates_backend.sh "$PRODUCT" sql', job)
        backend = (ROOT / 'tool' / 'gates_backend.sh').read_text()
        self.assertIn('run fresh_db backend_metadata_usage_test\n', backend)
        self.assertIn(
            'run psql -X -v ON_ERROR_STOP=1 -d backend_metadata_usage_test '
            '-f backends/library/supabase/tests/library_metadata_usage_test.sql\n',
            backend,
        )
        self.assertIn(
            'run bash backends/library/supabase/tests/library_metadata_usage_race.sh\n',
            backend,
        )

    def test_hr_deno_job_executes_edge_transport_contracts(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        job = ci_job(ci, 'backend-hr-deno')
        self.assertIsNotNone(job)
        self.assertIn('bash tool/gates_backend.sh hr deno', job)
        backend = (ROOT / 'tool' / 'gates_backend.sh').read_text()
        for contract in (
            '_shared/cloudOff_test.ts',
            '_shared/modelUpstreamRedirect_test.ts',
            '_shared/httpBody_test.ts',
            '_shared/requestEnvelope_test.ts',
            'support-attachment-scan/scanUrl_test.ts',
        ):
            self.assertIn(contract, backend)
        self.assertIn('--allow-net=127.0.0.1', backend)

    def test_hr_sql_job_executes_advisor_proposal_and_race_contracts(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        job = ci_job(ci, 'backend-hr-sql')
        self.assertIsNotNone(job)
        self.assertIn('bash tool/gates_backend.sh hr sql', job)
        backend = (ROOT / 'tool' / 'gates_backend.sh').read_text()
        self.assertIn('run fresh_db backend_proposals\n', backend)
        self.assertIn(
            'run env PGDATABASE=backend_proposals psql -X -v ON_ERROR_STOP=1 '
            '-f backends/hr/supabase/tests/advisor_agent_proposals.test.sql\n',
            backend,
        )
        self.assertIn(
            'run env PGDATABASE=backend_proposals bash backends/hr/supabase/tests/advisor_proposal_race.sh\n',
            backend,
        )

    def test_hr_legacy_boundary_is_a_local_and_shared_runner_contract(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        job = ci_job(ci, 'backend-hr-legacy-boundary')
        self.assertIsNotNone(job)
        self.assertIn('- python3 backends/hr/scripts/check_legacy_boundary.py\n', job)
        self.assertIn('- python3 backends/hr/scripts/check_legacy_boundary_test.py\n', job)
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        self.assertIn('run python3 backends/hr/scripts/check_legacy_boundary.py', gates)
        self.assertIn('run python3 backends/hr/scripts/check_legacy_boundary_test.py', gates)

    def test_deployment_immutability_is_a_local_and_shared_runner_contract(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        job = ci_job(ci, 'deploy-immutability')
        self.assertIsNotNone(job)
        self.assertIn('- python3 tool/test_deploy_immutability.py\n', job)
        self.assertIn('- python3 -m unittest tool/test_vercel_deploy.py\n', job)
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        agents = (ROOT / 'AGENTS.md').read_text()
        self.assertIn('run python3 tool/test_deploy_immutability.py', gates)
        self.assertIn('run python3 -m unittest tool/test_vercel_deploy.py', gates)
        self.assertIn('python3 tool/test_deploy_immutability.py', agents)
        self.assertIn('python3 -m unittest tool/test_vercel_deploy.py', agents)
        helper = (ROOT / 'tool' / 'verify_source_revision.sh').read_text()
        checkout = (ROOT / 'tool' / 'checkout_pinned_source.sh').read_text()
        self.assertIn('^([0-9a-f]{40}|[0-9a-f]{64})$', helper)
        self.assertIn('^([0-9a-f]{40}|[0-9a-f]{64})$', checkout)
        self.assertIn('format=sha256', checkout)
        self.assertIn('--object-format="$format"', checkout)
        self.assertIn('cat-file -t "$sha")" != commit', checkout)
        self.assertEqual(ci.count('bash tool/checkout_pinned_source.sh'), 3)
        wiki = (ROOT / 'docs' / 'wiki' / 'Build-and-Toolchain.md').read_text()
        self.assertIn('exact full 40- or 64-character commit object IDs', wiki)
        self.assertNotIn('exact 40-character revisions', wiki)

    def test_source_owned_deno_contract_is_not_duplicated(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        self.assertIn('PRODUCT: [ops, press, sentinel, library]', ci)
        self.assertNotIn('backend-sentinel-deno:', ci)

    def test_product_scoped_app_backend_and_member_gates_exist(self):
        app = (ROOT / 'tool' / 'gates_app.sh').read_text()
        backend = (ROOT / 'tool' / 'gates_backend.sh').read_text()
        member = (ROOT / 'tool' / 'gates_member.sh').read_text()
        products = ('invest', 'wellness', 'hr', 'careers', 'press', 'ops', 'sentinel', 'library')
        for product in products:
            self.assertIn(product, app)
            self.assertIn(product, backend)
        self.assertIn('cargo check -q -p dutiva_bridge --no-default-features --features "$product"', app)
        self.assertIn('bash tool/gates_member.sh "apps/$product"', app)
        self.assertIn('cross_product_browser_recovery_matrix.sh --apps "$product"', app)
        self.assertIn('linux_native_runtime.sh --apps "$product"', app)
        self.assertIn('grep -qx "  - $member" pubspec.yaml', member)
        self.assertIn('flutter pub get', member)
        self.assertIn('flutter analyze', member)
        self.assertIn('flutter test', member)
        for command in ('static', 'deno', 'sql', 'vitest', 'all'):
            self.assertIn(command, backend)
        self.assertIn('DUTIVA_BACKEND_SCRATCH_OK=1', backend)
        self.assertIn('backends/$product/supabase/functions', backend)
        scope_test = (ROOT / 'tool' / 'gate_scope_test.py').read_text()
        self.assertIn('test_browser_scope_isolates_product_apps', scope_test)
        self.assertIn('test_backend_scope_isolates_product_sources', scope_test)
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        self.assertIn('run python3 tool/gate_scope_test.py', gates)
        self.assertIn('--quick-static) dart=true; quick=true ;;', gates)
        self.assertIn('--rust-workspace) rust=true; product_features=false ;;', gates)
        self.assertIn('if $product_features; then\n    run tool/check_product_features.sh\n  fi', gates)
        self.assertIn('if $rust || ! $quick; then\n    run dart run tool/gen_crisis.dart --check\n  fi', gates)
        features = (ROOT / 'tool' / 'check_product_features.sh').read_text()
        self.assertIn('DUTIVA_PRODUCT_FEATURE_SHARDS', features)
        self.assertIn('shards=(shared "${products[@]}")', features)
        self.assertIn('check_shared_shard', features)
        self.assertIn('check_product_shard "$shard"', features)
        self.assertIn('cargo check -q -p dutiva-uniffi --no-default-features --features "$product,preview"', features)
        pre_push = (ROOT / 'tool' / 'pre_push_scoped.sh').read_text()
        self.assertIn('python3 tool/gate_scope.py rust workspace', pre_push)
        self.assertIn('python3 tool/gate_scope.py rust-product "$product" >/dev/null', pre_push)
        self.assertIn('export DUTIVA_PRODUCT_FEATURE_SHARDS=', pre_push)
        self.assertIn('mode=--quick-static', pre_push)
        self.assertIn('run_gate tool/gates.sh "$mode"', pre_push)
        self.assertIn('cannot scope pushed files; running full quick gates', pre_push)
        self.assertIn('scope resolver failed ($scope_rc); running full quick gates', pre_push)
        run_scoped = (ROOT / 'tool' / 'run_scoped.sh').read_text()
        self.assertIn('scope resolver failed ($scope_rc); running fail-open', run_scoped)

    def test_local_ci_shards_dart_members_and_product_browser_builds_independently(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        self.assertNotIn('gates-dart:\n', ci)
        member_job = ci_job(ci, 'gates-dart-member')
        self.assertIsNotNone(member_job)
        self.assertIn('extends: .local-gates', member_job)
        self.assertIn('- tool/run_scoped.sh member "$MEMBER" tool/gates_member.sh "$MEMBER"\n', member_job)
        members = [
            line.strip()[2:]
            for line in (ROOT / 'pubspec.yaml').read_text().splitlines()
            if line.startswith('  - ')
        ]
        for member in members:
            self.assertIn(f'- {member}\n', member_job)
        for name, command in (
            ('gates-browser-shared', 'bash tool/gates_browser_shared.sh'),
            ('gates-browser-library', 'bash tool/library_browser_matrix.sh'),
            ('gates-browser-invest-preview', 'bash tool/invest_browser_preview_matrix.sh'),
        ):
            job = ci_job(ci, name)
            self.assertIsNotNone(job)
            self.assertIn('extends: .local-gates', job)
            self.assertIn(command, job)
        recovery = ci_job(ci, 'gates-browser-recovery')
        self.assertIsNotNone(recovery)
        self.assertIn('PRODUCT: [careers, hr, invest, library, ops, press, sentinel, wellness]', recovery)
        self.assertIn('- tool/run_scoped.sh browser "$PRODUCT" bash tool/cross_product_browser_recovery_matrix.sh --apps "$PRODUCT"\n', recovery)
        linux = ci_job(ci, 'gates-linux-native')
        self.assertIsNotNone(linux)
        self.assertIn('PRODUCT: [invest, wellness]', linux)
        self.assertIn('- tool/run_scoped.sh linux "$PRODUCT" bash tool/linux_native_runtime.sh --apps "$PRODUCT"\n', linux)
        self.assertIn('- $MEMBER/**/*\n', member_job)
        self.assertIn('- packages/**/*\n', member_job)
        self.assertIn('- apps/$PRODUCT/**/*\n', recovery)
        self.assertIn('- tool/linux_native_runtime.py\n', linux)
        rust = ci_job(ci, 'gates-rust')
        self.assertIsNotNone(rust)
        self.assertIn('- core/**/*\n', rust)
        self.assertIn('- packages/dutiva_bridge/rust/**/*\n', rust)
        self.assertIn('- tool/gen_*_bridge.sh\n', rust)
        self.assertIn('- tool/gate_scope.py\n', rust)
        self.assertIn('- tool/gates.sh --rust-workspace\n', rust)
        rust_features = ci_job(ci, 'gates-rust-features')
        self.assertIsNotNone(rust_features)
        self.assertIn('SHARD: [shared, invest, wellness, hr, careers, press, ops, sentinel, library]', rust_features)
        self.assertIn('- tool/run_scoped.sh rust-product "$SHARD" tool/check_product_features.sh "$SHARD"\n', rust_features)
        self.assertIn('changes: *gates-rust-changes', rust_features)
        generated = ci_job(ci, 'gates-generated-strings')
        self.assertIsNotNone(generated)
        self.assertIn('- dart run tool/gen_strings.dart --check\n', generated)

    def test_backend_ci_delegates_to_the_same_product_scoped_gate(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        for name in ('backend-scratch-sql', 'backend-deno-contracts', 'backend-hr-deno', 'backend-product-deno', 'backend-hr-sql'):
            self.assertIsNotNone(ci_job(ci, name), name)
        self.assertIn('bash tool/gates_backend.sh "$PRODUCT" sql', ci_job(ci, 'backend-scratch-sql'))
        self.assertIn('bash tool/gates_backend.sh "$PRODUCT" deno', ci_job(ci, 'backend-deno-contracts'))
        self.assertIn('bash tool/gates_backend.sh hr deno', ci_job(ci, 'backend-hr-deno'))
        self.assertIn('bash tool/gates_backend.sh "$PRODUCT" deno', ci_job(ci, 'backend-product-deno'))
        self.assertIn('bash tool/gates_backend.sh hr sql', ci_job(ci, 'backend-hr-sql'))
        for name in ('backend-scratch-sql', 'backend-deno-contracts', 'backend-product-deno'):
            job = ci_job(ci, name)
            self.assertIn('- backends/$PRODUCT/**/*\n', job)
            self.assertIn("if: '$CI_PIPELINE_SOURCE == \"merge_request_event\"'", job)
            self.assertNotIn('rules: *branch-or-merge-request', job)
        for name in ('backend-hr-deno', 'backend-hr-sql', 'backend-hr-vitest'):
            job = ci_job(ci, name)
            self.assertIn('- backends/hr/**/*\n', job)
            self.assertNotIn('rules: *branch-or-merge-request', job)
        self.assertIn('bash tool/gates_backend.sh hr vitest', ci_job(ci, 'backend-hr-vitest'))
        invest_vitest = ci_job(ci, 'backend-invest-vitest')
        self.assertIsNotNone(invest_vitest)
        self.assertIn('bash tool/gates_backend.sh invest vitest', invest_vitest)
        self.assertIn('- backends/invest/**/*\n', invest_vitest)
        hr_config = (ROOT / 'tool' / 'hr-vitest' / 'vite.config.hr.ts').read_text()
        invest_config = (ROOT / 'tool' / 'hr-vitest' / 'vite.config.invest.ts').read_text()
        self.assertIn('backends/hr/supabase/functions/**/*.test.ts', hr_config)
        self.assertNotIn('backends/invest/api/cron', hr_config)
        self.assertIn('backends/invest/api/cron/**/*.test.ts', invest_config)
        self.assertNotIn('backends/hr/supabase/functions', invest_config)

    def test_local_full_gates_execute_owner_only_filesystem_contracts(self):
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        agents = (ROOT / 'AGENTS.md').read_text()
        files = (ROOT / 'packages/dutiva_files/lib/src/files_io.dart').read_text()
        harness = (ROOT / 'packages/dutiva_files/tool/filesystem_test.py').read_text()
        shared = (ROOT / 'tool' / 'gates_browser_shared.sh').read_text()
        self.assertIn('run python3 tool/vault_snapshot_blockdevice_test.py', gates)
        self.assertLess(
            gates.index('if ! $quick; then'),
            gates.index('run python3 tool/vault_snapshot_blockdevice_test.py'),
        )
        self.assertIn('run python3 packages/dutiva_files/tool/filesystem_test.py', shared)
        self.assertIn('run bash tool/gates_browser_shared.sh', gates)
        self.assertLess(
            gates.index('if ! $quick; then'),
            gates.index('run bash tool/gates_browser_shared.sh'),
        )
        self.assertIn('python3 tool/vault_snapshot_blockdevice_test.py', agents)
        self.assertIn('python3 packages/dutiva_files/tool/filesystem_test.py', agents)
        self.assertIn('final result = renameAt2(-100, source, -100, target, 1);', files)
        self.assertIn('final syncResult = _fsync(fd);', files)
        self.assertIn('_syncParentDirectory(path);', files)
        self.assertIn('RENAME_NOREPLACE', harness)
        self.assertIn('type:notFound', harness)

    def test_local_full_gates_execute_the_real_browser_voice_contract(self):
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        shared = (ROOT / 'tool' / 'gates_browser_shared.sh').read_text()
        self.assertIn('run bash tool/gates_browser_shared.sh', gates)
        self.assertIn('CHROME_EXECUTABLE="$chrome"', shared)
        self.assertIn('flutter test --platform chrome test/browser_speech_test.dart', shared)
        self.assertIn('python3 tool/test_cross_product_browser_isolation.py', shared)

    def test_browser_harnesses_retry_only_process_startup_crashes(self):
        support = (ROOT / 'tool' / 'browser_test_support.py').read_text()
        self.assertIn('browser startup retried after process launch failure', support)
        self.assertIn('Failed to launch the browser process', support)
        self.assertIn('return browser_type.launch_persistent_context(profile, **kwargs)', support)
        self.assertNotIn('wait_for_timeout', support)
        harnesses = (
            ROOT / 'apps' / 'invest' / 'test' / 'browser_copyable_text.py',
            ROOT / 'apps' / 'invest' / 'test' / 'browser_signed_export.py',
            ROOT / 'apps' / 'invest' / 'test' / 'browser_vault_matrix.py',
            ROOT / 'apps' / 'library' / 'test' / 'browser_app_matrix.py',
            ROOT / 'tool' / 'test_cross_product_browser_isolation.py',
            ROOT / 'tool' / 'test_cross_product_browser_recovery.py',
        )
        for harness in harnesses:
            text = harness.read_text()
            self.assertIn('from browser_test_support import launch_persistent_context', text, harness)
            self.assertNotIn('getattr(self.playwright, browser_name).launch_persistent_context', text, harness)

    def test_local_full_gates_execute_library_browser_matrix(self):
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        script = (ROOT / 'tool' / 'library_browser_matrix.sh').read_text()
        agents = (ROOT / 'AGENTS.md').read_text()
        self.assertIn('run bash tool/library_browser_matrix.sh', gates)
        self.assertIn('bash tool/library_browser_matrix.sh', agents)
        self.assertIn('bash tool/build_web_core.sh library', script)
        self.assertIn('flutter build web --release --wasm --no-web-resources-cdn --base-href /app/', script)
        self.assertIn('python3 apps/library/test/browser_app_matrix.py', script)
        self.assertLess(gates.index('if ! $quick; then'), gates.index('run bash tool/library_browser_matrix.sh'))
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        local = ci_job(ci, '.local-gates')
        self.assertIsNotNone(local)
        self.assertIn('tags: [dutiva-local]', local)
        self.assertIn('- if: $DUTIVA_LOCAL_RUNNER == "1"', local)
        job = ci_job(ci, 'gates-browser-library')
        self.assertIsNotNone(job)
        self.assertIn('extends: .local-gates', job)
        self.assertIn('- tool/run_scoped.sh browser library bash tool/library_browser_matrix.sh\n', job)

    def test_local_full_gates_execute_invest_browser_preview_matrix(self):
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        script = (ROOT / 'tool' / 'invest_browser_preview_matrix.sh').read_text()
        agents = (ROOT / 'AGENTS.md').read_text()
        self.assertIn('run bash tool/invest_browser_preview_matrix.sh', gates)
        self.assertIn('bash tool/invest_browser_preview_matrix.sh', agents)
        self.assertIn('bash tool/build_web_core.sh invest --dev', script)
        self.assertIn('--dart-define=DUTIVA_PREVIEW=true', script)
        self.assertIn('--dart-define=DUTIVA_PREVIEW_NOW=2027-01-15T12:00:00', script)
        self.assertIn('python3 apps/invest/test/browser_copyable_text.py', script)
        self.assertLess(
            gates.index('if ! $quick; then'),
            gates.index('run bash tool/invest_browser_preview_matrix.sh'),
        )

    def test_local_full_gates_execute_cross_product_browser_recovery_matrix(self):
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        script = (ROOT / 'tool' / 'cross_product_browser_recovery_matrix.sh').read_text()
        matrix = (ROOT / 'tool' / 'test_cross_product_browser_recovery.py').read_text()
        agents = (ROOT / 'AGENTS.md').read_text()
        self.assertIn('run bash tool/cross_product_browser_recovery_matrix.sh', gates)
        self.assertIn('bash tool/cross_product_browser_recovery_matrix.sh', agents)
        self.assertLess(
            gates.index('if ! $quick; then'),
            gates.index('run bash tool/cross_product_browser_recovery_matrix.sh'),
        )
        self.assertIn('apps=(careers hr invest library ops press sentinel wellness)', script)
        self.assertIn('for app in "${apps[@]}"; do', script)
        self.assertIn('IFS=, read -ra apps', script)
        self.assertIn('export DUTIVA_BROWSER_PRODUCTS=', script)
        self.assertIn(
            'ALL_PRODUCTS = ("careers", "hr", "invest", "library", "ops", "press", "sentinel", "wellness")',
            matrix,
        )
        self.assertIn('os.environ.get("DUTIVA_BROWSER_PRODUCTS", "")', matrix)
        self.assertIn('PRODUCTS = tuple(product for product in ALL_PRODUCTS if product in _selected_products)', matrix)
        self.assertIn('bash tool/build_web_core.sh "$app"', script)
        self.assertIn('flutter build web --release --wasm --no-web-resources-cdn --base-href /app/', script)
        self.assertIn('--dart-define=SUPABASE_URL=http://127.0.0.1:1', script)
        self.assertIn('--dart-define=SUPABASE_ANON_KEY=browser-matrix-anon-key', script)
        self.assertNotIn('DUTIVA_PREVIEW=true', script)
        self.assertIn('python3 tool/test_cross_product_browser_recovery.py', script)
        self.assertIn('BROWSER_LOCALE = {"chromium": "en-CA", "firefox": "fr-CA", "webkit": "en-CA"}', matrix)
        self.assertIn('cancelling recovery must preserve', matrix)
        self.assertIn('SQLite format 3', matrix)
        self.assertIn('wait_for_replacement_vault', matrix)
        self.assertIn('browser recovery coverage count', matrix)
        self.assertIn('"careers": "Candidate account"', matrix)
        self.assertIn('"wellness": "Connexion membre"', matrix)
        self.assertIn('copy["ready"][product]', matrix)
        self.assertIn('test_missing_isolation_never_offers_vault_recovery', matrix)
        self.assertIn('serve(product, isolated=False)', matrix)
        self.assertIn('unsupported browser setup must not offer destructive vault recovery', matrix)
        self.assertIn('browser unsupported setup coverage count', matrix)
        self.assertIn('This browser can’t run the app in this setup. Nothing was erased.', matrix)
        self.assertIn('Ce navigateur ne peut pas exécuter l’application dans cette configuration.', matrix)
        self.assertIn('synthetic vault removal failure', matrix)
        self.assertRegex(matrix, r'(?m)^[ \t]+install_remove_failure\(page\)$')
        self.assertIn('restore_remove_entry(page)', matrix)
        self.assertIn('a failed erasure must preserve the unreadable bytes', matrix)
        self.assertIn('a failed erasure must preserve the wrapping-key record', matrix)
        self.assertIn('Starting fresh did not finish. Try again.', matrix)
        self.assertIn('Repartir à neuf n’a pas abouti. Réessayez.', matrix)
        self.assertIn('test_partial_erasure_retry_recovers', matrix)
        self.assertIn('synthetic vault key deletion failure', matrix)
        self.assertRegex(matrix, r'(?m)^[ \t]+install_key_delete_failure\(page\)$')
        self.assertIn('the partial-erasure drill must first remove the vault file', matrix)
        self.assertIn('a failed key deletion must preserve the wrapping-key record', matrix)
        self.assertIn('browser partial erasure coverage count', matrix)
        self.assertIn('test_historical_partial_vault_states_fail_closed', matrix)
        self.assertIn('product = "wellness"', matrix)
        self.assertIn('library-items', matrix)
        self.assertRegex(matrix, r'(?m)^[ \t]+delete_key_record\(page, product\)$')
        self.assertRegex(matrix, r'(?m)^[ \t]+remove_vault_file\(page, product\)$')
        self.assertRegex(matrix, r'(?m)^[ \t]+write_malformed_key_record\(page, product\)$')
        self.assertRegex(matrix, r'(?m)^[ \t]+confirm_start_fresh\(page, copy\)$')
        self.assertIn('a valid vault whose key is missing must be preserved byte-for-byte', matrix)
        self.assertIn('a missing vault file must not rotate or erase the surviving key', matrix)
        self.assertIn('a valid vault whose key record is malformed must be preserved byte-for-byte', matrix)
        self.assertIn('browser historical partial coverage count', matrix)
        self.assertIn('test_save_failure_warning_retries_in_every_product', matrix)
        self.assertRegex(matrix, r'(?m)^[ \t]+install_vault_write_failure\(context\)$')
        self.assertIn("localStorage.setItem('__dutivaVaultWriteFailures', '0')", matrix)
        self.assertIn('copy["save"]', matrix)
        self.assertRegex(matrix, r'(?m)^[ \t]+assert_chromium_accessibility_text\($')
        self.assertIn('the forced write failure must not leave a partial vault', matrix)
        self.assertIn('the retried vault bytes must survive browser tab reopen byte-for-byte', matrix)
        self.assertIn('no unnecessary vault rewrite after tab reopen', matrix)
        self.assertIn('sessionStorage.getItem(attemptsKey)', matrix)
        self.assertIn('def vault_write_attempts(page):', matrix)
        self.assertIn('a successful retry must clear the durable-save warning', matrix)
        self.assertIn('browser save retry coverage count', matrix)
        self.assertIn('BROWSER_UI_TIMEOUT = 45000', matrix)
        self.assertIn('BROWSER_NAVIGATION_TIMEOUT = 60000', matrix)
        self.assertIn('timeout=BROWSER_UI_TIMEOUT', matrix)
        self.assertIn('goto_page(page, base + "/app/", wait_until="domcontentloaded")', matrix)
        self.assertIn('launch_persistent_context(playwright, browser_name, profile, locale=locale)', matrix)
        self.assertIn('launch_browser_context(', matrix)
        self.assertIn('Products are independent browser namespaces.', matrix)
        self.assertIn('Give each product its own process/profile', matrix)
        self.assertIn('close_current_context()', matrix)
        self.assertIn('removeEntry failure injection did not install', matrix)
        self.assertIn('IndexedDB key-delete failure injection did not install', matrix)
        self.assertNotIn('timeout=10000', matrix)

    def test_invest_postgrest_entrypoint_executes_export_authentication_contract(self):
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        mode = backend[backend.index('  invest-postgrest)'):backend.index('  wellness-postgrest)')]
        self.assertIn('clean python3 backends/invest/supabase/tests/row_sync_postgrest.py', mode)
        self.assertIn('clean python3 backends/invest/supabase/tests/export_paging_postgrest.py', mode)
        self.assertIn('clean python3 backends/invest/supabase/tests/internal_tier_postgrest.py', mode)
        self.assertIn('clean python3 backends/invest/supabase/tests/realized_export_postgrest_auth.py', mode)

    def test_wellness_postgrest_entrypoint_executes_real_core_contract(self):
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        self.assertIn('clean python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py', backend)
        self.assertIn('class CoreGateway', harness)
        self.assertIn('drop_first_journal_sync', harness)
        self.assertIn('dropped_journal_sync != 1', harness)
        self.assertIn('wellness-row-sync-probe', harness)
        self.assertIn('"--features", "wellness"', harness)
        self.assertIn('write_state != "1|0|1"', harness)
        self.assertIn('delete_state != "0|1|2|1|1"', harness)
        self.assertIn('real public Wellness core upsert/delete round trip', harness)
        self.assertIn('wellness core write probe: ', harness)
        self.assertIn('wellness core delete probe: ', harness)
        self.assertIn('wellness core multi-device probe: ', harness)
        self.assertIn('pull_core_entries', harness)
        self.assertIn('require_exact_core_entries', harness)
        self.assertIn('multi_state != "0|1|2|2|4|3|1"', harness)
        self.assertIn('and multi-device convergence', harness)
        self.assertIn('first sync after the dropped committed response', probe)
        self.assertIn('deleted journal row survived resync', probe)
        self.assertIn('staged journal row was already synced', probe)
        self.assertIn('"pull" =>', probe)

    def test_wellness_journal_conditional_writes_are_end_to_end(self):
        migration = (
            ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations'
            / '20261221000000_journal_conditional_writes.sql'
        ).read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        core = (ROOT / 'core' / 'dutiva-core' / 'src' / 'journal.rs').read_text()
        days = (ROOT / 'core' / 'dutiva-core' / 'src' / 'days.rs').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0069_journal_server_revisions.sql').read_text()

        self.assertGreaterEqual(migration.count('p_base_revision bigint'), 2)
        self.assertIn('p_enforce_base boolean', migration)
        self.assertIn('p_compatible_legacy_fingerprint text', migration)
        self.assertIn('upgraded retry', migration)
        self.assertIn('changing only the base remains `key_conflict`', migration)
        self.assertIn("'base_revision', p_base_revision", migration)
        self.assertGreaterEqual(migration.count("raise exception 'sync_conflict'"), 4)
        self.assertIn('historic unconditional behavior', migration)
        self.assertIn('stale writes fail with sync_conflict', migration)
        self.assertIn('ALTER TABLE journal_entries ADD COLUMN server_revision INTEGER;', schema)
        self.assertIn('0069_journal_server_revisions.sql', store)
        self.assertIn('pub base_revision: Option<i64>', core)
        self.assertIn('pub sync_revision: i64', core)
        self.assertIn('server_revision = CASE', core)
        self.assertIn('revision > sent OR error IS NOT NULL', days)
        self.assertIn('sync_error: r.get(5)?', days)
        self.assertIn('sync_error: r.get(6)?', days)
        types = (ROOT / 'core' / 'dutiva-types' / 'src' / 'wellness.rs').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        cards = (ROOT / 'apps' / 'wellness' / 'lib' / 'days_cards.dart').read_text()
        shared_line = (ROOT / 'apps' / 'wellness' / 'lib' / 'sync_state_line.dart').read_text()
        app_test = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        today = (ROOT / 'packages' / 'dutiva_l10n' / 'lib' / 'src' / 'wellness' / 'today.dart').read_text()
        self.assertIn('pub sync_error: Option<String>', types)
        self.assertIn('pub sync_error: Option<String>', uniffi)
        self.assertIn('final String? syncError;', bridge)
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        kotlin_journal = kotlin[kotlin.index('data class JournalEntry'):]
        kotlin_journal = kotlin_journal[:kotlin_journal.index('public object FfiConverterTypeJournalEntry')]
        swift_journal = swift[swift.index('public struct JournalEntry'):]
        swift_journal = swift_journal[:swift_journal.index('public struct FfiConverterTypeJournalEntry')]
        self.assertIn('var `syncError`: kotlin.String?', kotlin_journal)
        self.assertIn('public var syncError: String?', swift_journal)
        self.assertIn('phone_row.sync_error.as_deref(), Some("sync_conflict")', api)
        self.assertIn("'sync_conflict' => conflictMessage", shared_line)
        self.assertIn('this.conflictMessage = WellnessToday.syncConflict', shared_line)
        self.assertIn('this.pendingMessage = WellnessToday.syncPending', shared_line)
        self.assertIn(
            "stateKey: ValueKey('entry-sync-state-${e.id}'),\n"
            '              pendingSync: e.pendingSync,\n'
            '              syncError: e.syncError,\n'
            '            ),',
            cards,
        )
        self.assertIn('static const syncConflict', today)
        self.assertIn('static const syncRefused', today)
        self.assertIn('a conflicted journal page says so without exposing the server code', app_test)
        self.assertIn('a conflicted journal page says so in French', app_test)
        self.assertIn('another refused journal page says the version was not erased without the code', app_test)
        self.assertIn('an unadmitted journal page says it is waiting to sync', app_test)
        self.assertIn('"p_base_revision": e.base_revision', supabase)
        self.assertIn('local_day,updated_at,sync_revision', supabase)
        self.assertIn('a_stale_journal_edit_is_refused_without_losing_the_local_words', api)
        self.assertIn('a_clean_legacy_journal_row_reconciles_its_server_revision_on_pull', api)
        self.assertIn('conditional write exact state failed', harness)
        self.assertIn('stale delete was not refused', harness)
        self.assertIn('altered conditional operation was not refused', harness)
        self.assertIn('altered conditional base was not refused', harness)
        self.assertIn('unknown-base update was not refused', harness)
        self.assertIn('future-clock stale write was not refused', harness)
        self.assertIn('wellness conditional clock-skew probe: state=', harness)
        self.assertIn('upgraded retry did not replay the legacy receipt', harness)
        self.assertIn('upgraded retry did not replay the legacy update receipt', harness)
        self.assertIn('same-row stale offline edit was not rejected as a conflict', harness)
        self.assertIn('conflicting offline edit was not preserved pending on its device', harness)
        self.assertIn('wellness core same-row conflict probe: ', harness)
        self.assertIn('same-row conflict preservation', harness)
        self.assertIn('"stage-edit" =>', probe)
        self.assertIn('edited journal row state was wrong', probe)
        self.assertIn(
            '"id": row.id.clone(),\n'
            '                "body": row.body.clone(),\n'
            '                "pending_sync": row.pending_sync,\n'
            '                "sync_error": row.sync_error.clone(),',
            probe,
        )
        self.assertIn('delta_conflict_row.get("sync_error") != "sync_conflict"', harness)
        self.assertIn('"conflict_error_exposed"', harness)

        conflict_schema = (
            ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0076_journal_conflict_copies.sql'
        ).read_text()
        facade = (ROOT / 'core' / 'dutiva-core' / 'src' / 'wellness_facade.rs').read_text()
        bridge_rust = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        self.assertIn('ALTER TABLE journal_entries ADD COLUMN server_copy_read INTEGER NOT NULL DEFAULT 0', conflict_schema)
        self.assertIn('ALTER TABLE journal_entries ADD COLUMN server_copy_body TEXT;', conflict_schema)
        self.assertIn('ALTER TABLE journal_entries ADD COLUMN server_copy_revision INTEGER;', conflict_schema)
        self.assertIn('const SCHEMA_VERSION: usize = MIGRATIONS.len();', store)
        self.assertIn('0076_journal_conflict_copies.sql', store)
        self.assertIn('server_copy_read = 1', core)
        self.assertIn('server_copy_body = ?2', core)
        self.assertIn('pub(crate) fn journal_use_server_row', core)
        self.assertIn('pub(crate) fn journal_keep_local_row', core)
        self.assertIn('revision + 1', core)
        self.assertIn('Uuid::new_v4().to_string()', core)
        self.assertIn('pub fn journal_use_server_row(&self, id: &str)', facade)
        self.assertIn('pub fn journal_keep_local_row(&self, id: &str)', facade)
        self.assertIn('pub fn journal_use_server_row(&self, id: String)', bridge_rust)
        self.assertIn('pub fn journal_keep_local_row(&self, id: String)', bridge_rust)
        self.assertIn('pub fn journal_use_server_row(&self, id: String)', uniffi)
        self.assertIn('pub fn journal_keep_local_row(&self, id: String)', uniffi)
        self.assertIn('journalUseServerRow(', bridge)
        self.assertIn('journalKeepLocalRow(', bridge)
        self.assertIn('journalUseServerRow', kotlin)
        self.assertIn('journalKeepLocalRow', kotlin)
        self.assertIn('journalUseServerRow', swift)
        self.assertIn('journalKeepLocalRow', swift)
        self.assertIn('a_conflicted_journal_row_keeps_the_authoritative_copy_for_resolution', api)
        self.assertIn('a_conflicted_journal_edit_stays_marked_until_keep_local_rebases_it', api)
        self.assertIn('"journal-use-server" =>', probe)
        self.assertIn('"journal-keep-local" =>', probe)
        self.assertIn('accepting the authoritative journal copy did not reconcile the row', harness)
        self.assertIn('keeping the local journal copy did not rebase it pending', harness)
        self.assertIn('journal conflict-resolution receipt state failed', harness)
        self.assertIn('wellness core journal conflict-resolution probe: ', harness)

    def test_wellness_record_conflict_resolution_is_end_to_end(self):
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0077_record_conflict_copies.sql').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        record = (ROOT / 'core' / 'dutiva-core' / 'src' / 'record.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        facade = (ROOT / 'core' / 'dutiva-core' / 'src' / 'wellness_facade.rs').read_text()
        bridge_rust = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        self.assertIn('ALTER TABLE record_items ADD COLUMN server_copy_read INTEGER NOT NULL DEFAULT 0', schema)
        self.assertIn('ALTER TABLE record_items ADD COLUMN server_copy_title TEXT;', schema)
        self.assertIn('ALTER TABLE record_items ADD COLUMN server_copy_revision INTEGER;', schema)
        self.assertIn('const SCHEMA_VERSION: usize = MIGRATIONS.len();', store)
        self.assertIn('0077_record_conflict_copies.sql', store)
        self.assertIn('server_copy_read = 1', record)
        self.assertIn('server_copy_title = ?3', record)
        self.assertIn('server_copy_revision = ?8', record)
        self.assertIn('pub(crate) fn record_use_server_row', record)
        self.assertIn('pub(crate) fn record_keep_local_row', record)
        self.assertIn('revision = ?2', record)
        self.assertIn('Uuid::new_v4().to_string()', record)
        self.assertIn('pub fn record_use_server_row(&self, id: &str)', facade)
        self.assertIn('pub fn record_keep_local_row(&self, id: &str)', facade)
        self.assertIn('pub fn record_use_server_row(&self, id: String)', bridge_rust)
        self.assertIn('pub fn record_keep_local_row(&self, id: String)', bridge_rust)
        self.assertIn('recordUseServerRow(', bridge)
        self.assertIn('recordKeepLocalRow(', bridge)
        self.assertIn('pub fn record_use_server_row(&self, id: String)', uniffi)
        self.assertIn('pub fn record_keep_local_row(&self, id: String)', uniffi)
        self.assertIn('recordUseServerRow', kotlin)
        self.assertIn('recordKeepLocalRow', kotlin)
        self.assertIn('recordUseServerRow', swift)
        self.assertIn('recordKeepLocalRow', swift)
        self.assertIn('a_conflicted_record_row_keeps_the_authoritative_copy_for_resolution', api)
        self.assertIn('a_conflicted_record_choice_stays_marked_until_keep_local_rebases_it', api)
        self.assertIn('"record-use-server" =>', probe)
        self.assertIn('"record-keep-local" =>', probe)
        self.assertIn('accepting the authoritative record copy did not reconcile the row', harness)
        self.assertIn('record use-server mutated the authoritative row or receipts', harness)
        self.assertIn('keeping the local record delete did not preserve the hidden row', harness)
        self.assertIn('record keep-local row/receipt/tombstone state failed', harness)
        self.assertIn('wellness core record conflict-resolution probe: ', harness)

    def test_wellness_guide_conflict_resolution_is_end_to_end(self):
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0078_guide_conflict_copies.sql').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        guide = (ROOT / 'core' / 'dutiva-core' / 'src' / 'guide.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        facade = (ROOT / 'core' / 'dutiva-core' / 'src' / 'wellness_facade.rs').read_text()
        bridge_rust = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        self.assertIn('ALTER TABLE guide_lines ADD COLUMN server_copy_read INTEGER NOT NULL DEFAULT 0', schema)
        self.assertIn('ALTER TABLE guide_lines ADD COLUMN server_copy_body TEXT;', schema)
        self.assertIn('ALTER TABLE guide_lines ADD COLUMN server_copy_archived_at TEXT;', schema)
        self.assertIn('ALTER TABLE guide_lines ADD COLUMN server_copy_revision INTEGER;', schema)
        self.assertIn('const SCHEMA_VERSION: usize = MIGRATIONS.len();', store)
        self.assertIn('0078_guide_conflict_copies.sql', store)
        self.assertIn('server_copy_read = 1', guide)
        self.assertIn('server_copy_body = ?4', guide)
        self.assertIn('server_copy_revision = ?16', guide)
        self.assertIn('pub(crate) fn guide_use_server_line', guide)
        self.assertIn('pub(crate) fn guide_keep_local_line', guide)
        self.assertIn('error IN (\'sync_conflict\', \'key_conflict\') THEN error ELSE NULL END', guide)
        self.assertIn('Uuid::new_v4().to_string()', guide)
        self.assertIn('conflicted_guide_line_ids', guide)
        self.assertIn('or=(archived_at.is.null,id.in.({}))', supabase)
        self.assertIn('pub fn guide_use_server_line(&self, id: &str)', facade)
        self.assertIn('pub fn guide_keep_local_line(&self, id: &str)', facade)
        self.assertIn('pub fn guide_use_server_line(&self, id: String)', bridge_rust)
        self.assertIn('pub fn guide_keep_local_line(&self, id: String)', bridge_rust)
        self.assertIn('guideUseServerLine(', bridge)
        self.assertIn('guideKeepLocalLine(', bridge)
        self.assertIn('pub fn guide_use_server_line(&self, id: String)', uniffi)
        self.assertIn('pub fn guide_keep_local_line(&self, id: String)', uniffi)
        self.assertIn('guideUseServerLine', kotlin)
        self.assertIn('guideKeepLocalLine', kotlin)
        self.assertIn('guideUseServerLine', swift)
        self.assertIn('guideKeepLocalLine', swift)
        self.assertIn('a_conflicted_guide_line_keeps_the_authoritative_copy_for_resolution', api)
        self.assertIn('a_conflicted_guide_edit_stays_marked_until_keep_local_rebases_it', api)
        self.assertIn('an_archived_authoritative_guide_line_is_resolution_evidence', api)
        self.assertIn('a_conflicted_guide_archive_can_be_kept_as_a_deliberate_new_operation', api)
        self.assertIn('matching_archived_guide_conflicts_resolve_without_a_network_mutation', api)
        self.assertIn('"guide-use-server" =>', probe)
        self.assertIn('"guide-keep-local" =>', probe)
        self.assertIn('guide use-server reconciliation failed', harness)
        self.assertIn('guide use-server mutated or lost authoritative state', harness)
        self.assertIn('guide keep-local reconciliation staging failed', harness)
        self.assertIn('guide keep-local authoritative state failed', harness)
        self.assertIn('archived guide keep-local reconciliation failed', harness)
        self.assertIn('archived guide resolution authoritative state failed', harness)
        self.assertIn('local-archive guide keep-local reconciliation failed', harness)
        self.assertIn('local-archive guide resolution authoritative state failed', harness)
        self.assertIn('matching-archive guide use-server reconciliation failed', harness)
        self.assertIn('matching-archive guide resolution mutated or lost authoritative state', harness)
        self.assertIn('wellness core guide conflict-resolution probe: ', harness)

    def test_wellness_journey_conflict_resolution_is_end_to_end(self):
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0079_journey_conflict_copies.sql').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        account = (ROOT / 'core' / 'dutiva-core' / 'src' / 'account.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        facade = (ROOT / 'core' / 'dutiva-core' / 'src' / 'wellness_facade.rs').read_text()
        bridge_rust = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        self.assertIn('ALTER TABLE journey_privacy ADD COLUMN server_copy_read INTEGER NOT NULL DEFAULT 0', schema)
        self.assertIn('ALTER TABLE journey_privacy ADD COLUMN server_copy_allowed INTEGER;', schema)
        self.assertIn('ALTER TABLE journey_privacy ADD COLUMN server_copy_revision INTEGER;', schema)
        self.assertIn('const SCHEMA_VERSION: usize = MIGRATIONS.len();', store)
        self.assertIn('0079_journey_conflict_copies.sql', store)
        self.assertIn('capture_journey_server_copies', account)
        self.assertIn('server_copy_allowed = ?2, server_copy_revision = ?3', account)
        self.assertIn('pub(crate) fn journey_use_server_part', account)
        self.assertIn('pub(crate) fn journey_keep_local_part', account)
        self.assertIn('journey_privacy_side_effects', account)
        self.assertIn("journey_privacy.error IN ('sync_conflict', 'key_conflict')", account)
        self.assertIn('Uuid::new_v4().to_string()', account)
        self.assertIn('pub fn journey_use_server_part(&self, part: &str)', facade)
        self.assertIn('pub fn journey_keep_local_part(&self, part: &str)', facade)
        self.assertIn('pub fn journey_use_server_part(&self, part: String)', bridge_rust)
        self.assertIn('pub fn journey_keep_local_part(&self, part: String)', bridge_rust)
        self.assertIn('journeyUseServerPart(', bridge)
        self.assertIn('journeyKeepLocalPart(', bridge)
        self.assertIn('pub fn journey_use_server_part(&self, part: String)', uniffi)
        self.assertIn('pub fn journey_keep_local_part(&self, part: String)', uniffi)
        self.assertIn('journeyUseServerPart', kotlin)
        self.assertIn('journeyKeepLocalPart', kotlin)
        self.assertIn('journeyUseServerPart', swift)
        self.assertIn('journeyKeepLocalPart', swift)
        self.assertIn('a_conflicted_journey_switch_keeps_the_authoritative_choice_for_resolution', api)
        self.assertIn('a_conflicted_journey_switch_can_be_kept_as_a_deliberate_new_operation', api)
        self.assertIn('a_further_conflicted_journey_choice_stays_marked_until_explicit_resolution', api)
        self.assertIn('accepting_an_open_journey_server_choice_reapplies_the_privacy_consequences', api)
        self.assertIn('"journey-use-server" =>', probe)
        self.assertIn('"journey-keep-local" =>', probe)
        self.assertIn('journey use-server reconciliation did not accept the authoritative choice', harness)
        self.assertIn('journey keep-local reconciliation did not preserve the local choice', harness)
        self.assertIn('journey conflict-resolution reconciliation failed', harness)
        self.assertIn('wellness core journey consent conflict-resolution probe: ', harness)

    def test_wellness_journey_conflict_visibility_is_end_to_end(self):
        account = (ROOT / 'core' / 'dutiva-core' / 'src' / 'account.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        facade = (ROOT / 'core' / 'dutiva-core' / 'src' / 'wellness_facade.rs').read_text()
        bridge_rust = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        core_port = (ROOT / 'apps' / 'wellness' / 'lib' / 'core_port.dart').read_text()
        vault = (ROOT / 'apps' / 'wellness' / 'lib' / 'vault.dart').read_text()
        card = (ROOT / 'apps' / 'wellness' / 'lib' / 'journey_privacy.dart').read_text()
        strings = (ROOT / 'packages' / 'dutiva_l10n' / 'lib' / 'src' / 'wellness' / 'record.dart').read_text()
        fake = (ROOT / 'apps' / 'wellness' / 'test' / 'fake_core.dart').read_text()
        widget = (ROOT / 'apps' / 'wellness' / 'test' / 'journey_privacy_test.dart').read_text()
        kotlin_test = (ROOT / 'apps' / 'invest-wear' / 'core-check' / 'src' / 'test' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'CoreFromKotlinTest.kt').read_text()
        swift_test = (ROOT / 'bindings' / 'uniffi' / 'swift-check' / 'Tests' / 'DutivaCoreTests' / 'CoreFromSwiftTests.swift').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        self.assertIn('pub(crate) fn journey_sync_error', account)
        self.assertIn('transport state, never member-facing copy', account)
        self.assertIn('a_conflicted_journey_switch_exposes_its_transport_state', api)
        self.assertIn('pub fn journey_sync_error(&self, part: &str)', facade)
        self.assertIn('pub fn journey_sync_error(&self, part: String)', bridge_rust)
        self.assertIn('journeySyncError(', bridge)
        self.assertIn('pub fn journey_sync_error(&self, part: String)', uniffi)
        self.assertIn('journeySyncError', kotlin)
        self.assertIn('journeySyncError', swift)
        self.assertIn('assertNull(core.journeySyncError("mood_chart"))', kotlin_test)
        self.assertIn('journeySyncError(part: "mood_chart") == nil', swift_test)
        self.assertIn('Future<String?> journeySyncError(String part);', core_port)
        self.assertIn('journeySyncErrors', vault)
        self.assertIn('journey-privacy-sync-$part', card)
        self.assertIn('journeySyncConflict', strings)
        self.assertIn('journeySyncErrors', fake)
        self.assertIn('a conflicted journey choice is visible without erasing the local choice', widget)
        self.assertIn('a conflicted journey choice is visible in French', widget)
        self.assertIn('"journey-sync-error" =>', probe)
        self.assertIn('journey consent conflict visibility was not exposed by the real core', harness)
        self.assertIn('wellness core journey consent conflict-visibility probe: ', harness)

    def test_wellness_habit_conflict_visibility_is_end_to_end(self):
        types = (ROOT / 'core' / 'dutiva-types' / 'src' / 'wellness.rs').read_text()
        habits = (ROOT / 'core' / 'dutiva-core' / 'src' / 'habits.rs').read_text()
        moments = (ROOT / 'core' / 'dutiva-core' / 'src' / 'moments.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        bridge_rust = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        kotlin_test = (ROOT / 'apps' / 'invest-wear' / 'core-check' / 'src' / 'test' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'CoreFromKotlinTest.kt').read_text()
        swift_test = (ROOT / 'bindings' / 'uniffi' / 'swift-check' / 'Tests' / 'DutivaCoreTests' / 'CoreFromSwiftTests.swift').read_text()
        card = (ROOT / 'apps' / 'wellness' / 'lib' / 'habits_card.dart').read_text()
        strings = (ROOT / 'packages' / 'dutiva_l10n' / 'lib' / 'src' / 'wellness' / 'today.dart').read_text()
        fake = (ROOT / 'apps' / 'wellness' / 'test' / 'fake_core.dart').read_text()
        widget = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        for field in (
            'habit_pending_sync',
            'habit_sync_error',
            'tick_pending_sync',
            'tick_sync_error',
        ):
            self.assertIn(f'pub {field}', types)
            self.assertIn(f'pub {field}', bridge_rust)
            self.assertIn(f'pub {field}', uniffi)
        self.assertIn('h.revision > h.sent OR h.error IS NOT NULL', habits)
        self.assertIn('l.revision > l.sent OR l.error IS NOT NULL', habits)
        self.assertIn('habitPendingSync', bridge)
        self.assertIn('habitSyncError', bridge)
        self.assertIn('tickPendingSync', bridge)
        self.assertIn('tickSyncError', bridge)
        self.assertIn('habitPendingSync', kotlin)
        self.assertIn('habitSyncError', kotlin)
        self.assertIn('tickPendingSync', kotlin)
        self.assertIn('tickSyncError', kotlin)
        self.assertIn('habitPendingSync', swift)
        self.assertIn('habitSyncError', swift)
        self.assertIn('tickPendingSync', swift)
        self.assertIn('tickSyncError', swift)
        self.assertIn('assertTrue(habitRow.habitPendingSync)', kotlin_test)
        self.assertIn('assertTrue(habitRow.tickPendingSync)', kotlin_test)
        self.assertIn('habitRow?.habitPendingSync == true', swift_test)
        self.assertIn('habitRow?.tickPendingSync == true', swift_test)
        self.assertIn('a_refused_habit_edit_remains_visibly_pending', api)
        self.assertIn('a_stale_tick_retick_is_refused_without_overwriting_the_untick', api)
        self.assertIn('a conflicted completed tick keeps its habit visible in the feed', api)
        self.assertIn('all.iter().any(|h| h.pending_sync)', moments)
        self.assertIn('cleanly synchronized completed habit leaves the feed for the day', api)
        self.assertIn('"habit_pending_sync": row.habit_pending_sync', probe)
        self.assertIn('"habit_sync_error": row.habit_sync_error.clone()', probe)
        self.assertIn('"tick_pending_sync": row.tick_pending_sync', probe)
        self.assertIn('"tick_sync_error": row.tick_sync_error.clone()', probe)
        self.assertIn('habit conflict visibility was not exposed independently by the real core', harness)
        self.assertIn('habit-tick conflict visibility was not exposed independently by the real core', harness)
        self.assertIn('wellness core habit conflict-visibility probe: ', harness)
        self.assertIn('wellness core habit-tick conflict-visibility probe: ', harness)
        self.assertIn('habit-sync-state-${h.id}', card)
        self.assertIn('habit-tick-sync-state-${h.id}', card)
        self.assertIn('habitSyncConflict', strings)
        self.assertIn('habitSyncRefused', strings)
        self.assertIn('habitTickSyncConflict', strings)
        self.assertIn('habitTickSyncRefused', strings)
        self.assertIn('habitSyncErrors', fake)
        self.assertIn('tickSyncErrors', fake)
        self.assertIn('dayHabits.any((h) => h.pendingSync)', fake)
        self.assertIn('a conflicted habit says so without erasing the local version', widget)
        self.assertIn('a conflicted habit tick says so in French without erasing the local answer', widget)
        self.assertIn('await tester.tap(find.byKey(ValueKey(\'habit-tick-sync-state-$id\')))', widget)
        self.assertIn("find.textContaining('sync_conflict'), findsNothing", widget)

    def test_wellness_checkin_conflict_resolution_is_end_to_end(self):
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0080_checkin_conflict_copies.sql').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        checkin = (ROOT / 'core' / 'dutiva-core' / 'src' / 'checkin.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        facade = (ROOT / 'core' / 'dutiva-core' / 'src' / 'wellness_facade.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        bridge_rust = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        kotlin_test = (ROOT / 'apps' / 'invest-wear' / 'core-check' / 'src' / 'test' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'CoreFromKotlinTest.kt').read_text()
        swift_test = (ROOT / 'bindings' / 'uniffi' / 'swift-check' / 'Tests' / 'DutivaCoreTests' / 'CoreFromSwiftTests.swift').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        clear_upsert = (ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations' / '20261223000000_checkin_content_clear_upsert.sql').read_text()

        self.assertIn('content_copy_revision', schema)
        self.assertIn('mode_copy_revision', schema)
        self.assertIn('0080_checkin_conflict_copies.sql', store)
        self.assertIn('const SCHEMA_VERSION: usize = MIGRATIONS.len();', store)
        self.assertIn('migrated_vault_reopens_at_current_schema', store)
        self.assertIn('migrations_are_idempotent', store)
        for method in (
            'checkin_use_server_content',
            'checkin_keep_local_content',
            'checkin_use_server_mode',
            'checkin_keep_local_mode',
        ):
            self.assertIn(method, checkin)
            self.assertIn(method, facade)
            self.assertIn(method, bridge_rust)
            self.assertIn(method, uniffi)
        self.assertIn('checkinUseServerContent', bridge)
        self.assertIn('checkinKeepLocalContent', bridge)
        self.assertIn('checkinUseServerMode', bridge)
        self.assertIn('checkinKeepLocalMode', bridge)
        self.assertIn('checkinUseServerContent', kotlin)
        self.assertIn('checkinKeepLocalMode', kotlin)
        self.assertIn('checkinUseServerContent', swift)
        self.assertIn('checkinKeepLocalMode', swift)
        self.assertIn('core.checkinUseServerContent("2026-11-11")', kotlin_test)
        self.assertIn('core.checkinKeepLocalMode("2026-11-11")', kotlin_test)
        self.assertIn('core.checkinUseServerContent(day: "2026-11-11")', swift_test)
        self.assertIn('core.checkinKeepLocalMode(day: "2026-11-11")', swift_test)
        self.assertIn('conflicted_checkin_days', checkin)
        self.assertIn('apply_checkin_authoritative_absences', checkin)
        self.assertIn('delete_empty_clean_checkin', checkin)
        self.assertIn('fetch_checkins(token, KEPT, &conflicted_days)', checkin)
        self.assertIn('checkin_resolution_reads_a_conflict_outside_the_recent_window', api)
        self.assertIn('checkin_resolution_reads_an_authoritative_content_clear_when_the_row_is_gone', api)
        self.assertIn('checkin_use_server_resolution_accepts_an_authoritative_content_clear', api)
        self.assertIn('checkin_use_server_resolution_preserves_independent_groups', api)
        self.assertIn('checkin_keep_local_content_rebases_the_exact_local_version', api)
        self.assertIn('day_mode_use_server_resolution_accepts_an_authoritative_clear', api)
        self.assertIn('day_mode_keep_local_resolution_rebases_the_exact_local_choice', api)
        self.assertIn('"checkin-get" =>', probe)
        self.assertIn('"checkin-clear-content" =>', probe)
        for mode in (
            'checkin-use-server-content',
            'checkin-keep-local-content',
            'checkin-use-server-mode',
            'checkin-keep-local-mode',
        ):
            self.assertIn(mode, probe)
            self.assertIn(mode, harness)
        self.assertIn('user_id, day, mood, energy, sensory_load, mira_reads, note, day_mode', clear_upsert)
        self.assertIn("nullif(btrim(p_note), ''), v_mode", clear_upsert)
        self.assertIn('checkin-clear-content', harness)
        self.assertIn('authoritative content clear was not admitted cleanly', harness)
        self.assertIn('absent-row check-in conflict-resolution probe', harness)
        self.assertIn('clean_mode_cleared', harness)
        self.assertIn('use_server_content_clear', harness)
        self.assertIn('out-of-window check-in conflict-resolution probe', harness)
        self.assertIn('outside_recent_window', harness)
        self.assertIn('outside the recent pull window', harness)
        self.assertIn('content_use_server_without_network_mutation', harness)
        self.assertIn('mode_use_server_without_network_mutation', harness)
        self.assertIn('portal_checkin_sync_states?select=day,content_revision,mode_revision&day=in.', supabase)
        self.assertIn('authoritative_mode_clear', harness)
        self.assertIn('check-in/day-mode conflict-resolution reconciliation', harness)

    def test_wellness_checkin_conflict_visibility_is_end_to_end(self):
        checkin = (ROOT / 'core' / 'dutiva-core' / 'src' / 'checkin.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        bridge_rust = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        kotlin_test = (ROOT / 'apps' / 'invest-wear' / 'core-check' / 'src' / 'test' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'CoreFromKotlinTest.kt').read_text()
        swift_test = (ROOT / 'bindings' / 'uniffi' / 'swift-check' / 'Tests' / 'DutivaCoreTests' / 'CoreFromSwiftTests.swift').read_text()
        card = (ROOT / 'apps' / 'wellness' / 'lib' / 'checkin_card.dart').read_text()
        feed = (ROOT / 'apps' / 'wellness' / 'lib' / 'feed_screen.dart').read_text()
        strings = (ROOT / 'packages' / 'dutiva_l10n' / 'lib' / 'src' / 'wellness' / 'today.dart').read_text()
        fake = (ROOT / 'apps' / 'wellness' / 'test' / 'fake_core.dart').read_text()
        widget = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        self.assertIn('pub mode_refused: Option<String>', checkin)
        self.assertIn('transport\n    /// state, never member-facing copy', checkin)
        self.assertIn('held.mode_refused.as_deref(), Some("sync_conflict")', api)
        self.assertIn('pub mode_refused: Option<String>', bridge_rust)
        self.assertIn('modeRefused', bridge)
        self.assertIn('pub mode_refused: Option<String>', uniffi)
        self.assertIn('modeRefused', kotlin)
        self.assertIn('modeRefused', swift)
        self.assertIn('assertNull(saved.modeRefused)', kotlin_test)
        self.assertIn('saved.modeRefused == nil', swift_test)
        self.assertIn('"mode_refused": row.mode_refused.clone()', probe)
        self.assertIn('misreported as a check-in content refusal', harness)
        self.assertIn('"stale_refused_visible": True', harness)
        self.assertIn('"stale_mode_refused_visible": True', harness)
        self.assertIn('check-in/day-mode conflict visibility', harness)
        self.assertIn('checkin-content-sync', card)
        self.assertIn('checkin-mode-sync', card)
        self.assertIn('checkin-content-sync', feed)
        self.assertIn('checkin-mode-sync', feed)
        self.assertIn('checkinSyncConflict', strings)
        self.assertIn('dayModeSyncConflict', strings)
        self.assertIn('modeRefused: existing?.modeRefused', fake)
        self.assertIn('refused: c?.refused', fake)
        self.assertIn('a conflicted check-in is visible without erasing the local version', widget)
        self.assertIn('a conflicted day mode is visible in French without erasing the local choice', widget)

    def test_wellness_record_conflict_visibility_is_end_to_end(self):
        types = (ROOT / 'core' / 'dutiva-types' / 'src' / 'wellness.rs').read_text()
        record = (ROOT / 'core' / 'dutiva-core' / 'src' / 'record.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        bridge_mirror = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        shared_line = (ROOT / 'apps' / 'wellness' / 'lib' / 'sync_state_line.dart').read_text()
        days = (ROOT / 'apps' / 'wellness' / 'lib' / 'days_cards.dart').read_text()
        screen = (ROOT / 'apps' / 'wellness' / 'lib' / 'record_screen.dart').read_text()
        app_test = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        fake = (ROOT / 'apps' / 'wellness' / 'test' / 'fake_core.dart').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        def rust_struct(source, name):
            start = source.index(f'pub struct {name}')
            return source[start:source.index('\n}\n', start)]

        types_record = rust_struct(types, 'RecordItem')
        mirror_record = rust_struct(bridge_mirror, '_RecordItem')
        uniffi_record = rust_struct(uniffi, 'RecordItem')
        bridge_record = bridge[bridge.index('class RecordItem'):bridge.index('class RecordLine')]
        kotlin_record = kotlin[kotlin.index('data class RecordItem'):]
        kotlin_record = kotlin_record[:kotlin_record.index('public object FfiConverterTypeRecordItem')]
        swift_record = swift[swift.index('public struct RecordItem'):]
        swift_record = swift_record[:swift_record.index('public struct FfiConverterTypeRecordItem')]

        self.assertIn('pub sync_error: Option<String>', types_record)
        self.assertIn('sync_error: r.get(8)?', record)
        self.assertIn('row.sync_error.as_deref(), Some("sync_conflict")', api)
        self.assertIn(
            '"mira_shared": row.mira_shared,\n'
            '                "pending_sync": row.pending_sync,\n'
            '                "sync_error": row.sync_error.clone(),',
            probe,
        )
        self.assertIn('pub sync_error: Option<String>', mirror_record)
        self.assertIn('final String? syncError;', bridge_record)
        self.assertIn('pub sync_error: Option<String>', uniffi_record)
        self.assertIn('var `syncError`: kotlin.String?', kotlin_record)
        self.assertIn('public var syncError: String?', swift_record)
        self.assertIn('class SyncStateLine', shared_line)
        self.assertIn("'sync_conflict' => conflictMessage", shared_line)
        self.assertIn('record-sync-state-${item.id}', days)
        self.assertIn('conflictMessage: WellnessRecord.syncConflict', days)
        self.assertIn('record-sync-state-${r.id}', screen)
        self.assertIn('conflictMessage: WellnessRecord.syncConflict', screen)
        self.assertIn('markRecordConflict', fake)
        self.assertIn('a conflicted record item says so in Your days without exposing the server code', app_test)
        self.assertIn('a conflicted record item says so in Your record in French', app_test)
        self.assertIn('record visibility conflict was not exposed exactly', harness)
        self.assertIn('visible record conflict state failed', harness)

    def test_wellness_guide_conflict_visibility_is_end_to_end(self):
        types = (ROOT / 'core' / 'dutiva-types' / 'src' / 'wellness.rs').read_text()
        guide = (ROOT / 'core' / 'dutiva-core' / 'src' / 'guide.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        bridge_mirror = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()
        screen = (ROOT / 'apps' / 'wellness' / 'lib' / 'guide_screen.dart').read_text()
        app_test = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        fake = (ROOT / 'apps' / 'wellness' / 'test' / 'fake_core.dart').read_text()
        catalogue = (ROOT / 'packages' / 'dutiva_l10n' / 'lib' / 'src' / 'wellness' / 'guide.dart').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        def rust_struct(source, name):
            start = source.index(f'pub struct {name}')
            return source[start:source.index('\n}\n', start)]

        types_guide = rust_struct(types, 'GuideLine')
        mirror_guide = rust_struct(bridge_mirror, '_GuideLine')
        uniffi_guide = rust_struct(uniffi, 'GuideLine')
        bridge_guide = bridge[bridge.index('class GuideLine'):bridge.index('class GuideVersion')]
        kotlin_guide = kotlin[kotlin.index('data class GuideLine'):]
        kotlin_guide = kotlin_guide[:kotlin_guide.index('public object FfiConverterTypeGuideLine')]
        swift_guide = swift[swift.index('public struct GuideLine'):]
        swift_guide = swift_guide[:swift_guide.index('public struct FfiConverterTypeGuideLine')]

        self.assertIn('pub sync_error: Option<String>', types_guide)
        self.assertIn('provider_include, error', guide)
        self.assertIn('sync_error: r.get(12)?', guide)
        self.assertIn(
            'assert_eq!(row.body, "Conflicting laptop guide edit");\n'
            '        assert!(row.pending_sync);\n'
            '        assert_eq!(row.sync_error.as_deref(), Some("sync_conflict"));',
            api,
        )
        self.assertIn(
            '"id": row.id.clone(),\n'
            '                "section": row.section.clone(),\n'
            '                "body": row.body.clone(),\n'
            '                "pending_sync": row.pending_sync,\n'
            '                "sync_error": row.sync_error.clone(),',
            probe,
        )
        self.assertIn('pub sync_error: Option<String>', mirror_guide)
        self.assertIn('final String? syncError;', bridge_guide)
        self.assertIn('pub sync_error: Option<String>', uniffi_guide)
        self.assertIn('var `syncError`: kotlin.String?', kotlin_guide)
        self.assertIn('public var syncError: String?', swift_guide)
        self.assertIn('guide-sync-state-${line.id}', screen)
        self.assertIn('conflictMessage: WellnessGuide.syncConflict', screen)
        self.assertIn('static const syncConflict', catalogue)
        self.assertIn('static const syncRefused', catalogue)
        self.assertIn('markGuideConflict', fake)
        self.assertIn('a conflicted guide line says so without exposing the server code', app_test)
        self.assertIn('a conflicted guide line says so in French', app_test)
        self.assertIn('guide visibility conflict was not exposed exactly', harness)
        self.assertIn('visible guide conflict state failed', harness)

    def test_journal_legacy_days_use_historical_iana_rules(self):
        member_zone = (ROOT / 'core' / 'dutiva-core' / 'src' / 'member_zone.rs').read_text()
        days = (ROOT / 'core' / 'dutiva-core' / 'src' / 'days.rs').read_text()
        journal = (ROOT / 'core' / 'dutiva-core' / 'src' / 'journal.rs').read_text()
        server_day = (ROOT / 'backends' / 'wellness' / 'supabase' / 'functions' / 'mira-chat' / 'day.ts').read_text()
        server_context = (ROOT / 'backends' / 'wellness' / 'supabase' / 'functions' / 'mira-chat' / 'context.ts').read_text()
        server_tests = (ROOT / 'backends' / 'wellness' / 'supabase' / 'functions' / 'mira-chat' / 'timezone_test.ts').read_text() + (ROOT / 'backends' / 'wellness' / 'supabase' / 'functions' / 'mira-chat' / 'context_test.ts').read_text()
        facade = (ROOT / 'core' / 'dutiva-core' / 'src' / 'wellness_facade.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        core_wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        backend_wiki = (ROOT / 'docs' / 'wiki' / 'Backend.md').read_text()

        self.assertIn('pub(crate) fn rfc3339_day_in_zone', member_zone)
        self.assertIn('to_zoned_datetime(zone.clone()).date().to_string()', member_zone)
        self.assertIn('let zone = crate::member_zone::system_zone();', days)
        self.assertIn('local_day(&created_at, offset_minutes, zone.as_ref())', days)
        self.assertIn('legacy_journal_days_follow_historical_iana_rules', days)
        self.assertIn('legacy_journal_days_follow_date_line_zones', days)
        self.assertIn('fn week_lines_in_zone', journal)
        self.assertIn('crate::member_zone::system_zone()', journal)
        self.assertIn('crate::member_zone::rfc3339_day_in_zone(&created_at, zone)', journal)
        self.assertIn('let scan_from = shift_day(from, -2)?;', journal)
        self.assertIn('OR (local_day IS NULL AND substr(created_at, 1, 10) BETWEEN ?3 AND ?4)', journal)
        self.assertIn('fn shift_day', journal)
        self.assertIn('legacy_journal_week_lines_follow_historical_iana_rules', journal)
        self.assertIn('captured_journal_days_stay_immutable_in_week_lines', journal)
        self.assertIn('function memberDayFormat', server_day)
        self.assertIn('const todayAtUtcMidnight = Date.parse(`${today}T00:00:00Z`)', server_day)
        self.assertIn('export function dayKeyAt', server_day)
        self.assertIn("new Intl.DateTimeFormat('en-CA', { timeZone: timeZone || 'America/Toronto' })", server_day)
        self.assertIn("dayKeyAt(String(e.created_at ?? ''), timeZone)", server_context)
        self.assertIn('dayKeyIn subtracts calendar days across daylight-saving transitions', server_tests)
        self.assertIn('dayKeyAt follows historical IANA rules for a stored instant', server_tests)
        self.assertIn('member context dates shared journal pages by their captured local day', server_tests)
        for surface in (facade, bridge, uniffi):
            self.assertIn('Legacy rows', surface)
            self.assertIn('IANA calendar', surface)
            self.assertIn('portable fallback', surface)
        self.assertIn('never a substitute for those rules', core_wiki)
        self.assertIn('two-day-widened UTC', core_wiki)
        self.assertNotIn('current-offset compatibility fallback', core_wiki)
        self.assertNotIn('UTC `created_at` compatibility date', core_wiki)
        self.assertIn('historical daylight-saving and date-line rules', backend_wiki)

    def test_wellness_record_conditional_writes_are_end_to_end(self):
        migration = (
            ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations'
            / '20261221010000_record_conditional_writes.sql'
        ).read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        core = (ROOT / 'core' / 'dutiva-core' / 'src' / 'record.rs').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0070_record_server_revisions.sql').read_text()

        self.assertIn('p_base_revision bigint', migration)
        self.assertIn('p_enforce_base boolean', migration)
        self.assertIn('upgraded retry', migration)
        self.assertIn('changing only the base remains `key_conflict`', migration)
        self.assertIn("'base_revision', p_base_revision", migration)
        self.assertIn('case when p_enforce_base then v_legacy_fingerprint end', migration)
        self.assertGreaterEqual(migration.count("raise exception 'sync_conflict'"), 4)
        self.assertIn('historic unconditional behavior', migration)
        self.assertIn('stale writes fail with sync_conflict', migration)
        self.assertIn('portal_health_items', migration)
        self.assertIn('ALTER TABLE record_items ADD COLUMN server_revision INTEGER;', schema)
        self.assertIn('0070_record_server_revisions.sql', store)
        self.assertIn('pub base_revision: Option<i64>', core)
        self.assertIn('pub sync_revision: i64', core)
        self.assertIn('server_revision = CASE', core)
        self.assertIn('server_revision = CASE WHEN ?4 IS NOT NULL THEN ?4 ELSE server_revision END', core)
        self.assertIn('server_revision = CASE WHEN revision > sent OR error IS NOT NULL THEN server_revision', core)
        self.assertIn('revision > sent OR error IS NOT NULL', core)
        self.assertIn('"p_base_revision": i.base_revision', supabase)
        self.assertIn('portal_health_items?select=id,kind,title', supabase)
        self.assertIn('created_at,sync_revision', supabase)
        self.assertIn('a_stale_record_delete_is_refused_without_overwriting_the_shared_row', api)
        self.assertIn('a_refused_record_share_remains_visibly_pending', api)
        self.assertIn('a_held_record_event_keeps_its_base_when_milestones_are_closed', api)
        self.assertIn('a_clean_legacy_record_row_reconciles_its_server_revision_on_pull', api)
        self.assertIn('conditional record create failed', harness)
        self.assertIn('stale record update was not refused', harness)
        self.assertIn('unknown-base record update was not refused', harness)
        self.assertIn('stale record delete was not refused', harness)
        self.assertIn('base-only altered record operation reuse was not refused', harness)
        self.assertIn('upgraded exact retry did not replay the legacy record create receipt', harness)
        self.assertIn('upgraded exact retry did not replay the legacy record update receipt', harness)
        self.assertIn('same-row stale record delete was not rejected as a conflict', harness)
        self.assertIn('wellness core same-row record conflict probe: ', harness)
        self.assertIn('wellness conditional record write/delete evidence: state=', harness)
        self.assertIn('"record-add" =>', probe)
        self.assertIn('"record-share" =>', probe)
        self.assertIn('"record-delete" =>', probe)

    def test_wellness_guide_conditional_writes_are_end_to_end(self):
        migration = (
            ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations'
            / '20261221020000_guide_conditional_writes.sql'
        ).read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        core = (ROOT / 'core' / 'dutiva-core' / 'src' / 'guide.rs').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0071_guide_server_revisions.sql').read_text()

        self.assertIn('portal_guide_line_write_impl', migration)
        self.assertIn('portal_guide_section_write_impl', migration)
        self.assertIn('p_base_revision bigint', migration)
        self.assertIn('p_enforce_base boolean', migration)
        self.assertIn('upgraded retry', migration)
        self.assertIn('changing only the base remains `key_conflict`', migration)
        self.assertGreaterEqual(migration.count("'base_revision', p_base_revision"), 2)
        self.assertGreaterEqual(migration.count('case when p_enforce_base then v_legacy_fingerprint end'), 2)
        self.assertGreaterEqual(migration.count('or row.sync_revision = p_base_revision'), 2)
        self.assertGreaterEqual(migration.count("raise exception 'sync_conflict'"), 6)
        self.assertIn('historic unconditional behavior', migration)
        self.assertIn('ALTER TABLE guide_lines ADD COLUMN server_revision INTEGER;', schema)
        self.assertIn('ALTER TABLE guide_sections ADD COLUMN server_revision INTEGER;', schema)
        self.assertIn('0071_guide_server_revisions.sql', store)
        self.assertGreaterEqual(core.count('pub base_revision: Option<i64>'), 2)
        self.assertGreaterEqual(core.count('pub sync_revision: i64'), 2)
        self.assertIn('server_revision = CASE WHEN ?4 IS NOT NULL THEN ?4 ELSE server_revision END', core)
        self.assertIn('revision > sent OR error IS NOT NULL,', core)
        self.assertIn('"p_base_revision": l.base_revision', supabase)
        self.assertIn('"p_base_revision": section.base_revision', supabase)
        self.assertIn('provider_include,sync_revision', supabase)
        self.assertIn('portal_guide_sections?select=section,mira_shared_at,sync_revision', supabase)
        self.assertIn('a_stale_guide_removal_is_refused_without_overwriting_the_edit', api)
        self.assertIn('a_refused_guide_edit_remains_visibly_pending', api)
        self.assertIn('a_stale_guide_section_share_is_refused_without_overwriting_the_unshare', api)
        self.assertIn('a_clean_legacy_guide_line_reconciles_its_server_revision_on_pull', api)
        self.assertIn('conditional guide line create failed', harness)
        self.assertIn('conditional guide same-base race did not admit exactly one write', harness)
        self.assertIn('conditional guide same-base race left invalid server state', harness)
        self.assertIn('stale guide line update was not refused', harness)
        self.assertIn('base-only altered guide operation reuse was not refused', harness)
        self.assertIn('upgraded exact retry did not replay the legacy guide create receipt', harness)
        self.assertIn('upgraded exact retry did not replay the legacy guide update receipt', harness)
        self.assertIn('unknown-base update of an existing guide line was not refused', harness)
        self.assertIn('stale guide section update was not refused', harness)
        self.assertIn('base-only altered guide section operation reuse was not refused', harness)
        self.assertIn('unknown-base update of an existing guide section was not refused', harness)
        self.assertIn('legacy guide last-writer-wins reproduction: ', harness)
        self.assertIn('same-row stale guide removal was not rejected as a conflict', harness)
        self.assertIn('same-row stale guide section share was not rejected as a conflict', harness)
        self.assertIn('wellness conditional guide write evidence: ', harness)
        self.assertIn('"guide-add" =>', probe)
        self.assertIn('"guide-edit" =>', probe)
        self.assertIn('"guide-remove" =>', probe)
        self.assertIn('"guide-share" =>', probe)
        self.assertIn('"guide-unshare" =>', probe)

    def test_wellness_habit_conditional_writes_are_end_to_end(self):
        migration = (
            ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations'
            / '20261221030000_habit_conditional_writes.sql'
        ).read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        core = (ROOT / 'core' / 'dutiva-core' / 'src' / 'habits.rs').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0072_habit_server_revisions.sql').read_text()

        self.assertIn('portal_habit_sync_write_impl', migration)
        self.assertGreaterEqual(migration.count('p_base_revision bigint'), 2)
        self.assertIn('p_enforce_base boolean', migration)
        self.assertIn('upgraded retry', migration)
        self.assertIn('changing only the base remains `key_conflict`', migration)
        self.assertIn("'base_revision', p_base_revision", migration)
        self.assertIn('case when p_enforce_base then v_legacy_fingerprint end', migration)
        self.assertIn('or public.portal_habits.sync_revision = p_base_revision', migration)
        self.assertGreaterEqual(migration.count("raise exception 'sync_conflict'"), 3)
        self.assertIn('historic unconditional behavior', migration)
        self.assertIn('ALTER TABLE habits ADD COLUMN server_revision INTEGER;', schema)
        self.assertIn('const SCHEMA_VERSION: usize = MIGRATIONS.len();', store)
        self.assertIn('0072_habit_server_revisions.sql', store)
        self.assertIn('pub base_revision: Option<i64>', core)
        self.assertIn('pub sync_revision: i64', core)
        self.assertIn('server_revision = CASE WHEN ?4 IS NOT NULL THEN ?4 ELSE server_revision END', core)
        self.assertIn('h.revision > h.sent OR h.error IS NOT NULL', core)
        self.assertIn('"p_base_revision": h.base_revision', supabase)
        self.assertIn('portal_habits?select=id,name,small_version,sort_order,created_at,archived_at,sync_revision', supabase)
        self.assertIn('a_stale_habit_removal_is_refused_without_overwriting_the_small_version', api)
        self.assertIn('a_refused_habit_edit_remains_visibly_pending', api)
        self.assertIn('a_clean_legacy_habit_reconciles_its_server_revision_on_pull', api)
        self.assertIn('conditional habit create failed', harness)
        self.assertIn('conditional habit same-base race did not admit exactly one write', harness)
        self.assertIn('conditional habit same-base race left invalid server state', harness)
        self.assertIn('stale habit update was not refused', harness)
        self.assertIn('base-only altered habit operation reuse was not refused', harness)
        self.assertIn('upgraded exact retry did not replay the legacy habit create receipt', harness)
        self.assertIn('upgraded exact retry did not replay the legacy habit update receipt', harness)
        self.assertIn('unknown-base update of an existing habit was not refused', harness)
        self.assertIn('legacy habit last-writer-wins reproduction: ', harness)
        self.assertIn('same-row stale habit removal was not rejected as a conflict', harness)
        self.assertIn('wellness conditional habit write evidence: ', harness)
        self.assertIn('"habit-add" =>', probe)
        self.assertIn('"habit-small" =>', probe)
        self.assertIn('"habit-remove" =>', probe)

    def test_wellness_habit_tick_conditional_writes_are_end_to_end(self):
        migration = (
            ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations'
            / '20261221040000_habit_tick_conditional_writes.sql'
        ).read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        core = (ROOT / 'core' / 'dutiva-core' / 'src' / 'habits.rs').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0073_habit_tick_server_revisions.sql').read_text()
        erasure = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'erasure_atomic.test.sql').read_text()

        self.assertIn('create table public.portal_habit_log_states', migration)
        self.assertIn('primary key (habit_id, day)', migration)
        self.assertIn('insert into public.portal_habit_log_states\n  (habit_id, user_id, day, present, updated_at, sync_revision)\nselect habit_id, user_id, day, true, updated_at, sync_revision\n  from public.portal_habit_logs;', migration)
        self.assertIn('create trigger portal_habit_log_state_trigger\nafter insert or delete on public.portal_habit_logs', migration)
        self.assertIn('create or replace function public.erase_member(uid uuid, p_operation_id uuid default null)', migration)
        self.assertEqual(migration.count("'portal_habit_log_states',"), 2)
        self.assertIn('delete from public.portal_habit_log_states where user_id = uid;', migration)
        self.assertIn('erase_member deletes habit-tick synchronization state', erasure)
        self.assertIn('habit-tick synchronization state exists before erasure', erasure)
        self.assertIn('portal_habit_tick_write_impl', migration)
        self.assertGreaterEqual(migration.count('p_base_revision bigint'), 2)
        self.assertIn('p_enforce_base boolean', migration)
        self.assertIn('upgraded retry', migration)
        self.assertIn('historic unconditional behavior', migration)
        self.assertIn("'base_revision', p_base_revision", migration)
        self.assertIn('case when p_enforce_base then v_legacy_fingerprint end', migration)
        self.assertIn('sync_revision = case when state.present is distinct from excluded.present', migration)
        self.assertIn('pg_advisory_xact_lock', migration)
        self.assertGreaterEqual(migration.count("raise exception 'sync_conflict'"), 2)
        self.assertIn('ALTER TABLE habit_logs ADD COLUMN server_revision INTEGER;', schema)
        self.assertIn('const SCHEMA_VERSION: usize = MIGRATIONS.len();', store)
        self.assertIn('0073_habit_tick_server_revisions.sql', store)
        self.assertGreaterEqual(core.count('pub base_revision: Option<i64>'), 2)
        self.assertGreaterEqual(core.count('pub sync_revision: i64'), 2)
        self.assertIn('pub present: bool,', core)
        self.assertIn('server_revision = CASE WHEN ?5 IS NOT NULL THEN ?5 ELSE server_revision END', core)
        self.assertIn('AND (l.revision > l.sent OR l.error IS NOT NULL)', core)
        self.assertIn('"p_base_revision": tick.base_revision', supabase)
        self.assertIn('portal_habits?select=id,name,small_version,sort_order,created_at,archived_at,sync_revision&id=eq.{}', supabase)
        self.assertIn('portal_habit_log_states?select=habit_id,day,present,sync_revision', supabase)
        self.assertIn('a_stale_tick_retick_is_refused_without_overwriting_the_untick', api)
        self.assertIn('clean_legacy_tick_states_reconcile_their_server_revisions_on_pull', api)
        self.assertIn('conditional habit tick create failed', harness)
        self.assertIn('conditional habit-tick same-base race did not admit exactly one write', harness)
        self.assertIn('stale habit untick was not refused', harness)
        self.assertIn('base-only altered habit-tick operation reuse was not refused', harness)
        self.assertIn('upgraded exact retry did not replay the legacy habit-tick receipt', harness)
        self.assertIn('unknown-base update of an existing habit-tick state was not refused', harness)
        self.assertIn('never-present habit untick did not retain absent authority', harness)
        self.assertIn('direct legacy habit tick insert did not maintain state', harness)
        self.assertIn('legacy habit-tick last-writer-wins reproduction: ', harness)
        self.assertIn('same-row stale retick was not rejected as a conflict', harness)
        self.assertIn('wellness conditional habit-tick write evidence: ', harness)
        self.assertIn('"tick-tick" => true,', probe)
        self.assertIn('"tick-untick" => false,', probe)
        self.assertIn('"tick-state"', probe)

    def test_wellness_checkin_conditional_writes_are_end_to_end(self):
        migration = (
            ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations'
            / '20261221050000_checkin_conditional_writes.sql'
        ).read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        core = (ROOT / 'core' / 'dutiva-core' / 'src' / 'checkin.rs').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0074_checkin_server_revisions.sql').read_text()
        erasure = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'erasure_atomic.test.sql').read_text()
        remote_impls = {
            name: (ROOT / 'core' / 'dutiva-core' / 'src' / name).read_text()
            for name in (
                'offline.rs', 'careers.rs', 'hr_work.rs', 'ops.rs', 'press.rs',
                'sentinel_tests.rs', 'trades.rs', 'shelf.rs'
            )
        }

        self.assertIn('create table public.portal_checkin_sync_states', migration)
        self.assertIn('content_revision bigint', migration)
        self.assertIn('mode_revision bigint', migration)
        self.assertIn('portal_checkin_sync_write_impl', migration)
        self.assertIn('create or replace function public.portal_checkin_content_state_write', migration)
        self.assertIn('create or replace function public.portal_checkin_mode_state_write', migration)
        self.assertIn('portal_checkin_mode_write_impl', migration)
        self.assertGreaterEqual(migration.count('p_base_revision bigint'), 2)
        self.assertIn('p_enforce_base boolean', migration)
        self.assertIn('upgraded retry', migration)
        self.assertIn('historic unconditional behavior', migration)
        self.assertGreaterEqual(migration.count("'base_revision', p_base_revision"), 2)
        self.assertGreaterEqual(migration.count('case when p_enforce_base then v_legacy_fingerprint end'), 2)
        self.assertIn("current_setting('portal.skip_checkin_state_trigger', true)", migration)
        self.assertIn('pg_advisory_xact_lock', migration)
        self.assertGreaterEqual(migration.count("raise exception 'sync_conflict'"), 4)
        self.assertIn('create or replace function public.erase_member(uid uuid, p_operation_id uuid default null)', migration)
        self.assertEqual(migration.count("'portal_checkin_sync_states',"), 2)
        self.assertEqual(migration.count("'portal_habit_log_states',"), 2)
        self.assertIn('delete from public.portal_checkin_sync_states where user_id = uid;', migration)
        self.assertIn('delete from public.portal_habit_log_states where user_id = uid;', migration)
        self.assertIn('erase_member deletes check-in synchronization state', erasure)
        self.assertIn('check-in synchronization state exists before erasure', erasure)
        self.assertIn('CREATE TABLE checkin_sync_states', schema)
        self.assertIn('ALTER TABLE checkins ADD COLUMN mode_error TEXT;', schema)
        self.assertIn('const SCHEMA_VERSION: usize = MIGRATIONS.len();', store)
        self.assertIn('0074_checkin_server_revisions.sql', store)
        for name, text in remote_impls.items():
            self.assertIn(
                'fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64>',
                text,
                name,
            )
            self.assertIn('Vec<crate::checkin::ServerCheckinState>', text, name)
            self.assertNotIn(
                'fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<()>',
                text,
                name,
            )
        self.assertIn('pub base_revision: Option<i64>', core)
        self.assertIn('pub struct ServerCheckinState', core)
        self.assertEqual(core.count('mode_error IS NOT NULL'), 3)
        self.assertIn('checkin_sync_states', core)
        self.assertIn('INSERT INTO checkin_sync_states (day, server_revision)', core)
        self.assertIn('INSERT INTO checkin_sync_states (day, mode_server_revision)', core)
        self.assertIn('"p_base_revision": checkin.base_revision', supabase)
        self.assertIn('"p_base_revision": base_revision', supabase)
        self.assertIn('portal_checkin_sync_states?select=day,content_revision,mode_revision', supabase)
        self.assertIn('a_stale_checkin_content_edit_is_refused_without_overwriting_the_server', api)
        self.assertIn('a_stale_day_mode_edit_is_refused_without_false_success', api)
        self.assertIn('independent_checkin_content_and_day_mode_writes_do_not_conflict', api)
        self.assertIn('legacy check-in last-writer-wins reproduction: ', harness)
        self.assertIn('conditional check-in content create failed', harness)
        self.assertIn('correct-base check-in update after an independent mode write failed', harness)
        self.assertIn('stale check-in content write was not refused', harness)
        self.assertIn('base-only altered check-in operation reuse was not refused', harness)
        self.assertIn('unknown-base reset after a mode-only clear was not refused', harness)
        self.assertIn('cleared mode-only absent authority was not retained', harness)
        self.assertIn('upgraded exact retry did not replay the legacy check-in receipt', harness)
        self.assertIn('upgraded exact retry did not replay the legacy day-mode receipt', harness)
        self.assertIn('direct legacy check-in insert did not maintain content state', harness)
        self.assertIn('real-core independent check-in content/mode writes conflicted or diverged', harness)
        self.assertIn('same-row stale check-in edit was not rejected as a conflict', harness)
        self.assertIn('same-row stale day-mode edit was not rejected as a conflict', harness)
        self.assertIn('wellness conditional check-in write evidence: ', harness)
        self.assertIn('"checkin-add" =>', probe)
        self.assertIn('"checkin-edit" =>', probe)
        self.assertIn('"mode-set" =>', probe)
        self.assertIn('"mode-clear" =>', probe)

    def test_wellness_journey_conditional_writes_are_end_to_end(self):
        migration = (
            ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations'
            / '20261221060000_journey_conditional_writes.sql'
        ).read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        account = (ROOT / 'core' / 'dutiva-core' / 'src' / 'account.rs').read_text()
        store = (ROOT / 'core' / 'dutiva-core' / 'src' / 'store.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        schema = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0075_journey_server_revisions.sql').read_text()
        erasure = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'erasure_atomic.test.sql').read_text()

        self.assertIn('create table public.portal_journey_privacy_states', migration)
        self.assertIn('create or replace function public.portal_journey_privacy_state_write', migration)
        self.assertIn('portal_journey_privacy_write_impl', migration)
        self.assertIn('p_base_revision bigint', migration)
        self.assertIn('p_enforce_base boolean', migration)
        self.assertIn('upgraded retry', migration)
        self.assertIn('historic unconditional behavior', migration)
        self.assertIn("'base_revision', p_base_revision", migration)
        self.assertIn('case when p_enforce_base then v_legacy_fingerprint end', migration)
        self.assertIn("current_setting('portal.skip_journey_state_trigger', true)", migration)
        self.assertIn('pg_advisory_xact_lock', migration)
        self.assertEqual(migration.count("raise exception 'sync_conflict'"), 2)
        self.assertIn('create or replace function public.erase_member(uid uuid, p_operation_id uuid default null)', migration)
        self.assertEqual(migration.count("'portal_journey_privacy_states',"), 2)
        self.assertEqual(migration.count("'portal_checkin_sync_states',"), 2)
        self.assertEqual(migration.count("'portal_habit_log_states',"), 2)
        self.assertIn('delete from public.portal_journey_privacy_states where user_id = uid;', migration)
        self.assertIn('erase_member deletes journey synchronization state', erasure)
        self.assertIn('journey synchronization state exists before erasure', erasure)
        self.assertIn('journey_mood_chart = p_allowed', migration)
        self.assertIn('journey_milestones = p_allowed', migration)
        self.assertIn('journey_journal = p_allowed', migration)
        self.assertIn('journey_patterns = p_allowed', migration)
        self.assertIn('ALTER TABLE journey_privacy ADD COLUMN server_revision INTEGER;', schema)
        self.assertIn('ALTER TABLE journey_privacy ADD COLUMN error TEXT;', schema)
        self.assertIn('const SCHEMA_VERSION: usize = MIGRATIONS.len();', store)
        self.assertIn('0075_journey_server_revisions.sql', store)
        self.assertIn('pub base_revision: Option<i64>', account)
        self.assertIn('journey_part_result', account)
        self.assertIn('journey_part_applied', account)
        self.assertIn('server_revision = max(coalesce(server_revision, 0), ?2)', account)
        self.assertIn('Err(CoreError::Rejected(code)) => self.db().journey_part_result', account)
        self.assertEqual(supabase.count('"p_base_revision": base_revision'), 2)
        self.assertIn('portal_journey_privacy_states?select=part,sync_revision', supabase)
        self.assertIn('a_stale_journey_switch_is_refused_and_another_part_still_syncs', api)
        self.assertIn('a_lost_journey_consent_response_does_not_reverse_a_later_choice', api)
        self.assertIn('legacy journey last-writer-wins reproduction: ', harness)
        self.assertIn('conditional journey close failed', harness)
        self.assertIn('base-only altered journey operation reuse was not refused', harness)
        self.assertIn('stale journey consent write was not refused', harness)
        self.assertIn('unknown-base update of existing journey consent was not refused', harness)
        self.assertIn('upgraded exact retry did not replay the legacy journey receipt', harness)
        self.assertIn('direct legacy journey update did not maintain consent state', harness)
        self.assertIn('same-row stale journey consent edit was not rejected as a conflict', harness)
        self.assertIn('wellness conditional journey write evidence: ', harness)
        self.assertIn('"journey-set" =>', probe)
        self.assertIn('"journey-sync-set" =>', probe)
        self.assertIn('"journey": {', probe)

    def test_wellness_legacy_cutover_controls_are_measured_and_dormant(self):
        controls = (
            ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations'
            / '20261221070000_legacy_cutover_controls.sql'
        ).read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        self.assertIn('Earlier conditional-write migrations are already pushed and remain unchanged', controls)
        self.assertIn('add column if not exists admission_contract text', controls)
        self.assertIn("admission_contract in ('legacy', 'conditional')", controls)
        self.assertIn('null for receipts written before contract measurement existed', controls)
        self.assertIn('create table if not exists public.portal_member_sync_direct_write_counts', controls)
        self.assertIn("write_kind text not null check (write_kind in ('insert', 'update', 'delete'))", controls)
        self.assertIn('Server-only aggregate measurement of admitted legacy direct member-row writes', controls)
        self.assertIn('create or replace function public.portal_member_sync_measure_direct_write', controls)
        self.assertIn('direct_write_measurement_forbidden', controls)
        self.assertIn("values ('member_sync_legacy_writes_allowed', 'true'::jsonb)", controls)
        self.assertIn('on conflict (key) do nothing', controls)
        self.assertIn('public.portal_member_sync_legacy_writes_allowed()', controls)
        self.assertIn('return false;', controls)
        self.assertIn('portal_member_sync_legacy_writes_allowed', controls)
        self.assertIn('portal.member_row_rpc_admission', controls)
        self.assertIn("set_config('portal.member_row_rpc_admission', 'on', true)", controls)
        self.assertIn('create or replace function public.portal_member_sync_begin_admission', controls)
        self.assertIn('create or replace function public.portal_member_sync_finish_admission', controls)
        self.assertIn('sync_admission_measurement_failed', controls)
        self.assertEqual(controls.count('v_preexisting := public.portal_member_sync_begin_admission'), 18)
        self.assertEqual(controls.count("'legacy', v_preexisting"), 9)
        self.assertEqual(controls.count("'conditional', v_preexisting"), 9)
        self.assertEqual(controls.count("set_config('portal.member_row_direct_measurement', 'on', true)"), 5)
        self.assertEqual(controls.count('portal_member_sync_measure_direct_write(TG_TABLE_NAME, lower(TG_OP))'), 5)
        self.assertIn('create or replace function public.portal_member_row_sync_stamp', controls)
        self.assertIn('create or replace function public.portal_member_row_order_stamp', controls)
        self.assertIn('create or replace function public.portal_members_journey_order_stamp', controls)
        self.assertIn('create or replace function public.portal_member_row_mark_deleted', controls)
        self.assertIn('create trigger portal_habit_logs_cutover_delete_gate', controls)
        self.assertIn('Exact receipts remain stronger', controls)
        for name in (
            'portal_journal_sync_write',
            'portal_record_sync_write',
            'portal_guide_line_write',
            'portal_guide_section_write',
            'portal_habit_sync_write',
            'portal_habit_tick_write',
            'portal_checkin_sync_write',
            'portal_checkin_mode_write',
            'portal_journey_privacy_write',
        ):
            self.assertIn(f'create or replace function public.{name}', controls)
        self.assertEqual(controls.count("raise exception 'sync_upgrade_required'"), 6)

        self.assertIn('cutover legacy receipt fixture failed', harness)
        self.assertIn('first-use legacy RPC write was not refused by the cutover control', harness)
        self.assertIn('cutover control did not preserve exact legacy receipt reconciliation', harness)
        self.assertIn('conditional write did not remain admitted while the cutover control was enabled', harness)
        self.assertIn('direct member-row write was not refused by the cutover control', harness)
        self.assertIn('legacy/conditional admission-contract measurement failed', harness)
        self.assertIn('legacy direct member-row writes were not measured before cutover enforcement', harness)
        self.assertIn('blocked or RPC member-row writes were miscounted as direct legacy writes', harness)
        self.assertIn('wellness legacy cutover control evidence: ', harness)

    def test_docker_postgres_readiness_requires_durable_sql(self):
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        helper = (ROOT / 'tool' / 'wait_postgres.sh').read_text()
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        for harness in (
            ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'row_sync_postgrest.py',
            ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'internal_tier_postgrest.py',
            ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'realized_export_postgrest_auth.py',
            ROOT / 'apps' / 'invest' / 'test' / 'browser_signed_export.py',
            ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py',
            ROOT / 'backends' / 'sentinel' / 'supabase' / 'tests' / 'sentinel_live_postgrest.py',
            ROOT / 'backends' / 'library' / 'supabase' / 'tests' / 'library_live_postgrest.py',
            ROOT / 'tool' / 'backend_hr_advisor_live_test.py',
        ):
            text = harness.read_text()
            root_name = 'REPO' if harness.name == 'browser_signed_export.py' else 'ROOT'
            self.assertIn(f'str({root_name} / "tool" / "wait_postgres.sh")', text, harness)
            self.assertIn('env["PGPASSWORD"]', text, harness)
            self.assertIn('"127.0.0.1",\n                str(pg_port),', text, harness)
            self.assertNotIn('pg_isready', text, harness)
            self.assertNotIn('first_success = None', text, harness)
        self.assertIn('first_success=0', helper)
        self.assertIn('date +%s%N', helper)
        self.assertIn('now - first_success >= 2000000000', helper)
        self.assertIn('pg_isready -h "$host" -p "$port" -U "$user"', helper)
        self.assertIn("psql -X -h \"$host\" -p \"$port\" -U \"$user\" -d \"$database\" -Atc 'select 1'", helper)
        self.assertIn('PGPASSWORD=test bash tool/wait_postgres.sh 127.0.0.1 "$pg_port" postgres postgres', backend)
        self.assertIn('  - bash tool/wait_postgres.sh postgres 5432 postgres postgres\n', ci)
        self.assertIn('  - PGPASSWORD=postgres bash tool/wait_postgres.sh postgres 5432 postgres postgres\n', ci)
        self.assertNotIn('pg_isready -h postgres -p 5432', ci)

    def test_invest_signed_browser_export_uses_the_integration_entrypoint(self):
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        script = (ROOT / 'tool' / 'invest_browser_signed_export_matrix.sh').read_text()
        harness = (ROOT / 'apps' / 'invest' / 'test' / 'browser_signed_export.py').read_text()
        self.assertIn('invest-browser-export)', backend)
        self.assertIn('bash tool/invest_browser_signed_export_matrix.sh', backend)
        self.assertIn('bash tool/build_web_core.sh invest', script)
        self.assertIn('flutter build web --release --wasm --no-web-resources-cdn', script)
        self.assertIn('--dart-define=SUPABASE_URL="http://127.0.0.1:${port}"', script)
        self.assertIn('python3 apps/invest/test/browser_signed_export.py', script)
        self.assertIn('BROWSERS = ("chromium", "firefox", "webkit")', harness)
        self.assertIn('("Pacific/Kiritimati", True)', harness)
        self.assertIn('("Pacific/Pago_Pago", False)', harness)
        self.assertIn('/rest/v1/rpc/invest_realized_fills_export', harness)
        self.assertIn('does not carry the fixture port compiled into this harness', harness)

    def test_native_device_vault_recovery_is_wired_in_every_product(self):
        root_pubspec = (ROOT / 'pubspec.yaml').read_text()
        self.assertIn('  - packages/dutiva_vault\n', root_pubspec)
        vault_io = (ROOT / 'packages' / 'dutiva_vault' / 'lib' / 'src' / 'device_vault_io.dart').read_text()
        self.assertIn('createOwnerOnlyDirectoryExclusive(targetDir)', vault_io)
        self.assertIn("'$path-wal', '$path-shm', '$path-journal'", vault_io)
        self.assertIn('.rename(', vault_io)
        self.assertNotIn('.delete(', vault_io)
        scope = without_comment_lines((ROOT / 'packages' / 'dutiva_vault' / 'lib' / 'src' / 'device_vault_scope.dart').read_text())
        reset = scope[scope.index('Future<void> _reset() async {'):]
        self.assertLess(reset.index('await widget.quarantine();'), reset.index('_boot = widget.boot();'))
        frame = (ROOT / 'packages' / 'dutiva_l10n' / 'lib' / 'src' / 'frame.dart').read_text()
        for symbol in (
            'deviceCopyNotOpened',
            'startFreshDevice',
            'startFreshDeviceBody',
            'startFreshDeviceFailed',
        ):
            self.assertIn(symbol, frame)

        simple = {
            'careers': 'careers.db',
            'hr': 'hr.db',
            'press': 'press.db',
            'ops': 'ops.db',
            'sentinel': 'sentinel.db',
        }
        for app, db in simple.items():
            pubspec = (ROOT / 'apps' / app / 'pubspec.yaml').read_text()
            main = (ROOT / 'apps' / app / 'lib' / 'main.dart').read_text()
            app_dart = (ROOT / 'apps' / app / 'lib' / 'app.dart').read_text()
            test = (ROOT / 'apps' / app / 'test' / 'app_test.dart').read_text()
            self.assertIn('dutiva_vault:', pubspec)
            self.assertIn('DeviceVaultRecoveryScope<Workspace>', main)
            self.assertIn(f"deviceVaultPath('{db}')", main)
            self.assertIn('resetDeviceCopy: kIsWeb ? null : resetDeviceCopy', main)
            self.assertIn(
                'Failure(kind: FailureKind.storeLocked) when widget.resetDeviceCopy != null',
                app_dart,
            )
            self.assertIn('DeviceVaultRecoveryButton(reset: widget.resetDeviceCopy!)', app_dart)
            self.assertIn('an unreadable device copy offers a confirmed fresh start', test)
            self.assertIn('an unreadable device copy offers a fresh start in French', test)

        for app in ('library', 'wellness', 'invest'):
            pubspec = (ROOT / 'apps' / app / 'pubspec.yaml').read_text()
            main = (ROOT / 'apps' / app / 'lib' / 'main.dart').read_text()
            test = (ROOT / 'apps' / app / 'test' / 'app_test.dart').read_text()
            self.assertIn('dutiva_vault:', pubspec)
            self.assertIn('quarantineNativeVault(', main)
            self.assertIn('an unreadable device copy offers a confirmed fresh start', test)
            self.assertIn('an unreadable device copy offers a fresh start in French', test)

        library_app = (ROOT / 'apps' / 'library' / 'lib' / 'app.dart').read_text()
        self.assertIn(
            'when widget.quarantineDeviceCopy != null && widget.reboot != null',
            library_app,
        )
        self.assertIn('DeviceVaultRecoveryButton(reset: _resetDeviceCopy)', library_app)
        self.assertIn('_bootFuture.value = reboot();', library_app)
        wellness_main = without_comment_lines((ROOT / 'apps' / 'wellness' / 'lib' / 'main.dart').read_text())
        self.assertIn('AppRestart.maybeOf(context)?.call();', wellness_main)
        self.assertIn('vaultFileName(server.own)', wellness_main)
        invest_main = (ROOT / 'apps' / 'invest' / 'lib' / 'main.dart').read_text()
        self.assertIn('DeviceVaultRecoveryScope<Book>', invest_main)
        self.assertIn('resetNativeDeviceCopy: kIsWeb ? null : resetNativeDeviceCopy', invest_main)

    def test_native_key_store_failures_fail_closed_without_vault_erasure(self):
        vault_pubspec = (ROOT / 'packages' / 'dutiva_vault' / 'pubspec.yaml').read_text()
        self.assertIn('  dbus: ^0.8.1\n', vault_pubspec)
        self.assertIn('  flutter_secure_storage: ^11.2.0\n', vault_pubspec)
        vault_export = (ROOT / 'packages' / 'dutiva_vault' / 'lib' / 'dutiva_vault.dart').read_text()
        self.assertIn(
            "export 'src/native_key_stub.dart' if (dart.library.io) 'src/native_key_io.dart';",
            vault_export,
        )
        common = (ROOT / 'packages' / 'dutiva_vault' / 'lib' / 'src' / 'native_key_common.dart').read_text()
        io = (ROOT / 'packages' / 'dutiva_vault' / 'lib' / 'src' / 'native_key_io.dart').read_text()
        self.assertIn('class NativeKeyStoreFailure implements Exception', common)
        self.assertIn("'malformed_key'", common)
        self.assertIn("nameHasOwner('org.freedesktop.secrets')", io)
        self.assertIn("'secret_service_unavailable'", io)
        self.assertIn('if (existing != null) return existing;', io)
        self.assertLess(io.index('if (existing != null) return existing;'), io.index('await writeNativeVaultKey('))
        vault_test = (ROOT / 'packages' / 'dutiva_vault' / 'test' / 'native_key_test.dart').read_text()
        self.assertIn('malformed vault key material is never overwritten', vault_test)
        self.assertIn('an unavailable Linux secret service fails before the platform plugin', vault_test)

        notice = (ROOT / 'packages' / 'dutiva_notice' / 'lib' / 'background.dart').read_text()
        notice_pubspec = (ROOT / 'packages' / 'dutiva_notice' / 'pubspec.yaml').read_text()
        self.assertIn('readNativeVaultKey(keyName: name)', notice)
        self.assertIn('  dutiva_vault:\n', notice_pubspec)
        self.assertNotIn('flutter_secure_storage:', notice_pubspec)

        frame = (ROOT / 'packages' / 'dutiva_l10n' / 'lib' / 'src' / 'frame.dart').read_text()
        self.assertIn('keyStoreNotUsed', frame)
        self.assertIn('starting fresh cannot repair the key store', frame)
        self.assertIn('repartir à neuf ne répare pas le trousseau', frame)

        for app in ('careers', 'hr', 'press', 'ops', 'sentinel', 'invest', 'wellness'):
            pubspec = (ROOT / 'apps' / app / 'pubspec.yaml').read_text()
            main = (ROOT / 'apps' / app / 'lib' / 'main.dart').read_text()
            test = (ROOT / 'apps' / app / 'test' / 'app_test.dart').read_text()
            self.assertIn('nativeVaultKey(keyName: _keyName)', main)
            self.assertNotIn('FlutterSecureStorage', main)
            self.assertNotIn('flutter_secure_storage:', pubspec)
            self.assertIn('a key-store failure never offers a fresh start', test)
            error_surface = main if app in {'invest', 'wellness'} else (ROOT / 'apps' / app / 'lib' / 'app.dart').read_text()
            self.assertIn('NativeKeyStoreFailure()', error_surface)
            self.assertIn('FrameText.keyStoreNotUsed', error_surface)

        library_main = (ROOT / 'apps' / 'library' / 'lib' / 'main.dart').read_text()
        library_app = (ROOT / 'apps' / 'library' / 'lib' / 'app.dart').read_text()
        library_test = (ROOT / 'apps' / 'library' / 'test' / 'app_test.dart').read_text()
        library_keys = (ROOT / 'apps' / 'library' / 'lib' / 'device_keys.dart').read_text()
        library_keys_test = (ROOT / 'apps' / 'library' / 'test' / 'device_keys_test.dart').read_text()
        library_background = (ROOT / 'apps' / 'library' / 'lib' / 'background_look.dart').read_text()
        self.assertIn('nativeVaultKey(keyName: libraryItemsKeyName)', library_main)
        self.assertIn('writeNativeVaultKey(keyName: name, key: bytes)', library_main)
        self.assertIn('legacyLibraryStoreKey()', library_main)
        self.assertIn('readNativeVaultKey(', library_keys)
        self.assertIn("failure.code != 'malformed_key'", library_keys)
        self.assertIn('legacyLibraryStoreKey()', library_background)
        self.assertIn('storedKey(libraryItemsKeyName)', library_background)
        self.assertNotIn("storedKey('dutiva.library.db_key.v1')", library_background)
        self.assertIn('a genuine key-store failure still fails closed', library_keys_test)
        self.assertNotIn('FlutterSecureStorage', library_main)
        self.assertNotIn('flutter_secure_storage:', (ROOT / 'apps' / 'library' / 'pubspec.yaml').read_text())
        self.assertIn('NativeKeyStoreFailure()', library_app)
        self.assertIn('FrameText.keyStoreNotUsed', library_app)
        self.assertIn('a key-store failure never offers a fresh start', library_test)

        harness = (ROOT / 'tool' / 'linux_native_runtime.py').read_text()
        for needle in (
            'run_missing_service_check',
            'run_malformed_key_check',
            'secret_service',
            'malformed_preserved',
            'offered destructive vault recovery for malformed key material',
            'rewrote malformed vault-key material instead of failing closed',
            'os.killpg(process.pid, signal.SIGTERM)',
            'path.exists() and path.stat().st_size > 0',
            'Secret.SchemaFlags.DONT_MATCH_NAME',
            'if shutil.which("xdotool") is None:',
        ):
            self.assertIn(needle, harness)

    def test_invest_split_execution_uses_atomic_fixed_precision_database_rpc(self):
        handler = (ROOT / 'backends/invest/supabase/functions/invest-bot/handler.ts').read_text()
        migration = (ROOT / 'backends/invest/supabase/migrations/0073_split_position_bounds.sql').read_text()
        rls = (ROOT / 'backends/invest/supabase/tests/rls_enumeration.sql').read_text()
        runner = (ROOT / 'backends/invest/scripts/test-rls.mjs').read_text()
        backend = (ROOT / 'tool/backend_checks_local.sh').read_text()
        postgrest = (ROOT / 'backends/invest/supabase/tests/split_postgrest.py').read_text()

        split_case = handler[handler.index('case "record-split"'):handler.index('case "accept-suggestion"')]
        self.assertIn('if (ratioText === null) return json({ error: "invalid_ratio" }, 400);', split_case)
        self.assertIn('sb.rpc("invest_apply_split", {', split_case)
        self.assertNotIn('.from("invest_positions")', split_case)
        self.assertNotIn('applySplit(', split_case)

        self.assertIn('create or replace function public.invest_apply_split(', migration)
        self.assertIn('div(2 * v_quantity_scaled * v_ratio_scaled + v_scale, 2 * v_scale)', migration)
        self.assertIn('div(2 * v_cost_scaled * v_scale + v_ratio_scaled, 2 * v_ratio_scaled)', migration)
        self.assertIn('add constraint invest_positions_quantity_fixed_bounds', migration)
        self.assertIn('add constraint invest_positions_avg_cost_fixed_bounds', migration)
        self.assertIn('grant execute on function public.invest_apply_split(uuid, uuid, text, text, numeric, uuid)', migration)

        self.assertIn("'TINYHALF.TO'", rls)
        self.assertIn('split retry leaves quantity unchanged', rls)
        self.assertIn('member cannot call the atomic split RPC', rls)
        self.assertIn('split concurrent exact retry was not one write plus one receipt', runner)
        self.assertIn('split_retry_race_setup.sql', runner)
        self.assertIn('clean python3 backends/invest/supabase/tests/split_postgrest.py', backend)
        self.assertIn('authenticated refusal', postgrest)
        self.assertIn('service exact arithmetic/replay', postgrest)

    def test_habit_conflict_resolution_copies_and_targeted_reads_are_wired(self):
        migration = (ROOT / 'core' / 'dutiva-core' / 'src' / 'migrations' / '0081_habit_conflict_copies.sql').read_text()
        habits = (ROOT / 'core' / 'dutiva-core' / 'src' / 'habits.rs').read_text()
        remote = (ROOT / 'core' / 'dutiva-core' / 'src' / 'remote.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        tests = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        bridge = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()

        for needle in (
            'ALTER TABLE habits ADD COLUMN habit_copy_read',
            'ALTER TABLE habits ADD COLUMN habit_copy_revision',
            'ALTER TABLE habit_logs ADD COLUMN tick_copy_read',
            'ALTER TABLE habit_logs ADD COLUMN tick_copy_present',
            'ALTER TABLE habit_logs ADD COLUMN tick_copy_revision',
        ):
            self.assertIn(needle, migration)
        for needle in (
            'fn write_habit_copies',
            'fn write_tick_copies',
            'pub(crate) fn habit_use_server_row',
            'pub(crate) fn habit_keep_local_row',
            'pub(crate) fn habit_tick_use_server',
            'pub(crate) fn habit_tick_keep_local',
            'fn conflicted_habit_ids',
            'fn conflicted_tick_keys',
            'if copy_archived.is_some() && archived.is_none()',
        ):
            self.assertIn(needle, habits)
        self.assertIn('conflicted_habits: &[String]', remote)
        self.assertIn('conflicted_ticks: &[(String, String)]', remote)
        self.assertIn('portal_habits?select=id,name,small_version,sort_order,created_at,archived_at,sync_revision&id=eq.{}', supabase)
        self.assertIn('portal_habit_log_states?select=habit_id,day,present,sync_revision', supabase)
        self.assertIn('habit_id=eq.{}&day=eq.{}', supabase)
        for needle in (
            'habit-use-server',
            'habit-keep-local',
            'habit-tick-use-server',
            'habit-tick-keep-local',
        ):
            self.assertIn(needle, probe)
            self.assertIn(needle, harness)
        for needle in (
            'pub fn habit_use_server_row(&self, id: String)',
            'pub fn habit_keep_local_row(&self, id: String)',
            'pub fn habit_tick_use_server(&self, id: String, day: String)',
            'pub fn habit_tick_keep_local(&self, id: String, day: String)',
        ):
            self.assertIn(needle, bridge)
        for needle in (
            'habit_use_server_row(&self, id: String)',
            'habit_keep_local_row(&self, id: String)',
            'habit_tick_use_server(&self, id: String, day: String)',
            'habit_tick_keep_local(&self, id: String, day: String)',
        ):
            self.assertIn(needle, uniffi)
        for needle in (
            'habit_resolution_accepts_server_or_rebases_a_local_edit',
            'habit_resolution_restores_or_rebases_a_conflicted_removal',
            'habit_resolution_reads_a_conflicted_row_missing_from_the_ordinary_collection',
            'habit_keep_local_cannot_reopen_a_server_archived_habit',
            'habit_keep_local_fails_closed_when_no_exact_server_base_was_read',
            'habit_tick_resolution_accepts_server_or_rebases_a_local_answer',
            'habit_tick_resolution_reads_a_conflict_outside_the_recent_window',
        ):
            self.assertIn(needle, tests)
        self.assertIn('targeted_read_outside_window', harness)
        self.assertIn('ordinary_first_page_omitted', harness)
        self.assertIn('PGRST_DB_MAX_ROWS=1000', harness)
        self.assertIn('use_server_new_operations', harness)
        self.assertIn('keep_local_new_operations', harness)

    def test_wellness_member_collections_page_completely_before_cache_replacement(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()

        for needle in (
            'fn get_uuid_pages',
            'fn get_habit_tick_pages',
            'if page.is_empty()',
            'bad_pagination',
            '&order=id.asc',
            '&order=habit_id.asc,day.asc',
            'habit_id.gt.',
            'habit_id.eq.',
            'day.gt.',
        ):
            self.assertIn(needle, supabase)
        for needle in (
            'a_uuid_member_collection_keyset_reads_until_an_empty_page',
            'a_uuid_member_collection_fails_closed_on_a_duplicate_page_row',
            'habit_tick_keyset_pages_advance_the_composite_key',
        ):
            self.assertIn(needle, supabase)
        for needle in (
            'portal_journal_entries?select=id,body,shared_with_mira_at,created_at',
            'portal_health_items?select=id,kind,title,detail,occurred_on,mira_shared',
            'portal_guide_lines?select=id,section,kind,body,mode,sort_order,source',
            'portal_habits?select=id,name,small_version,sort_order,created_at,archived_at,sync_revision',
            'portal_habit_log_states?select=habit_id,day,present,sync_revision',
        ):
            self.assertIn(needle, supabase)
        for needle in (
            'wellness core collection-pagination probe',
            'ordinary_first_page_rows',
            'page_filler_uuid',
            'paged_journal_count != 1000',
            'paged_record_count != 1000',
            'paged_guide_count != 1000',
            'paged_habit_count != 1000',
            'paged_tick_count != 1000',
            'ffffffff-ffff-ffff-ffff-ffffffffff01',
            'PGRST_DB_MAX_ROWS=1000',
        ):
            self.assertIn(needle, harness)

    def test_wellness_one_active_path_is_server_enforced(self):
        migration = (ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations' / '20261223010000_one_active_path_per_member.sql').read_text()
        sql_test = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'active_path_server.test.sql').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        self.assertIn('create unique index if not exists portal_path_enrollments_one_active_per_member', migration)
        self.assertIn('on public.portal_path_enrollments (user_id)', migration)
        self.assertIn("where status = 'active'", migration)
        self.assertIn('drop index if exists public.portal_path_enrollments_one_active;', migration)
        self.assertIn('intentionally does not choose', migration)
        for needle in (
            'a second active path is refused by the server',
            'exactly one active path remains after the refusal',
            'a dropped path stays in history and does not block a new active path',
            'the one-active boundary is per member, not global across members',
        ):
            self.assertIn(needle, sql_test)
        for needle in (
            'wellness active-path server-authority probe',
            'two different active paths were admitted for one member',
            'concurrent active-path admission diverged',
            'refused_active[0][1].get("code") != "23505"',
            'exactly_one_active_after_race',
            'dropped_then_restarted',
        ):
            self.assertIn(needle, harness)
        self.assertIn('partial unique server index', core_doc)
        self.assertIn('the finish write carries it when the', core_doc)

    def test_wellness_path_enrollments_page_completely(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        for needle in (
            'fn get_path_enrollment_pages',
            '&order=started_at.desc,id.desc',
            'started_at.lt.',
            'started_at.eq.',
            'id.lt.',
            'bad_pagination',
            'path_enrollment_keyset_pages_advance_the_composite_key',
            'path_enrollment_keyset_pages_fail_closed_on_a_duplicate_row',
        ):
            self.assertIn(needle, supabase)
        self.assertIn('get_path_enrollment_pages(', supabase)
        self.assertNotIn('portal_path_enrollments?select=id,path_id,status,done_positions,started_at,finished_at\
             &order=started_at.desc', supabase)
        for needle in (
            '"paths" =>',
            'target_position',
            'target_present',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'wellness core path-enrolment pagination probe',
            'the capped path-enrolment first-page fixture did not omit its target',
            'complete path-enrolment paging omitted server-held history',
            '"enrollment_rows") != 1001',
            '"target_position") != 1000',
        ):
            self.assertIn(needle, harness)
        self.assertIn('Enrolment history is', core_doc)
        self.assertIn('keyset pages ordered by newest start and enrolment id', core_doc)
        self.assertIn('path-enrolment history is read in keyset', sync_doc)
        self.assertIn('pages ordered by newest start and enrolment id', sync_doc)


    def test_wellness_practice_catalogues_page_completely(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        for needle in (
            'portal_exercises?select=id,slug,title,summary,steps,category',
            'portal_paths?select=id,slug,title,summary,theme,created_at',
            'portal_path_steps?select=id,path_id,position,title,body,exercise_slug',
            'steps_by_path.remove(&path.id)',
            'exercise_catalogue_pages_complete_then_sort_by_category',
            'path_catalogue_pages_complete_and_steps_are_not_embedded',
            'path_step_catalogue_fails_closed_on_a_duplicate_row',
            'path_catalogue_fails_closed_on_a_bad_created_at',
        ):
            self.assertIn(needle, supabase)
        self.assertNotIn('steps:portal_path_steps(position,title,body,exercise_slug)', supabase)
        for needle in (
            '"practice-catalog"',
            'target_exercise_present',
            'target_path_step_rows',
            'target_step_present',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'wellness core practice-catalogue pagination probe',
            'the capped practice-catalogue first-page fixture diverged',
            'complete practice-catalogue paging omitted server-held rows',
            '"exercise_rows": 1001',
            '"path_rows": 1001',
            '"target_path_step_rows": 1001',
        ):
            self.assertIn(needle, harness)
        self.assertIn('Path steps are read as their own', core_doc)
        self.assertIn('UUID-keyset collection and attached by path', core_doc)
        self.assertIn('embedded resource can be', sync_doc)
        self.assertIn('capped independently of its parent page', sync_doc)

    def test_invest_trade_collections_page_completely(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'invest_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'row_sync_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        for needle in (
            'fn get_created_uuid_pages',
            '&order=created_at.asc,id.asc',
            'created_at.gt.',
            'created_at.eq.',
            'id.gt.',
            'bad_pagination',
            'trade_collections_keyset_read_complete_in_creation_order',
            'trade_collection_keyset_pages_fail_closed_on_a_duplicate_row',
            'trade_collection_keyset_pages_fail_closed_on_a_bad_created_at',
        ):
            self.assertIn(needle, supabase)
        self.assertNotIn('invest_watchlist?{WATCHLIST_SELECT}&order=created_at.asc', supabase)
        self.assertNotIn('invest_recurring_contributions?{RECURRING_SELECT}&order=created_at.asc', supabase)
        self.assertNotIn('invest_stress_scenarios?select=id,name,shocks&order=created_at.asc', supabase)
        for needle in (
            '"trades-cap"',
            'watch_target_present',
            'recurring_target_present',
            'scenario_target_present',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'PGRST_DB_MAX_ROWS=1000',
            'invest core trades pagination probe',
            'the capped Invest {collection} first-page fixture diverged',
            'complete Invest trades paging omitted server-held rows',
            '"watchlist_rows": 1001',
            '"recurring_rows": 1001',
            '"scenario_rows": 1001',
        ):
            self.assertIn(needle, harness)
        self.assertIn('complete ascending `(created_at, id)` keyset pages', core_doc)
        self.assertIn('malformed or duplicated rows fail closed', core_doc)
        self.assertIn('complete `(created_at, id)` keyset reads', sync_doc)
        self.assertIn('empty page is the only end', sync_doc)

    def test_invest_positions_page_completely(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'invest_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'row_sync_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        for needle in (
            'invest_positions?select=id,account_id,asset_class,symbol',
            'last_price::text,created_at',
            'positions_keyset_read_complete_in_creation_order',
        ):
            self.assertIn(needle, supabase)
        self.assertNotIn('last_price::text\\\n             &order=created_at.asc', supabase)
        for needle in (
            '"positions-cap"',
            'position_rows',
            'target_present',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'invest core positions pagination probe',
            'the capped Invest positions first-page fixture diverged',
            'complete Invest positions paging omitted server-held rows',
            '"position_rows") != 1001',
        ):
            self.assertIn(needle, harness)
        self.assertIn('complete ascending `(created_at, id)` keyset pages', core_doc)
        self.assertIn('complete `(created_at, id)` keyset read for the same `PostgREST`', sync_doc)

    def test_invest_checkup_collections_page_completely(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'invest_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'row_sync_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        for needle in (
            'feature = "checkups"',
            'invest_theses?{CHECKUP_SELECT},created_at',
            'invest_goals?{},created_at',
            'invest_scan_items?{TOPIC_SELECT},created_at',
            'invest_strategies?{RULE_SELECT},created_at',
            'checkup_collections_keyset_read_complete_in_creation_order',
        ):
            self.assertIn(needle, supabase)
        self.assertNotIn('invest_theses?{CHECKUP_SELECT}&order=created_at.asc', supabase)
        self.assertNotIn('invest_scan_items?{TOPIC_SELECT}&order=created_at.asc', supabase)
        self.assertNotIn('invest_strategies?{RULE_SELECT}&order=created_at.asc', supabase)
        for needle in (
            '"checkups-cap"',
            'checkup_target_present',
            'goal_target_present',
            'topic_target_present',
            'rule_target_present',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'invest core check-ups pagination probe',
            'the capped Invest {collection} first-page fixture diverged',
            'complete Invest check-up collection paging omitted server-held rows',
            '"checkup_rows": 1001',
            '"goal_rows": 1001',
            '"topic_rows": 1001',
            '"rule_rows": 1001',
        ):
            self.assertIn(needle, harness)
        self.assertIn('Check-ups, goals, topics', core_doc)
        self.assertIn('complete ascending `(created_at, id)` keyset', core_doc)
        self.assertIn('Check-ups, goals, scan topics and alert rules use the same complete', sync_doc)

    def test_invest_market_prices_read_in_bounded_chunks(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'invest_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'row_sync_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        for needle in (
            'PRICE_SYMBOLS_PER_REQUEST: usize = 32',
            'fn get_market_price_chunks',
            'symbols.chunks(PRICE_SYMBOLS_PER_REQUEST)',
            'market_price_marks_read_in_bounded_symbol_chunks',
        ):
            self.assertIn(needle, supabase)
        self.assertNotIn('let prices = if symbols.is_empty()', supabase)
        for needle in ('"prices-cap"', 'snapshot_priced_rows', 'target_unpriced'):
            self.assertIn(needle, probe)
        for needle in (
            'invest core market-price chunking probe',
            'the capped Invest market-price first-page fixture diverged',
            'capped Invest market-price reads omitted server-held rows',
            'price_symbols = [f"P{index:04d}" for index in range(1000)]',
        ):
            self.assertIn(needle, harness)
        self.assertIn('bounded 32-symbol chunks', core_doc)
        self.assertIn('bounded 32-symbol chunks', sync_doc)

    def test_invest_tally_thread_messages_page_completely(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'invest_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'row_sync_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for needle in (
            'fn fetch_thread',
            'let messages = self.get_created_uuid_pages(',
            'invest_chat_messages?select=id,thread_id,role,content,action',
            'a_tally_thread_keyset_reads_every_message_in_creation_order',
        ):
            self.assertIn(needle, supabase)
        self.assertNotIn('invest_chat_messages?select=id,thread_id,role,content,action,\
                 action_undone,sources,feedback,created_at&thread_id=eq.{id}&order=created_at.asc', supabase)
        for needle in ('"thread-cap"', 'message_rows', 'target_present'):
            self.assertIn(needle, probe)
        for needle in (
            'payload.get("action") == "chat"',
            'invest core Tally transcript pagination probe',
            'the capped Tally transcript first-page fixture diverged',
            'capped Tally transcript reads omitted server-held rows',
            'message_rows = []',
        ):
            self.assertIn(needle, harness)
        self.assertIn('thread is read again in complete ascending `(created_at, id)` keyset', core_doc)

    def test_invest_account_charter_mute_collections_page_completely(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'invest_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'row_sync_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        for needle in (
            'fn get_created_key_pages',
            'created_key_pages_read_every_text_keyed_row_in_creation_order',
            'invest_accounts?{ACCOUNTS_SELECT}',
            'last_evaluated_at,sync_revision,created_at',
            'invest_news_source_mutes?select=source,created_at',
            '"source"',
        ):
            self.assertIn(needle, supabase)
        self.assertNotIn('invest_news_source_mutes?select=source",', supabase)
        self.assertNotIn('sync_revision&order=version.desc', supabase)
        for needle in (
            '"accounts-cap"',
            'account_target_present',
            'charter_target_present',
            'mute_target_present',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'invest core account/Charter/mute pagination probe',
            'the capped Invest {name} first-page fixture diverged',
            'capped Invest account/Charter/mute reads omitted server-held rows',
            'account_rows = []',
        ):
            self.assertIn(needle, harness)
        self.assertIn('Accounts are read in complete ascending `(created_at, id)` keyset', core_doc)
        self.assertIn('muted sources are read in complete ascending `(created_at, source)` keyset', core_doc.lower())
        self.assertIn('muted news sources use complete', sync_doc)

    def test_invest_news_scope_uses_server_side_latest_rpc(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'invest_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'row_sync_postgrest.py').read_text()
        migration = (ROOT / 'backends' / 'invest' / 'supabase' / 'migrations' / '0074_invest_market_news_latest_rpc.sql').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        for needle in (
            '"invest_market_news_latest"',
            '"p_symbols": symbols',
            '"p_limit": HEADLINES_KEPT',
            'news_symbols_are_posted_to_the_server_side_latest_read',
        ):
            self.assertIn(needle, supabase)
        self.assertNotIn('invest_market_news?select=id,symbol,title,url,source,published_at', supabase)
        self.assertNotIn('symbol.eq.,symbol.in.({list})', supabase)
        for needle in ('"news-url-cap"', 'target_present', 'decoy_present'):
            self.assertIn(needle, probe)
        for needle in (
            'returns table (',
            'security invoker',
            "n.symbol = ''",
            'n.symbol = any(coalesce(p_symbols',
            'order by n.published_at desc nulls last, n.id',
            'limit least(greatest(coalesce(p_limit, 100), 0), 100)',
            'grant execute on function public.invest_market_news_latest(text[], integer)',
        ):
            self.assertIn(needle, migration)
        for needle in (
            'invest core server-scoped news probe',
            'the large Invest news URL fixture diverged',
            'server-scoped Invest news read missed the exact top-100 boundary',
            'news_symbols = [f"N{index:05d}" for index in range(6000)]',
            'long_url_bytes',
            'OUT{index:03d}',
        ):
            self.assertIn(needle, harness)
        self.assertIn('posts the held/watched symbol scope to the server-side `invest_market_news_latest`', core_doc)
        self.assertIn('posted in the RPC body, never encoded as a growing `in(...)` URL', sync_doc)

    def test_wellness_path_steps_write_atomically_on_the_server(self):
        practice = (ROOT / 'core' / 'dutiva-core' / 'src' / 'practice.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_row_sync_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'member_row_sync_postgrest.py').read_text()
        migration = (ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations' / '20261223020000_path_step_atomic_writes.sql').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        self.assertIn('.write_path_step(t, enrollment_id, position, done)', practice)
        set_step = practice[practice.index('pub(crate) fn set_path_step'):practice.index('pub(crate) fn leave_path')]
        self.assertNotIn('done_positions', set_step)
        self.assertNotIn('update_row(t, "portal_path_enrollments"', set_step)
        self.assertIn('/rest/v1/rpc/portal_path_step_write', supabase)
        self.assertIn('path_step_write_uses_the_atomic_server_transition', supabase)
        self.assertIn('"path-step-write"', probe)
        for needle in (
            'for update',
            'invalid_practice',
            'array_remove(v_enrollment.done_positions, p_position)',
            "status = case when v_finished then 'finished' else 'active' end",
            'grant execute on function public.portal_path_step_write',
        ):
            self.assertIn(needle, migration)
        for needle in (
            'wellness path-step atomic-write probe',
            'concurrent path-step writes lost one server transition',
            'path_step_state != "1,2|active"',
            'path_finish_state != "1,2,3,4|finished|dated"',
            'blocked_before_release',
            'wait_for_two_blocked_path_writes',
            'unchecked_state != "1|active"',
            'invalid_step_refused',
            '"finish_dated": True',
            '"uncheck_rechecked": True',
        ):
            self.assertIn(needle, harness)
        self.assertIn('concurrent checks on two devices cannot overwrite', core_doc)
        self.assertIn('device-computed replacement of the enrolment', sync_doc)

    def test_member_copy_export_uses_complete_keyset_pages(self):
        account = (ROOT / 'core' / 'dutiva-core' / 'src' / 'account.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        readme = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'README.md').read_text()
        harness = (
            ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'export_paging_postgrest.py'
        ).read_text()
        validation = (
            ROOT / 'docs' / 'validation' / '0215-invest-export-keyset-pagination.md'
        ).read_text()
        for needle in (
            'fn export_order_columns',
            'fn export_key(row: &Value',
            'fn export_cursor(columns: &[&str], key: &[String])',
            'only an empty page ends the export',
            'if rows.is_empty() {',
            'return Err(CoreError::Server("bad_response".into()));',
        ):
            self.assertIn(needle, account)
        self.assertNotIn('&offset={}', account)
        self.assertNotIn('if n < EXPORT_PAGE {', account)
        for needle in (
            'served at most 500 at a time as a server with a lower row cap',
            'let after = param("id=gt.").map_or(0, |cursor| cursor + 1);',
            'r.contains("portal_checkins") && r.contains("id=gt.999")',
            'r.contains("portal_checkins") && r.contains("id=gt.1004")',
            'missing empty-page completion read',
            'the_export_reads_past_the_servers_row_ceiling_and_keeps_this_devices_copy',
        ):
            self.assertIn(needle, api)
        self.assertIn(
            'only an empty page ends the read, so a lower server row cap cannot truncate the copy',
            core_doc,
        )
        self.assertIn(
            'malformed or duplicated cursor evidence fails the copy rather than silently truncating it',
            core_doc,
        )
        self.assertIn('export_paging_postgrest.py` caps disposable PostgREST at 500 rows', readme)
        self.assertIn('composite-keyed market snapshot table', readme)
        for needle in (
            'PGRST_DB_MAX_ROWS', '500', '501', 'watchlist_target_present',
            'mute_target_present', 'snapshot_target_present', '"export-pages core"',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'capped at 500 rows', '501', 'keyset pages', 'id-keyed table',
            'text-keyed table', 'composite-keyed market snapshot table',
        ):
            self.assertIn(needle, validation)

    def test_press_desk_reads_complete_keyset_pages(self):
        press = (ROOT / 'core' / 'dutiva-core' / 'src' / 'press.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'press_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'press' / 'supabase' / 'tests' / 'press_paging_postgrest.py').read_text()
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0216-press-desk-keyset-pagination.md').read_text()

        for needle in (
            'if page.is_empty() {',
            'Uuid::parse_str(id).is_err()',
            'return Err(CoreError::Server("bad_pagination".into()))',
            'a_desk_past_one_postgrest_page_syncs_whole',
            'a_malformed_paging_key_fails_closed',
            'a_duplicated_paging_key_fails_closed',
            'id=gt.00000000-0000-4000-8000-000000001000',
        ):
            self.assertIn(needle, press)
        self.assertNotIn('if count < 1000 || next.is_empty() || next == after', press)
        for needle in ('mention_rows', 'target_present', 'press_door()?'):
            self.assertIn(needle, probe)
        for needle in (
            'PGRST_DB_MAX_ROWS={CAP}',
            'ROWS = 1001',
            'CAP = 500',
            'press paging core',
            'direct_target_present',
            'TESTS / "local_shims.sql"',
        ):
            self.assertIn(needle, harness)
        self.assertIn('clean python3 backends/press/supabase/tests/press_paging_postgrest.py', backend)
        self.assertIn('empty page ends the read, and malformed or duplicated key evidence fails', core_doc)
        self.assertIn('only an empty page ends the read. The response itself must be an array', sync_doc)
        for needle in (
            '500-row server cap',
            'terminal empty-page read',
            '{"mention_rows": 1001, "target_present": true}',
        ):
            self.assertIn(needle, validation)

    def test_hr_careers_reads_complete_keyset_pages(self):
        careers = (ROOT / 'core' / 'dutiva-core' / 'src' / 'careers.rs').read_text()
        careers_more = (ROOT / 'core' / 'dutiva-core' / 'src' / 'careers_more.rs').read_text()
        hr = (ROOT / 'core' / 'dutiva-core' / 'src' / 'hr_work.rs').read_text()
        careers_probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'careers_paging_probe.rs').read_text()
        hr_probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'hr_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'hr' / 'supabase' / 'tests' / 'hr_careers_paging_postgrest.py').read_text()
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        apply_sql = (ROOT / 'tool' / 'backend_hr_apply_sql.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0218-hr-careers-keyset-pagination.md').read_text()

        for needle in (
            'pub(crate) fn careers_read_all',
            'if page.is_empty() {',
            'format!("&id=gt.{after}")',
            'return Err(CoreError::Server("bad_pagination".into()))',
            '&order=id.asc',
            'capped_postings_sync_every_row',
            'capped_export_rows_copy_every_row',
            'a_malformed_careers_paging_key_fails_closed',
            'a_duplicated_careers_paging_key_fails_closed',
        ):
            self.assertIn(needle, careers)
        self.assertNotIn('&offset={}', careers)
        self.assertIn('core.careers_read_all(session, &path)?', careers_more)
        self.assertNotIn('EXPORT_PAGE', careers_more)
        for needle in (
            'if paged && page.is_empty() {',
            'if paged && Uuid::parse_str(id).is_err() {',
            'return Err(CoreError::Server("bad_pagination".into()))',
            'a_kind_with_more_than_one_page_syncs_every_row',
            'the terminal empty-page read is required',
            'a_malformed_hr_paging_key_fails_closed',
            'a_duplicated_hr_paging_key_fails_closed',
        ):
            self.assertIn(needle, hr)
        self.assertNotIn('&order=created_at.desc,id.asc&limit={SYNC_PAGE}', hr)
        for needle in ('posting_rows', 'application_rows', 'posting_target_present'):
            self.assertIn(needle, careers_probe)
        for needle in ('people_rows', 'target_present', 'hr_people()?'):
            self.assertIn(needle, hr_probe)
        for needle in (
            'EMPLOYEE_ROWS = 1001',
            'POSTING_ROWS = 1001',
            'APPLICATION_ROWS = 501',
            'CAP = 500',
            'PGRST_DB_MAX_ROWS={CAP}',
            'schema-only',
            'posting_target_present',
            'application_target_present',
        ):
            self.assertIn(needle, harness)
        self.assertIn('clean python3 backends/hr/supabase/tests/hr_careers_paging_postgrest.py', backend)
        self.assertIn('if mode == "schema-only":', apply_sql)
        self.assertIn('Applications, postings and export collections are read in ascending id keyset pages', core_doc)
        self.assertIn('only an empty page ends the read, and malformed or duplicated cursor evidence', core_doc)
        self.assertIn('HR and Careers capped collection reads', sync_doc)
        for needle in (
            '500-row server cap',
            'terminal empty-page read',
            '{"posting_rows": 1001',
            '"application_rows": 501',
            '6/6 detected',
        ):
            self.assertIn(needle, validation)

    def test_ops_reads_complete_keyset_pages(self):
        ops = (ROOT / 'core' / 'dutiva-core' / 'src' / 'ops.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'ops_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'ops' / 'supabase' / 'tests' / 'ops_paging_postgrest.py').read_text()
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0219-ops-keyset-pagination.md').read_text()

        for needle in (
            'fn ops_read_rows',
            'if rows.is_empty() {',
            'if Uuid::parse_str(id).is_err() {',
            'return Err(CoreError::Server("bad_pagination".into()))',
            'a_large_server_collection_is_read_page_by_page',
            'the terminal empty-page read is required',
            'a_malformed_ops_paging_key_fails_closed',
            'a_duplicated_ops_paging_key_fails_closed',
        ):
            self.assertIn(needle, ops)
        self.assertNotIn('if count < PAGE {', ops)
        self.assertNotIn('a malformed page must never loop', ops)
        for needle in ('notification_rows', 'target_present', 'ops_notifications()?'):
            self.assertIn(needle, probe)
        for needle in (
            'ROWS = 1001',
            'CAP = 500',
            'PGRST_DB_MAX_ROWS={CAP}',
            'local_shims.sql',
            'notification_rows',
            'target_present',
        ):
            self.assertIn(needle, harness)
        self.assertIn('clean python3 backends/ops/supabase/tests/ops_paging_postgrest.py', backend)
        self.assertIn('only an empty page ends the read, and malformed or duplicated UUID cursor evidence fails closed', core_doc)
        self.assertIn('Ops capped collection reads', sync_doc)
        for needle in (
            '500-row server cap',
            'terminal empty-page cursor read',
            '{"notification_rows": 1001, "target_present": true}',
            '{"notification_rows": 500, "target_present": false}',
            '3/3 detected',
        ):
            self.assertIn(needle, validation)

    def test_memory_pull_completes_monotonic_change_sequence_pages(self):
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_memory_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'memory_paging_postgrest.py').read_text()
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0220-memory-change-sequence-pagination.md').read_text()

        pull = api[api.index('fn pull_memories'):api.index('fn erasure_operation_id')]
        for needle in (
            'if page.rows.is_empty() {',
            'if row.change_seq <= previous {',
            'return Err(CoreError::Server("bad_pagination".into()))',
        ):
            self.assertIn(needle, pull)
        for needle in (
            'the_memory_pull_reads_past_the_servers_row_ceiling',
            'the terminal empty-page memory pull is required',
            'duplicated_memory_pull_sequence_evidence_fails_closed',
        ):
            self.assertIn(needle, api)
        self.assertNotIn('if count < crate::memory::PAGE as usize {', pull)
        for needle in ('memory_rows', 'target_present', 'memories()?'):
            self.assertIn(needle, probe)
        for needle in (
            'ROWS = 503',
            'CAP = 400',
            'PGRST_DB_MAX_ROWS={CAP}',
            'portal_memory_v2_changes',
            'memory_rows',
            'target_present',
        ):
            self.assertIn(needle, harness)
        self.assertIn('clean python3 backends/wellness/supabase/tests/memory_paging_postgrest.py', backend)
        self.assertIn('monotonic change-sequence evidence validated before application', core_doc)
        self.assertIn('only an explicit empty page completes the pull', sync_doc)
        self.assertIn('Non-monotonic or duplicated sequence evidence fails closed', sync_doc)
        for needle in (
            '400-row transport cap',
            '{"memory_rows": 503, "target_present": true}',
            'terminal empty-page request',
            '2/2 detected',
        ):
            self.assertIn(needle, validation)

    def test_conversation_backward_keyset_pagination(self):
        notes = (ROOT / 'core' / 'dutiva-core' / 'src' / 'notes.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        mira = (ROOT / 'core' / 'dutiva-core' / 'src' / 'mira.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_conversation_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'conversation_paging_postgrest.py').read_text()
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        note_ui = (ROOT / 'apps' / 'wellness' / 'lib' / 'notes_screen.dart').read_text()
        mira_ui = (ROOT / 'apps' / 'wellness' / 'lib' / 'mira.dart').read_text()
        mira_ui_test = (ROOT / 'apps' / 'wellness' / 'test' / 'mira_data_test.dart').read_text()
        fake_core = (ROOT / 'apps' / 'wellness' / 'test' / 'fake_core.dart').read_text()
        french_review = (ROOT / 'docs' / 'review' / 'french.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0221-conversation-backward-keyset-pagination.md').read_text()
        bridge_rust = (ROOT / 'packages' / 'dutiva_bridge' / 'rust' / 'src' / 'api' / 'wellness.rs').read_text()
        bridge_dart = (ROOT / 'packages' / 'dutiva_bridge' / 'lib' / 'src' / 'rust_wellness' / 'api' / 'wellness.dart').read_text()
        uniffi = (ROOT / 'bindings' / 'uniffi' / 'src' / 'lib.rs').read_text()
        kotlin = (ROOT / 'bindings' / 'uniffi' / 'kotlin' / 'ca' / 'dutiva' / 'core' / 'dutiva_uniffi.kt').read_text()
        swift = (ROOT / 'bindings' / 'uniffi' / 'swift' / 'DutivaCore.swift').read_text()

        for source in (notes, supabase):
            self.assertIn('order=created_at.desc,id.desc&limit={remaining}', source)
            self.assertIn('if page.is_empty() {', source)
            self.assertIn('backward_key_is_before', source)
            self.assertIn('push_backward_key_filter', source)
        for needle in (
            'pub(crate) fn valid_backward_key',
            'pub(crate) fn backward_key_is_before',
            'pub(crate) fn parse_backward_before',
            'pub(crate) fn push_backward_key_filter',
            'mira_message_pages_read_past_a_lower_transport_cap',
            'a_composite_mira_before_cursor_includes_an_equal_timestamp_older_row',
            'malformed_mira_pagination_evidence_fails_closed',
            'duplicated_mira_pagination_evidence_fails_closed',
            'out_of_order_mira_pagination_evidence_fails_closed',
            'noncanonical_mira_pagination_key_evidence_fails_closed',
        ):
            self.assertIn(needle, supabase)
        for needle in (
            'parse_backward_before(b)',
            'local_mira_pages_with_a_composite_cursor',
        ):
            self.assertIn(needle, mira)
        for needle in (
            'a_capped_note_thread_page_still_exposes_older_notes',
            'a_composite_note_before_cursor_includes_an_equal_timestamp_older_row',
            'malformed_note_pagination_evidence_fails_closed',
            'duplicated_note_pagination_evidence_fails_closed',
        ):
            self.assertIn(needle, api)
        self.assertLess(notes.index('parse_backward_before'), notes.index('thread_row(thread_id)'))
        self.assertIn('fake.note_reads.lock().unwrap().is_empty()', api)
        self.assertIn("ValueKey('note-earlier')", note_ui)
        self.assertIn("'${visible.createdAt}|${visible.id}'", note_ui)
        self.assertIn("'${first.createdAt}|${first.id}'", mira_ui)
        self.assertIn('mergeConversationLatest(', mira_ui)
        self.assertIn('messages = _withEarlier(page.messages)', mira_ui)
        self.assertIn('current: messages,', mira_ui)
        self.assertIn(
            "final page = await _core.miraMessages(thread, before: '${first.createdAt}|${first.id}');"
            '\n      if (threadId != thread) return;',
            mira_ui,
        )
        self.assertIn('a stale earlier Mira page is not applied to another thread', mira_ui_test)
        self.assertIn('nextMiraPage', fake_core)
        self.assertIn('`WellnessCommunity.earlierNotes` | Show earlier messages | Afficher les messages précédents | Wellness: Community: private notes', french_review)
        for needle in (
            'mira_rows',
            'mira_oldest_present',
            'note_rows',
            'note_oldest_present',
            'note_thread(&note_thread, Some(&note_before))',
            'remote.mira_messages(&access_token',
            'Hosted inference is off in a production-shaped binary',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'MIRA_ROWS = 51',
            'NOTE_ROWS = 151',
            'PGRST_DB_MAX_ROWS={MIRA_CAP}',
            'mira direct capped fixture',
            'note direct capped fixture',
        ):
            self.assertIn(needle, harness)
        self.assertIn('clean python3 backends/wellness/supabase/tests/conversation_paging_postgrest.py', backend)
        self.assertIn('Server-capped short pages continue by keyset', core_doc)
        self.assertIn('created_at|id', core_doc)
        for surface in (bridge_rust, bridge_dart, uniffi, kotlin, swift):
            self.assertIn('created_at|id', surface)
        for needle in (
            '40-row transport ceiling',
            'created_at|id',
            'equal-timestamp',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)

    def test_inbox_preview_keyset_paging(self):
        notes = (ROOT / 'core' / 'dutiva-core' / 'src' / 'notes.rs').read_text()
        mira = (ROOT / 'core' / 'dutiva-core' / 'src' / 'mira.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_inbox_preview_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'inbox_preview_paging_postgrest.py').read_text()
        backend = (ROOT / 'tool' / 'backend_checks_local.sh').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0222-inbox-preview-keyset-paging.md').read_text()

        for source in (notes, mira):
            self.assertIn('while !waiting.is_empty() {', source)
            self.assertIn('push_backward_key_filter(&mut path, created_at, id)', source)
            self.assertIn('valid_backward_key(created_at, id)', source)
            self.assertIn('backward_key_is_before', source)
        self.assertIn('&thread_id=in.({})&order=created_at.desc,id.desc&limit=500', notes)
        self.assertIn('&thread_id=in.({})&order=created_at.desc,id.desc&limit=400', mira)
        for needle in (
            'a_capped_notes_inbox_still_finds_each_threads_latest_note',
            'a_capped_mira_inbox_still_finds_each_threads_latest_message',
            'chat_thread_rows',
            'chat_message_rows',
        ):
            self.assertIn(needle, api)
        for needle in (
            'live_mira_inbox_preview_paging',
            'DUTIVA_LIVE_MIRA_BASE',
            'OffsetDateTime::parse(&target.last_at, &Rfc3339)',
        ):
            self.assertIn(needle, mira)
        for needle in (
            'target_thread_present',
            'target_last_from_them',
            'core.notes()?',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'FILLER_ROWS = 500',
            'MIRA_FILLER_ROWS = 400',
            'PGRST_DB_MAX_ROWS={CAP}',
            'mira inbox direct capped fixture',
            'notes inbox preview paging probe passed',
            'run_live_mira_test',
        ):
            self.assertIn(needle, harness)
        self.assertIn('clean python3 backends/wellness/supabase/tests/inbox_preview_paging_postgrest.py', backend)
        self.assertIn('server-capped short scan pages continue by keyset', core_doc)
        for needle in (
            'inbox preview keyset paging',
            'server-held Mira',
            'not snapshot isolation',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)

    def test_thread_lists_page_completely_by_created_id_keyset(self):
        notes = (ROOT / 'core' / 'dutiva-core' / 'src' / 'notes.rs').read_text()
        mira = (ROOT / 'core' / 'dutiva-core' / 'src' / 'mira.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'thread_list_paging_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0226-thread-list-keyset-paging.md').read_text()

        for needle in (
            'fn note_thread_side_rows(&self, column: &str, me: &str)',
            'created_at&{column}=eq.{me}&order=created_at.desc,id.desc&limit=500',
            'self.note_thread_side_rows("member_a", &me)?',
            'self.note_thread_side_rows("member_b", &me)?',
        ):
            self.assertIn(needle, notes)
        for needle in (
            '/rest/v1/portal_chat_threads?select=id,title,created_at&order=created_at.desc,id.desc&limit=400',
            'push_backward_key_filter(&mut path, created_at, id)',
            'backward_key_is_before(cursor.as_ref(), created_at, id)',
        ):
            self.assertIn(needle, mira)
        for source in (notes, mira):
            self.assertIn('valid_backward_key', source)
            self.assertIn('bad_pagination', source)
        for needle in (
            'a_capped_notes_inbox_still_lists_every_note_thread',
            'a_capped_mira_inbox_still_lists_every_thread',
            'malformed_note_thread_list_evidence_fails_closed',
            'malformed_mira_thread_list_evidence_fails_closed',
            'duplicated_note_thread_list_evidence_fails_closed',
            'note_thread_cap',
            'chat_thread_cap',
        ):
            self.assertIn(needle, api)
        for needle in (
            'PGRST_DB_MAX_ROWS',
            'note thread direct capped fixture',
            'mira thread direct capped fixture',
            '"thread_count": THREAD_TOTAL',
            'thread-list paging PostgreSQL/PostgREST integration passed',
        ):
            self.assertIn(needle, harness)
        self.assertIn('conversation list itself is read in complete newest-first `(created_at, id)` keyset pages', core_doc)
        for needle in (
            'thread-list keyset paging',
            '41',
            'not snapshot isolation',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)

    def test_blocked_members_page_completely_by_blocked_id_keyset(self):
        notes = (ROOT / 'core' / 'dutiva-core' / 'src' / 'notes.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_blocked_members_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'blocked_members_paging_postgrest.py').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0227-blocked-member-keyset-paging.md').read_text()

        for needle in (
            'fn blocked_member_rows(&self, me: &str)',
            'order=blocked_id.asc&limit=500',
            '&blocked_id=gt.',
            'fn valid_uuid_key(id: &str) -> bool',
            'bad_pagination',
        ):
            self.assertIn(needle, notes)
        for needle in (
            'a_capped_notes_inbox_still_lists_every_blocked_member',
            'malformed_blocked_member_evidence_fails_closed',
            'duplicated_blocked_member_evidence_fails_closed',
            'note_block_rows',
            'note_block_cap',
        ):
            self.assertIn(needle, api)
        for needle in (
            'blocked_count',
            'target_present',
            'core.notes()?',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'PGRST_DB_MAX_ROWS',
            'blocked-member direct capped fixture',
            '"blocked_count": BLOCK_TOTAL',
            'blocked-member paging PostgreSQL/PostgREST integration passed',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'blocked-member keyset paging',
            'not snapshot isolation',
            'synthetic and',
        ):
            self.assertIn(needle, validation)

    def test_note_requests_page_completely_by_created_id_keyset(self):
        notes = (ROOT / 'core' / 'dutiva-core' / 'src' / 'notes.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_note_requests_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'note_requests_paging_postgrest.py').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0228-note-request-keyset-paging.md').read_text()

        for needle in (
            'fn note_request_side_rows(&self, column: &str, me: &str)',
            'order=created_at.desc,id.desc&limit=500',
            'push_backward_key_filter(&mut path, created_at, id)',
            'bad_pagination',
        ):
            self.assertIn(needle, notes)
        for needle in (
            'a_capped_notes_inbox_still_lists_every_note_request',
            'malformed_note_request_evidence_fails_closed',
            'duplicated_note_request_evidence_fails_closed',
            'note_request_rows',
            'note_request_cap',
        ):
            self.assertIn(needle, api)
        for needle in (
            'incoming_count',
            'target_present',
            'core.notes()?',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'PGRST_DB_MAX_ROWS',
            'note-request direct capped fixture',
            '"incoming_count": REQUEST_TOTAL',
            'note-request paging PostgreSQL/PostgREST integration passed',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'private-note request keyset paging',
            'not snapshot isolation',
            'unique synthetic sender pairs',
        ):
            self.assertIn(needle, validation)

    def test_invitations_page_completely_by_id_keyset(self):
        press = (ROOT / 'core' / 'dutiva-core' / 'src' / 'press.rs').read_text()
        ops = (ROOT / 'core' / 'dutiva-core' / 'src' / 'ops.rs').read_text()
        hr = (ROOT / 'core' / 'dutiva-core' / 'src' / 'hr_settings.rs').read_text()
        hr_fake = (ROOT / 'core' / 'dutiva-core' / 'src' / 'hr_work.rs').read_text()
        press_harness = (ROOT / 'backends' / 'press' / 'supabase' / 'tests' / 'press_paging_postgrest.py').read_text()
        ops_harness = (ROOT / 'backends' / 'ops' / 'supabase' / 'tests' / 'ops_paging_postgrest.py').read_text()
        hr_harness = (ROOT / 'backends' / 'hr' / 'supabase' / 'tests' / 'hr_careers_paging_postgrest.py').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0229-invitation-keyset-paging.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for source, helper, regression in (
            (press, 'fn press_invitation_rows(&self, org: Uuid)', 'a_capped_press_invitation_page_still_lists_every_invitation'),
            (ops, 'fn ops_invitation_rows(&self, org: Uuid)', 'a_capped_ops_invitation_page_still_lists_every_invitation'),
        ):
            for needle in (
                helper,
                'order=id.asc&limit=500',
                '&id=gt.',
                'bad_pagination',
                regression,
            ):
                self.assertIn(needle, source)
        for needle in (
            'fn hr_invitation_rows(&self, org: Uuid, access_token: &str)',
            'order=id.asc&limit=500',
            '&id=gt.',
            'bad_pagination',
        ):
            self.assertIn(needle, hr)
        for needle in (
            'a_capped_hr_invitation_page_still_lists_every_invitation',
            'malformed_hr_invitation_evidence_fails_closed',
            'duplicated_hr_invitation_evidence_fails_closed',
        ):
            self.assertIn(needle, hr_fake)
        for harness, direct, expected in (
            (press_harness, 'press direct capped invitations', '"invitation_rows": INVITATION_ROWS'),
            (ops_harness, 'ops direct capped invitations', '"invitation_rows": INVITATION_ROWS'),
            (hr_harness, 'organization_invitations', '"invitation_rows": INVITATION_ROWS'),
        ):
            self.assertIn('PGRST_DB_MAX_ROWS', harness)
            self.assertIn(direct, harness)
            self.assertIn(expected, harness)
        for needle in (
            'invitation keyset paging',
            'not snapshot isolation',
            "Sentinel's separate invitation read is validated independently",
        ):
            self.assertIn(needle, validation)
        self.assertIn('open invitations are read in complete ascending id keyset pages', wiki)

    def test_sentinel_invitations_page_completely_by_id_keyset(self):
        book = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel_book.rs').read_text()
        tests = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel_tests.rs').read_text()
        live_probe = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        harness = (ROOT / 'backends' / 'sentinel' / 'supabase' / 'tests' / 'sentinel_invitations_paging_postgrest.py').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0230-sentinel-invitation-keyset-paging.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for needle in (
            'fn sentinel_invitation_rows(&self, org: Uuid)',
            'order=id.asc&limit=500',
            'path.push_str("&id=gt.");',
            'bad_pagination',
        ):
            self.assertIn(needle, book)
        for needle in (
            'a_capped_sentinel_invitation_list_still_lists_every_open_invitation',
            'malformed_sentinel_invitation_evidence_fails_closed',
            'duplicated_sentinel_invitation_evidence_fails_closed',
            'page.into_iter().take(limit.min(500)).collect()',
        ):
            self.assertIn(needle, tests)
        for needle in (
            'sentinel_live_open_invitation_paging',
            'SENTINEL_LIVE_INVITATION_ROWS',
            'SENTINEL_LIVE_INVITATION_TARGET_PRESENT',
        ):
            self.assertIn(needle, live_probe)
        for needle in (
            'PGRST_DB_MAX_ROWS=500',
            'sentinel_live_open_invitation_paging',
            'SENTINEL INVITATION PAGING POSTGREST PASSED',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'Sentinel open-invitation keyset paging',
            'not snapshot isolation',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('open invitations read in complete ascending id keyset pages', wiki)

    def test_library_devices_page_completely_by_id_keyset(self):
        remote = (ROOT / 'core' / 'dutiva-core' / 'src' / 'remote.rs').read_text()
        transport = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        shelf = (ROOT / 'core' / 'dutiva-core' / 'src' / 'shelf.rs').read_text()
        harness = (ROOT / 'backends' / 'library' / 'supabase' / 'tests' / 'library_device_paging_postgrest.py').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0231-library-device-keyset-paging.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for needle in (
            'after_device_id: Option<&str>',
            'ascending device-id page',
        ):
            self.assertIn(needle, remote)
        for needle in (
            'order=device_id.asc&limit=500',
            '&device_id=gt.',
            'library_live_device_inventory_paging',
            'LIBRARY_LIVE_DEVICE_ROWS',
            'LIBRARY_LIVE_DEVICE_TARGET_PRESENT',
            'LIBRARY_LIVE_DEVICE_PAGING_PASSED',
        ):
            self.assertIn(needle, transport)
        for needle in (
            'fn library_device_rows(&self)',
            'after_device_id.map(str::to_owned)',
            '.take(500)',
            'a_capped_hosted_device_inventory_still_lists_every_device',
            'malformed_hosted_device_paging_evidence_fails_closed',
            'duplicated_hosted_device_paging_evidence_fails_closed',
        ):
            self.assertIn(needle, shelf)
        for needle in (
            'library_live_device_inventory_paging',
            'LIBRARY DEVICE PAGING POSTGREST PASSED',
            'LIBRARY_AUTH_DB_URL',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'Library hosted-device keyset paging',
            'not snapshot isolation',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('complete ascending device-id keyset pages', wiki)

    def test_saved_posts_page_completely_and_batch_post_reads(self):
        community = (ROOT / 'core' / 'dutiva-core' / 'src' / 'community.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'saved_posts_paging_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_saved_posts_paging_probe.rs').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0232-saved-post-keyset-paging.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for needle in (
            'fn saved_post_rows(&self)',
            'order=post_id.asc&limit=200',
            '&post_id=gt.',
            'fn posts_by_id_batches(&self, ids: &[String])',
            'for chunk in ids.chunks(100)',
            'fn post_flags_by_id_batches(',
        ):
            self.assertIn(needle, community)
        for needle in (
            'a_capped_saved_post_shelf_still_lists_every_saved_post',
            'malformed_saved_post_paging_evidence_fails_closed',
            'duplicated_saved_post_paging_evidence_fails_closed',
            'fake_single_key_page(rows, path, usize::MAX, "post_id")',
        ):
            self.assertIn(needle, api)
        for needle in (
            'saved-post paging PostgreSQL/PostgREST integration passed',
            'wellness-saved-posts-paging-probe',
            'PGRST_DB_MAX_ROWS=500',
            '"post_count": TOTAL',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'core.saved_posts()',
            '"post_count": posts.len()',
            '"oldest_present"',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'Wellness saved-post keyset paging',
            'not snapshot isolation',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('complete ascending post-id keyset pages', wiki)

    def test_shared_checkins_page_completely_and_batch_hold_reads(self):
        community = (ROOT / 'core' / 'dutiva-core' / 'src' / 'community.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'shared_checkins_paging_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_shared_checkins_paging_probe.rs').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0234-shared-checkin-keyset-paging.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for needle in (
            'fn shared_checkin_rows(&self, cutoff: &str)',
            'order=created_at.desc,id.desc&limit=200',
            'push_backward_key_filter(&mut path, created_at, id)',
            'fn checkin_hold_ids(&self, ids: &[String])',
            'for chunk in ids.chunks(100)',
        ):
            self.assertIn(needle, community)
        for needle in (
            'a_capped_shared_checkin_row_still_lists_every_fresh_checkin',
            'malformed_shared_checkin_paging_evidence_fails_closed',
            'duplicated_shared_checkin_paging_evidence_fails_closed',
            'community_checkin_hold_reads',
        ):
            self.assertIn(needle, api)
        for needle in (
            'shared-checkin paging PostgreSQL/PostgREST integration passed',
            'wellness-shared-checkins-paging-probe',
            'PGRST_DB_MAX_ROWS=100',
            '"checkin_count": TOTAL',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'core.shared_checkins()',
            '"checkin_count": rows.len()',
            '"boundary_holds"',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'Wellness shared-checkin keyset paging',
            'not snapshot isolation',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('backward composite created-at/id keyset pages', wiki)

    def test_profile_posts_page_completely_by_published_keyset(self):
        community = (ROOT / 'core' / 'dutiva-core' / 'src' / 'community.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'profile_paging_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_profile_paging_probe.rs').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0236-profile-keyset-paging.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for needle in (
            'fn profile_post_rows(&self, handle: &str)',
            'order=published_at.desc,id.desc&limit=200',
            'push_backward_key_filter_on(',
            '"published_at"',
        ):
            self.assertIn(needle, community)
        for needle in (
            'a_limited_handle_profile_still_lists_every_shared_post',
            'malformed_profile_paging_evidence_fails_closed',
            'duplicated_profile_paging_evidence_fails_closed',
            'community_profile_post_reads',
        ):
            self.assertIn(needle, api)
        for needle in (
            'profile paging PostgreSQL/PostgREST integration passed',
            'wellness-profile-paging-probe',
            '"post_count": TOTAL',
            'community_profile_page',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'core.profile("writer")',
            '"post_count": profile.posts.len()',
            '"newest_first"',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'Wellness profile keyset paging',
            'not snapshot isolation',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('backward composite published-at/id keyset pages', wiki)

    def test_thread_replies_page_completely_by_created_keyset(self):
        community = (ROOT / 'core' / 'dutiva-core' / 'src' / 'community.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'thread_paging_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_thread_paging_probe.rs').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0245-thread-reply-keyset-paging.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for needle in (
            'fn thread_reply_rows(&self, post_id: &str)',
            'order=created_at.desc,id.desc&limit={REPLY_PAGE}',
            'push_backward_key_filter(&mut path, created_at, id)',
        ):
            self.assertIn(needle, community)
        for needle in (
            'thread_reply_paging_reads_every_reply',
            'malformed_thread_reply_paging_evidence_fails_closed',
            'duplicated_thread_reply_paging_evidence_fails_closed',
            'community_thread_reply_reads',
        ):
            self.assertIn(needle, api)
        for needle in (
            'thread paging PostgreSQL/PostgREST integration passed',
            'wellness-thread-paging-probe',
            '"reply_count": TOTAL',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'core.thread(&parent)',
            '"reply_count": replies.len()',
            '"oldest_first"',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'Wellness thread-reply keyset paging',
            'not snapshot',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('backward composite created-at/id keyset pages', wiki)

    def test_room_threads_page_by_composite_published_id_keyset(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        screen = (ROOT / 'apps' / 'wellness' / 'lib' / 'community_screen.dart').read_text()
        widget = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'room_paging_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_room_paging_probe.rs').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0246-room-thread-keyset-paging.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for needle in (
            'order=pinned.desc,published_at.desc.nullslast,id.desc&limit={limit}',
            'push_room_key_filter(&mut path, published_at, id, pinned)',
            'room_thread_pages_use_a_full_pinned_published_id_keyset',
            'a_malformed_room_thread_cursor_is_refused_before_the_network',
        ):
            self.assertIn(needle, supabase)
        for needle in (
            'a_composite_room_before_cursor_includes_an_equal_timestamp_older_thread',
            'a_malformed_composite_room_before_cursor_is_rejected',
        ):
            self.assertIn(needle, api)
        self.assertIn("before: '$published|${last.id}|$pinned'", screen)
        self.assertIn('a room asks for its older page by the composite thread cursor', widget)
        for needle in (
            'room paging PostgreSQL/PostgREST integration passed',
            'wellness-room-paging-probe',
            'PUBLISHED = "2026-12-19T00:00:00Z"',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'core.threads(&space, None)?',
            '"distinct_count"',
            '"cursor_mode"',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'Wellness room-thread keyset paging',
            'timestamp-only semantics',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('published_at|id|pinned` cursor', wiki)

    def test_room_cursors_represent_pinned_and_null_ordering(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        widget = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_room_paging_probe.rs').read_text()
        pinned = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'pinned_room_paging_postgrest.py').read_text()
        held = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'held_room_paging_postgrest.py').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0248-room-cursor-ordering-completion.md').read_text()

        for needle in (
            'fn push_room_key_filter',
            'published_at.is.null',
            'pinned.lt.',
            'an_unpublished_room_thread_cursor_keeps_null_timestamp_ordering',
        ):
            self.assertIn(needle, supabase)
        for needle in (
            'a_pinned_room_page_boundary_keeps_overflowing_pins_visible',
            'an_unpublished_room_page_boundary_keeps_overflowing_rows_visible',
        ):
            self.assertIn(needle, api)
        for needle in (
            'a room keeps pinned overflow visible in its older-page cursor',
            'a room keeps unpublished overflow visible in its older-page cursor',
        ):
            self.assertIn(needle, widget)
        self.assertIn('if last.pinned { "true" } else { "false" }', probe)
        self.assertIn('pinned room paging PostgreSQL/PostgREST integration passed', pinned)
        self.assertIn('held room paging PostgreSQL/PostgREST integration passed', held)
        for needle in (
            'Wellness room cursor ordering completion',
            'pinned-overflow defect',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)

    def test_feed_pools_page_by_composite_published_id_keyset(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        api = (ROOT / 'core' / 'dutiva-core' / 'src' / 'api.rs').read_text()
        migration = (ROOT / 'backends' / 'wellness' / 'supabase' / 'migrations' / '20261224000000_feed_pool_composite_cursors.sql').read_text()
        screen = (ROOT / 'apps' / 'wellness' / 'lib' / 'feed_screen.dart').read_text()
        widget = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        harness = (ROOT / 'backends' / 'wellness' / 'supabase' / 'tests' / 'feed_paging_postgrest.py').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'wellness_feed_paging_probe.rs').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0247-feed-pool-keyset-paging.md').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        backend_doc = (ROOT / 'docs' / 'wiki' / 'Backend.md').read_text()

        for needle in (
            'fn pool_cursor_args(before: Option<&str>)',
            'args["p_before_id"] = json!(id);',
            'feed_pools_send_a_composite_published_id_cursor',
            'malformed_feed_pool_cursors_are_refused_before_the_network',
        ):
            self.assertIn(needle, supabase)
        for needle in (
            'a_composite_following_before_cursor_includes_an_equal_timestamp_older_post',
            'a_malformed_composite_following_before_cursor_is_rejected',
        ):
            self.assertIn(needle, api)
        for needle in (
            'p_before_id uuid default null',
            'p.published_at = p_before and p.id < p_before_id',
            'order by p.published_at desc, p.id desc',
            'drop function if exists public.following_pool(interval, int, timestamptz)',
        ):
            self.assertIn(needle, migration)
        self.assertIn("'$oldestAt|${oldest.id}'", screen)
        self.assertIn("core.followingBefores.last, '2026-11-10T09:00:00Z|c1'", widget)
        for needle in (
            'feed paging PostgreSQL/PostgREST integration passed',
            'legacy feed cursor compatibility: status 200',
            'wellness-feed-paging-probe',
            'following_pool_signature',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'core.following_feed_page("2026-12-20", None)?',
            '"distinct_count"',
            '"cursor_mode"',
        ):
            self.assertIn(needle, probe)
        for needle in (
            'Wellness feed-pool keyset paging',
            'timestamp-only semantics',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('published_at|id` cursor', core_doc)
        self.assertIn('following_pool(max_age, lim, p_before, p_before_id)', backend_doc)

    def test_sweep_scans_page_completely_by_keyset(self):
        sweep = (ROOT / 'backends' / 'ops' / 'supabase' / 'functions' / 'ops-sweep' / 'sweep.ts').read_text()
        scan_test = (ROOT / 'backends' / 'ops' / 'supabase' / 'functions' / 'ops-sweep' / 'scanPaging.test.ts').read_text()
        drafting = (ROOT / 'backends' / 'ops' / 'supabase' / 'functions' / 'ops-ai' / 'drafting.ts').read_text()
        drafting_test = (ROOT / 'backends' / 'ops' / 'supabase' / 'functions' / 'ops-ai' / 'draftingPaging.test.ts').read_text()
        fetchall = (ROOT / 'backends' / 'hr' / 'supabase' / 'functions' / 'record-score-snapshots' / 'fetchAll.ts').read_text()
        fetchall_test = (ROOT / 'backends' / 'hr' / 'supabase' / 'functions' / 'record-score-snapshots' / 'fetchAll.test.ts').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0249-sweep-scan-keyset-paging.md').read_text()

        for needle in (
            'export async function scan(',
            '.limit(PAGE)',
            'q = q.gt(' + "'id', after)",
            "'id, member_id, kind, dedupe_key'",
            "'id, organization_id, content_hash'",
            "'id, organization_id, name, company_id'",
        ):
            self.assertIn(needle, sweep)
        self.assertNotIn('.range(from, from + PAGE - 1)', sweep)
        for needle in (
            'a row deleted mid-scan does not hide the rows behind it',
            'a reminders scan paging past one thousand rows completes ok',
        ):
            self.assertIn(needle, scan_test)
        for needle in (
            '.limit(1000)',
            'read_failed:finance_commitments',
        ):
            self.assertIn(needle, drafting)
        self.assertNotIn('.range(from, from + 999)', drafting)
        self.assertIn('a commitment deleted mid-scan does not hide the rows behind it', drafting_test)
        for needle in (
            '.limit(PAGE)',
            'query = query.gt(' + "'id', after)",
        ):
            self.assertIn(needle, fetchall)
        self.assertNotIn('.range(from, from + PAGE - 1)', fetchall)
        for needle in (
            'a row deleted mid-scan does not hide the rows behind it',
            'a quiet table is read in full',
        ):
            self.assertIn(needle, fetchall_test)
        for needle in (
            'sweep scan keyset paging',
            '6/6 compile-valid product mutations',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)

    def test_realized_export_count_matrix_contracts(self):
        root = Path(__file__).resolve().parent.parent
        trades = (root / "core/dutiva-core/src/trades.rs").read_text()
        supabase = (root / "core/dutiva-core/src/supabase.rs").read_text()
        fixture = (
            root / "backends/invest/supabase/tests/realized_export_matrix_postgrest.py"
        ).read_text()
        doc = (root / "docs/validation/0250-invest-realized-export-count-matrix.md").read_text()
        self.assertIn("the_csv_carries_every_fill_across_the_count_matrix", trades)
        self.assertIn("0usize, 1, 500, 1000, 2001", trades)
        self.assertIn("realized_export_parse_carries_every_fill_across_the_count_matrix", supabase)
        self.assertIn("COUNTS = [0, 1, 500, 1000, 2001]", fixture)
        self.assertIn("disposable", fixture)
        self.assertIn("fill-count matrix", doc)
        self.assertIn("mutations", doc)
        self.assertIn("synthetic", doc.lower())

    def test_export_zone_override_contracts(self):
        root = Path(__file__).resolve().parent.parent
        trades = (root / "core/dutiva-core/src/trades.rs").read_text()
        facade = (root / "core/dutiva-core/src/invest_facade.rs").read_text()
        bridge = (root / "packages/dutiva_bridge/rust/src/api/invest.rs").read_text()
        uniffi = (root / "bindings/uniffi/src/lib.rs").read_text()
        screen = (root / "apps/invest/lib/trades_screen.dart").read_text()
        catalog = (root / "packages/dutiva_l10n/lib/src/invest/trades.dart").read_text()
        tests = (root / "apps/invest/test/trades_test.dart").read_text()
        doc = (root / "docs/validation/0251-invest-export-zone-override.md").read_text()
        self.assertIn("fn export_zone(zone: &str)", trades)
        self.assertIn("the_export_zone_override_chooses_the_calendar_year", trades)
        self.assertIn("an_unknown_export_zone_fails_closed_before_rows_are_read", trades)
        self.assertIn("pub fn realized_csv(&self, now: &str, zone: &str)", facade)
        self.assertIn("pub fn realized_csv(&self, now: String, zone: String)", bridge)
        self.assertIn("pub fn realized_csv(&self, now: String, zone: String)", uniffi)
        self.assertIn("gainsZoneInvalid", catalog)
        self.assertIn("gains-zone-field", screen)
        self.assertIn("America/Winnipeg", tests)
        self.assertIn("never stored", doc)
        self.assertIn("member override", doc)

    def test_press_pending_suggestions_page_completely_by_keyset(self):
        press = (ROOT / 'core' / 'dutiva-core' / 'src' / 'press.rs').read_text()
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'press_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'press' / 'supabase' / 'tests' / 'press_paging_postgrest.py').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0237-press-suggestion-keyset-paging.md').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()

        for needle in (
            'fn press_suggestion_rows(&self, session: &mut Session, org_id: &Uuid)',
            'order=created_at.desc,id.desc&limit=200',
            'push_backward_key_filter_on(',
            'a_limited_pending_suggestion_review_still_lists_every_pending_suggestion',
            'malformed_press_suggestion_paging_evidence_fails_closed',
            'duplicated_press_suggestion_paging_evidence_fails_closed',
        ):
            self.assertIn(needle, press)
        self.assertIn('feature = "press_workspace"', supabase)
        for needle in ('suggestion_rows', 'suggestion_target_present', 'press_suggestions()?'):
            self.assertIn(needle, probe)
        for needle in (
            'SUGGESTION_ROWS = 201',
            'press direct limited suggestions',
            '"suggestion_rows": SUGGESTION_ROWS',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'Press pending-suggestion keyset paging',
            'not snapshot isolation',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('backward composite created-at/id keyset pages', core_doc)
        self.assertIn('`created_at`/`id` keyset pages', sync_doc)

    def test_ops_and_sentinel_memberships_carry_agent_ceilings(self):
        ops = (ROOT / 'core' / 'dutiva-core' / 'src' / 'ops.rs').read_text()
        ops_work = (ROOT / 'core' / 'dutiva-core' / 'src' / 'ops_work.rs').read_text()
        sentinel = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel.rs').read_text()
        sentinel_tests = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel_tests.rs').read_text()
        ops_migration = (ROOT / 'backends' / 'ops' / 'supabase' / 'migrations' / '0018_membership_agent_ceiling.sql').read_text()
        sentinel_migration = (ROOT / 'backends' / 'sentinel' / 'supabase' / 'migrations' / '0071_membership_agent_ceiling.sql').read_text()
        ops_harness = (ROOT / 'backends' / 'ops' / 'supabase' / 'tests' / 'ops_paging_postgrest.py').read_text()
        sentinel_harness = (ROOT / 'backends' / 'sentinel' / 'supabase' / 'tests' / 'sentinel_membership_ceiling_postgrest.py').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0235-membership-agent-ceiling-completeness.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        self.assertNotIn('/rest/v1/organizations?select=id,agent_ceiling', ops)
        self.assertNotIn('/rest/v1/organizations?select=id,agent_ceiling', sentinel)
        self.assertIn('organization_ceilings_arrive_with_ops_memberships', ops_work)
        self.assertIn('organization_ceilings_arrive_with_sentinel_memberships', sentinel_tests)
        for needle in (
            'create or replace function ops_private.ops_memberships()',
            "'agent_ceiling', case when m.access_expires_at is not null",
            "coalesce(o.agent_ceiling, '{}'::jsonb)",
        ):
            self.assertIn(needle, ops_migration)
        for needle in (
            'create or replace function sentinel_private.sentinel_memberships()',
            "'agent_ceiling', coalesce(o.agent_ceiling, '{}'::jsonb)",
        ):
            self.assertIn(needle, sentinel_migration)
        for needle in (
            '"membership_rows": 1001',
            '"missing_ceilings": 0',
            'organization_reads != 0',
        ):
            self.assertIn(needle, ops_harness)
        for needle in (
            'PGRST_DB_MAX_ROWS={CAP}',
            'sentinel_live_membership_ceiling',
            'SENTINEL_LIVE_ORGANIZATION_DEPENDENT_READS',
        ):
            self.assertIn(needle, sentinel_harness)
        for needle in (
            'organization ceilings arrive with memberships',
            'synthetic and disposable',
            'not deploy a migration',
        ):
            self.assertIn(needle, validation)
        self.assertIn('`ops_memberships` carrying each organization ceiling', wiki)
        self.assertIn('`sentinel_memberships` carrying each organization ceiling', wiki)

    def test_sentinel_estate_reads_page_completely_by_id(self):
        sentinel = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel.rs').read_text()
        tests = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel_tests.rs').read_text()
        harness = (ROOT / 'backends' / 'sentinel' / 'supabase' / 'tests' / 'sentinel_estate_paging_postgrest.py').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0233-sentinel-estate-keyset-paging.md').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()

        for needle in (
            'order=id.asc&limit=500',
            '&id=gt.',
            'CoreError::Server("bad_pagination".into())',
            'Self::Suggestion => "&status=eq.pending"',
        ):
            self.assertIn(needle, sentinel)
        for needle in (
            'a_capped_sentinel_estate_read_still_lists_every_finding',
            'malformed_sentinel_estate_paging_evidence_fails_closed',
            'duplicated_sentinel_estate_paging_evidence_fails_closed',
            'page.truncate(limit.min(500))',
        ):
            self.assertIn(needle, tests)
        for needle in (
            'SENTINEL ESTATE PAGING POSTGREST PASSED',
            'sentinel_live_estate_paging',
            'PGRST_DB_MAX_ROWS=500',
            'capped_direct_rows',
        ):
            self.assertIn(needle, harness)
        for needle in (
            'Sentinel estate keyset paging',
            'not snapshot isolation',
            'synthetic and disposable',
        ):
            self.assertIn(needle, validation)
        self.assertIn('complete ascending id keyset pages', wiki)

    def test_conversation_pages_merge_continuously_by_message_id(self):
        merge = (ROOT / 'apps' / 'wellness' / 'lib' / 'conversation_merge.dart').read_text()
        mira = (ROOT / 'apps' / 'wellness' / 'lib' / 'mira.dart').read_text()
        notes = (ROOT / 'apps' / 'wellness' / 'lib' / 'notes_screen.dart').read_text()
        app_test = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        mira_test = (ROOT / 'apps' / 'wellness' / 'test' / 'mira_data_test.dart').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Wellness-App.md').read_text()
        overlap_validation = (ROOT / 'docs' / 'validation' / '0223-conversation-overlap-pagination.md').read_text()
        continuity_validation = (ROOT / 'docs' / 'validation' / '0224-conversation-page-continuity.md').read_text()

        for needle in (
            'List<T> mergeConversationLatest<T>',
            'final latestIds = latest.map(id).toSet();',
            'if (_compareRows(row, first, id, createdAt) < 0) retained.add(row);',
            'return [...retained, ...latest]..sort(',
        ):
            self.assertIn(needle, merge)
        self.assertIn('current: messages,', mira)
        self.assertIn('final fresh = <MiraMessage>[];', mira)
        self.assertIn('messages = [...fresh, ...messages];', mira)
        self.assertIn('current: _messages,', notes)
        self.assertIn('final fresh = <NoteMessage>[];', notes)
        self.assertIn('_messages = [...fresh, ..._messages];', notes)
        self.assertIn('for (final m in _messages)', notes)
        self.assertIn('a held earlier note page overlapping a refresh is shown once', app_test)
        self.assertIn('a note refresh does not drop the boundary newest pages move past', app_test)
        self.assertIn('a held earlier Mira page overlapping a refresh is shown once', mira_test)
        self.assertIn('a Mira refresh does not drop the boundary newest pages move past', mira_test)
        self.assertIn('a Mira refresh does not keep a row the newest page shows was taken back', mira_test)
        self.assertIn('fixed-size newest page moved', wiki)
        self.assertIn('overlap is shown once', wiki)
        for needle in (
            'conversation overlap pagination',
            'shown once',
            'not snapshot isolation',
            'synthetic in-memory fixtures',
        ):
            self.assertIn(needle, overlap_validation)
        for needle in (
            'conversation page continuity',
            'mergeConversationLatest',
            'not snapshot isolation',
            'synthetic in-memory fixtures',
        ):
            self.assertIn(needle, continuity_validation)

    def test_conversation_history_completion_tracks_open_history_continuity(self):
        mira = (ROOT / 'apps' / 'wellness' / 'lib' / 'mira.dart').read_text()
        notes = (ROOT / 'apps' / 'wellness' / 'lib' / 'notes_screen.dart').read_text()
        mira_test = (ROOT / 'apps' / 'wellness' / 'test' / 'mira_data_test.dart').read_text()
        app_test = (ROOT / 'apps' / 'wellness' / 'test' / 'app_test.dart').read_text()
        wiki = (ROOT / 'docs' / 'wiki' / 'Wellness-App.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0225-conversation-history-completion.md').read_text()

        for needle in (
            'void _showNewestPage(MiraPage page)',
            'final continuous = messages.isEmpty || page.messages.any((m) => visible.contains(m.id));',
            'if (!continuous) _historyComplete = false;',
            'if (!page.hasMore) _historyComplete = true;',
            'hasMore = !_historyComplete && page.hasMore;',
            'if (!page.hasMore || page.messages.isEmpty) _historyComplete = true;',
        ):
            self.assertIn(needle, mira)
        self.assertEqual(mira.count('_historyComplete = false;'), 4)
        for needle in (
            'final continuous = _messages.isEmpty || v.messages.any((m) => visible.contains(m.id));',
            'if (!continuous) _historyComplete = false;',
            'if (!v.hasMore) _historyComplete = true;',
            '_hasMore = !_historyComplete && v.hasMore;',
            'if (!page.hasMore || page.messages.isEmpty) _historyComplete = true;',
            '_hasMore = !_historyComplete && page.hasMore;',
        ):
            self.assertIn(needle, notes)
        self.assertIn('Mira pages earlier messages with a composite cursor', mira_test)
        self.assertIn('a Mira refresh after a page-sized jump does not hide older history', mira_test)
        self.assertIn('a note thread pages its earlier messages', app_test)
        self.assertIn('a note refresh after a page-sized jump does not hide older history', app_test)
        self.assertIn('continuity is not proven', wiki)
        for needle in (
            'conversation history completion',
            'property of the open history',
            'page-sized jump',
            'synthetic in-memory fixtures',
        ):
            self.assertIn(needle, validation)

    def test_keyset_logic_tree_cursors_quote_punctuation(self):
        supabase = (ROOT / 'core' / 'dutiva-core' / 'src' / 'supabase.rs').read_text()
        account = (ROOT / 'core' / 'dutiva-core' / 'src' / 'account.rs').read_text()
        row_harness = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'row_sync_postgrest.py').read_text()
        export_harness = (ROOT / 'backends' / 'invest' / 'supabase' / 'tests' / 'export_paging_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0217-keyset-logic-tree-encoding.md').read_text()

        for needle in (
            'fn logic_query_value(v: &str) -> String',
            'format!("%22{}%22", query_value(v))',
            'path.push_str(&logic_query_value(tie));',
            '%22B%2Fsource%2B%2C%2F%22',
        ):
            self.assertIn(needle, supabase)
        for needle in (
            'fn export_logic_query_value(value: &str) -> String',
            'format!("%22{}%22", export_query_value(value))',
            'export_logic_query_value(&key[0])',
            'source.gt.%22manual%2B%2C%2F%22',
        ):
            self.assertIn(needle, account)
        self.assertIn('mute_target = "ZZZTARGET+,/"', row_harness)
        self.assertIn("'2026-01-02T00:00:00Z', 'manual+,/'", export_harness)
        self.assertIn('"sync": "complete",', export_harness)
        self.assertIn('"target_present": isinstance(rows, list)', export_harness)
        self.assertIn('"punctuation_present": punctuation_key is not None', export_harness)
        self.assertIn('or direct[table]["target_present"]', export_harness)
        fact = 'unquoted punctuation becomes logic'
        self.assertIn(fact, core_doc)
        self.assertIn(fact, sync_doc)
        for needle in (
            'PGRST100',
            'uniform quoted single encoding',
            'sync: complete',
            'single-encoded comma',
        ):
            self.assertIn(needle, validation)


    def test_replacement_collection_shape_fails_closed(self):
        press = (ROOT / 'core' / 'dutiva-core' / 'src' / 'press.rs').read_text()
        ops = (ROOT / 'core' / 'dutiva-core' / 'src' / 'ops.rs').read_text()
        careers = (ROOT / 'core' / 'dutiva-core' / 'src' / 'careers.rs').read_text()
        hr = (ROOT / 'core' / 'dutiva-core' / 'src' / 'hr_work.rs').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0238-malformed-collection-shape-fail-closed.md').read_text()

        self.assertIn('let Some(page) = page.as_array() else {', press)
        self.assertIn('ok_or_else(|| CoreError::Server("bad_response".into()))?', press)
        self.assertIn('let Some(rows) = rows.as_array() else {', ops)
        self.assertIn('rows.as_array()\n            .cloned()\n            .ok_or_else', careers)
        self.assertIn('let Some(page) = page.as_array() else {', hr)
        for needle in (
            'The response itself must be an array',
            'malformed collection shape',
            'closed as `bad_response`',
        ):
            self.assertIn(needle, sync_doc)
        for needle in (
            '5/5 regressions pass',
            'intermediary-corrupted response evidence',
            'as_array().cloned().unwrap_or_default()',
        ):
            self.assertIn(needle, validation)


    def test_hr_law_updates_page_completely_by_keyset(self):
        hr = (ROOT / 'core' / 'dutiva-core' / 'src' / 'hr_work.rs').read_text()
        probe = (ROOT / 'core' / 'dutiva-core' / 'examples' / 'hr_paging_probe.rs').read_text()
        harness = (ROOT / 'backends' / 'hr' / 'supabase' / 'tests' / 'hr_careers_paging_postgrest.py').read_text()
        core_doc = (ROOT / 'docs' / 'wiki' / 'Core.md').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0239-hr-law-update-keyset-paging.md').read_text()

        self.assertIn('&order=id.asc&limit={SYNC_PAGE}', hr)
        self.assertIn('let paged = !matches!(kind, Kind::Organization);', hr)
        self.assertNotIn('Kind::Organization | Kind::LawUpdate', hr)
        for needle in (
            'a_limited_law_update_review_still_lists_every_change',
            'malformed_law_update_paging_evidence_fails_closed',
            'duplicated_law_update_paging_evidence_fails_closed',
        ):
            self.assertIn(needle, hr)
        for needle in ('law_rows', 'law_target_present', 'hr_law_updates("en")?'):
            self.assertIn(needle, probe)
        for needle in (
            'LAW_ROWS = 501',
            'LAW_EXPLICIT_CAP = 50',
            'insert into public.law_updates',
            'direct explicit law fixture',
        ):
            self.assertIn(needle, harness)
        self.assertIn('ascending id keyset pages before the replacement cache is written', core_doc)
        self.assertIn('watched-law change feed use the same ascending id keyset', sync_doc)
        for needle in ('50 of 51', 'law_rows:50', 'not snapshot isolation'):
            self.assertIn(needle, validation)


    def test_organization_membership_shape_fails_closed(self):
        hr = (ROOT / 'core' / 'dutiva-core' / 'src' / 'hr_work.rs').read_text()
        press = (ROOT / 'core' / 'dutiva-core' / 'src' / 'press.rs').read_text()
        ops = (ROOT / 'core' / 'dutiva-core' / 'src' / 'ops.rs').read_text()
        sentinel = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel.rs').read_text()
        sentinel_tests = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel_tests.rs').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0240-membership-shape-fail-closed.md').read_text()

        self.assertIn('if !rows.is_array() {', hr)
        for source in (press, ops, sentinel):
            self.assertIn('let Some(rows) = rows.as_array() else {', source)
            self.assertIn('return Err(CoreError::Server("bad_response".into()));', source)
        self.assertNotIn('rows.as_array().map_or_else(Vec::new, |rows| {', press)
        self.assertNotIn('rows.as_array().map_or_else(Vec::new, |rows| {', ops)
        self.assertNotIn('rows.as_array().map_or_else(Vec::new, |rows| {', sentinel)
        for needle in (
            'a_malformed_hr_membership_shape_fails_closed_without_replacing_local_rows',
            'a_malformed_press_membership_shape_fails_closed_without_replacing_local_rows',
            'a_malformed_ops_membership_shape_fails_closed_without_replacing_local_rows',
            'a_malformed_sentinel_membership_shape_fails_closed_without_replacing_local_rows',
        ):
            self.assertIn(needle, hr + press + ops + sentinel_tests)
        self.assertIn('malformed', sync_doc)
        self.assertIn('not equivalent evidence', sync_doc)
        self.assertIn('fails closed as', sync_doc)
        self.assertIn('before cached memberships', sync_doc)
        for needle in ('Four real public-core regressions failed', 'A conforming empty array still means'):
            self.assertIn(needle, validation)


    def test_ops_team_shape_fails_closed(self):
        ops = (ROOT / 'core' / 'dutiva-core' / 'src' / 'ops.rs').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0241-ops-team-shape-fail-closed.md').read_text()

        self.assertIn('let Some(rows) = rows.as_array() else {', ops)
        self.assertIn('a_malformed_ops_team_shape_fails_closed_without_replacing_local_rows', ops)
        self.assertNotIn('.as_array()\n            .into_iter()\n            .flatten()', ops)
        self.assertIn('team RPC', sync_doc)
        self.assertIn('team state', sync_doc)
        self.assertIn('malformed', validation)
        self.assertIn('team response', validation)
        self.assertIn('cached member list', validation)


    def test_organization_membership_rows_fail_closed(self):
        hr = (ROOT / 'core' / 'dutiva-core' / 'src' / 'hr_work.rs').read_text()
        press = (ROOT / 'core' / 'dutiva-core' / 'src' / 'press.rs').read_text()
        ops = (ROOT / 'core' / 'dutiva-core' / 'src' / 'ops.rs').read_text()
        sentinel = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel.rs').read_text()
        sentinel_tests = (ROOT / 'core' / 'dutiva-core' / 'src' / 'sentinel_tests.rs').read_text()
        sync_doc = (ROOT / 'docs' / 'wiki' / 'Sync.md').read_text()
        validation = (ROOT / 'docs' / 'validation' / '0242-membership-row-shape-fail-closed.md').read_text()

        self.assertIn('fn parse_memberships(rows: &Value) -> Result<Vec<HrMembership>>', hr)
        self.assertIn('map_err(|_| CoreError::Server("bad_response".into()))?;', hr)
        self.assertNotIn('serde_json::from_value(rows.clone()).unwrap_or_default()', hr)
        for source in (press, ops, sentinel):
            self.assertIn('let mut memberships = Vec::new();', source)
            self.assertIn('required("organization_id")?', source)
        self.assertIn('Some(Value::Bool(value)) => *value,', press)
        self.assertIn('Some(Value::Bool(value)) => Ok(*value),', ops)
        self.assertIn('Some(Value::Null | Value::String(_))', ops + sentinel)
        self.assertIn('Some(Value::Object(_))', press + ops + sentinel)
        self.assertIn('for key in [', ops)
        for needle in ('"member_id"', '"user_id"', '"display_name"', '"joined_at"'):
            self.assertIn(needle, ops)
        for needle in (
            'a_malformed_hr_membership_row_fails_closed_without_replacing_local_rows',
            'a_malformed_press_membership_row_fails_closed_without_replacing_local_rows',
            'a_malformed_ops_membership_row_fails_closed_without_replacing_local_rows',
            'a_malformed_ops_team_row_fails_closed_without_replacing_local_rows',
            'a_malformed_sentinel_membership_row_fails_closed_without_replacing_local_rows',
        ):
            self.assertIn(needle, hr + press + ops + sentinel_tests)
        self.assertIn('malformed rows fail closed', sync_doc)
        self.assertIn('the organization, member, role and module fields their contracts require', sync_doc)
        self.assertIn('5/5 valid real public-core reproductions', validation)
        self.assertIn('unknown-role forward compatibility', validation)

    def test_invest_migration_numeric_prefixes_are_unique(self):
        migrations = ROOT / 'backends' / 'invest' / 'supabase' / 'migrations'
        prefixes = [path.name[:4] for path in migrations.glob('*.sql')]
        self.assertEqual(len(prefixes), len(set(prefixes)))
        self.assertIn('0052_expectation_snapshots.sql', {path.name for path in migrations.glob('*.sql')})
        self.assertIn('0055_realized_export_snapshot.sql', {path.name for path in migrations.glob('*.sql')})
        self.assertIn('0074_invest_market_news_latest_rpc.sql', {path.name for path in migrations.glob('*.sql')})

    def test_dependency_security_gate_cannot_be_skipped(self):
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        self.assertNotIn('skipped: cargo deny', gates)
        self.assertIn('if ! command -v cargo-deny >/dev/null; then', gates)
        self.assertIn('missing: cargo-deny (cargo install --locked cargo-deny)', gates)
        self.assertIn('run cargo deny --workspace check advisories bans sources', gates)

    def test_local_full_gates_execute_browser_vault_contracts(self):
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        shared = (ROOT / 'tool' / 'gates_browser_shared.sh').read_text()
        agents = (ROOT / 'AGENTS.md').read_text()
        self.assertIn('run bash tool/gates_browser_shared.sh', gates)
        self.assertIn('run env CHROME_BIN="$chrome" python3 apps/invest/test/browser_vault.py', shared)
        self.assertIn('run python3 apps/invest/test/browser_vault_matrix.py', shared)
        for command in (
            'python3 apps/invest/test/browser_vault.py',
            'python3 apps/invest/test/browser_vault_matrix.py',
            'bash tool/linux_native_runtime.sh',
        ):
            self.assertIn(command, agents)
        self.assertLess(
            gates.index('if ! $quick; then'),
            gates.index('run bash tool/gates_browser_shared.sh'),
        )
        self.assertIn('run bash tool/linux_native_runtime.sh', gates)

    def test_shared_runner_browser_vault_contract_inputs(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        self.assertEqual(ci.count('browser-vault:'), 1)
        browser = ci_job(ci, 'browser-vault')
        self.assertIsNotNone(browser)
        self.assertIn('image: mcr.microsoft.com/playwright/python:v1.66.1-noble', browser)
        self.assertIn('- packages/dutiva_web/lib/src/web_vault_common.dart\n', browser)
        self.assertIn('- packages/dutiva_web/lib/src/web_vault_web.dart\n', browser)
        self.assertIn('- python3 apps/invest/test/browser_vault.py\n', browser)
        self.assertIn('- python3 apps/invest/test/browser_vault_matrix.py\n', browser)
        self.assertIn('- python3 tool/test_cross_product_browser_isolation.py\n', browser)

    def test_shared_runner_jobs_execute_own_transport_contracts(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        self.assertEqual(ci.count('browser-own-transport:'), 1)
        browser = ci_job(ci, 'browser-own-transport')
        self.assertIsNotNone(browser)
        self.assertIn('image: mcr.microsoft.com/playwright/python:v1.66.1-noble', browser)
        self.assertIn('- core/dutiva-core/src/own_transport_worker.js\n', browser)
        self.assertIn('- tool/test_own_transport_browser.py\n', browser)
        self.assertIn('- python3 tool/test_own_transport_browser.py --browser chromium\n', browser)
        self.assertIn('- python3 tool/test_own_transport_browser.py --browser webkit\n', browser)
        self.assertIn('- python3 tool/test_own_transport_browser.py --browser firefox\n', browser)

        self.assertEqual(ci.count('own-transport-node:'), 1)
        node = ci_job(ci, 'own-transport-node')
        self.assertIsNotNone(node)
        self.assertIn('image: node:22.16.0', node)
        self.assertIn('- core/dutiva-core/src/own_transport_worker.js\n', node)
        self.assertIn('- tool/test_own_transport_lifecycle.mjs\n', node)
        self.assertIn('- node --test tool/test_own_transport_lifecycle.mjs\n', node)

    def test_local_gates_execute_every_backend_static_contract(self):
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        for contract in BACKEND_CONTRACTS:
            self.assertIn(f'run python3 {contract}', gates)


if __name__ == '__main__':
    unittest.main()
