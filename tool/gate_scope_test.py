#!/usr/bin/env python3
"""Unit regressions for conservative product-gate scoping."""

import os
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import gate_scope


class GateScopeTest(unittest.TestCase):
    def test_member_scope_isolates_sibling_apps(self):
        affected, _ = gate_scope.affects_member('apps/invest', ['apps/wellness/lib/app.dart'])
        self.assertFalse(affected)
        affected, _ = gate_scope.affects_member('apps/wellness', ['apps/wellness/lib/app.dart'])
        self.assertTrue(affected)

    def test_member_scope_follows_reverse_package_dependencies(self):
        affected, reason = gate_scope.affects_member('apps/invest', ['packages/dutiva_design/lib/tokens.dart'])
        self.assertTrue(affected, reason)
        affected, _ = gate_scope.affects_member('packages/dutiva_design', ['apps/invest/lib/app.dart'])
        self.assertFalse(affected)

    def test_browser_scope_isolates_product_apps(self):
        files = ['apps/wellness/lib/app.dart']
        self.assertTrue(gate_scope.affects_browser('wellness', files)[0])
        self.assertFalse(gate_scope.affects_browser('invest', files)[0])

    def test_browser_scope_shares_core_and_dependent_package_inputs(self):
        for product in gate_scope.PRODUCTS:
            self.assertTrue(gate_scope.affects_browser(product, ['core/dutiva-core/src/store.rs'])[0], product)
            self.assertTrue(gate_scope.affects_browser(product, ['packages/dutiva_web/lib/src/web_vault_common.dart'])[0], product)
        self.assertTrue(gate_scope.affects_browser('wellness', ['packages/dutiva_mira/lib/mira.dart'])[0])
        self.assertFalse(gate_scope.affects_browser('invest', ['packages/dutiva_mira/lib/mira.dart'])[0])

    def test_browser_scope_maps_product_bridge_files(self):
        files = ['packages/dutiva_bridge/lib/src/rust_invest/api/core.dart', 'packages/dutiva_bridge/rust/src/frb_generated_invest.rs']
        self.assertTrue(gate_scope.affects_browser('invest', files)[0])
        self.assertFalse(gate_scope.affects_browser('wellness', files)[0])
        self.assertTrue(gate_scope.affects_browser('wellness', ['packages/dutiva_bridge/rust/src/frb_generated.rs'])[0])

    def test_linux_scope_stays_separate_from_browser_recovery_inputs(self):
        self.assertTrue(gate_scope.affects_linux('wellness', ['apps/wellness/lib/app.dart'])[0])
        self.assertFalse(gate_scope.affects_linux('invest', ['apps/wellness/lib/app.dart'])[0])
        self.assertTrue(gate_scope.affects_linux('invest', ['tool/linux_native_runtime.sh'])[0])
        self.assertFalse(gate_scope.affects_linux('invest', ['tool/cross_product_browser_recovery_matrix.sh'])[0])
        self.assertTrue(gate_scope.affects_linux('wellness', ['packages/dutiva_mira/lib/mira.dart'])[0])
        self.assertFalse(gate_scope.affects_linux('invest', ['packages/dutiva_mira/lib/mira.dart'])[0])

    def test_backend_scope_isolates_product_sources(self):
        files = ['backends/invest/supabase/functions/invest-ai/index.ts']
        self.assertTrue(gate_scope.affects_backend('invest', files)[0])
        self.assertFalse(gate_scope.affects_backend('wellness', files)[0])

    def test_backend_scope_maps_the_shared_vitest_harness_to_its_products(self):
        files = ['tool/hr-vitest/vite.config.invest.ts']
        self.assertTrue(gate_scope.affects_backend('invest', files)[0])
        self.assertTrue(gate_scope.affects_backend('hr', files)[0])
        self.assertFalse(gate_scope.affects_backend('wellness', files)[0])

    def test_backend_scope_shares_generic_validation_inputs(self):
        files = ['tool/backend-deno-imports.json']
        for product in gate_scope.PRODUCTS:
            self.assertTrue(gate_scope.affects_backend(product, files)[0], product)

    def test_rust_scope_isolates_flutter_app_sources(self):
        self.assertFalse(gate_scope.affects_rust(['apps/invest/lib/app.dart'])[0])
        self.assertTrue(gate_scope.affects_rust(['core/dutiva-core/src/lib.rs'])[0])
        self.assertTrue(gate_scope.affects_rust(['packages/dutiva_bridge/rust/Cargo.toml'])[0])
        self.assertTrue(gate_scope.affects_rust(['tool/gen_crisis.dart'])[0])
        self.assertTrue(gate_scope.affects_rust(['tool/run_scoped.sh'])[0])
        self.assertTrue(gate_scope.affects_rust_product('invest', ['tool/run_scoped.sh'])[0])


    def test_rust_product_scope_isolates_product_bridge_inputs(self):
        files = ['packages/dutiva_bridge/rust/src/api/invest.rs']
        self.assertTrue(gate_scope.affects_rust_product('shared', files)[0])
        self.assertTrue(gate_scope.affects_rust_product('invest', files)[0])
        self.assertFalse(gate_scope.affects_rust_product('wellness', files)[0])

    def test_rust_product_scope_conservatively_shares_core_inputs(self):
        files = ['core/dutiva-core/src/store.rs']
        for shard in ('shared',) + gate_scope.RUST_PRODUCTS:
            self.assertTrue(gate_scope.affects_rust_product(shard, files)[0], shard)

    def test_rust_product_scope_maps_economie_without_creating_app_gates(self):
        files = ['packages/dutiva_bridge/rust/src/api/economie.rs']
        self.assertTrue(gate_scope.affects_rust_product('economie', files)[0])
        self.assertFalse(gate_scope.affects_rust_product('invest', files)[0])
        self.assertFalse(gate_scope.affects_browser('invest', files)[0])

    def test_rust_product_scope_maps_product_generated_and_voice_files(self):
        invest_files = ['packages/dutiva_bridge/rust/src/frb_generated_invest.rs']
        wellness_files = ['packages/dutiva_bridge/rust/src/api/wellness_voice.rs']
        binding_files = ['bindings/uniffi/kotlin-invest/ca/dutiva/core/dutiva_uniffi.kt']
        for files in (invest_files, binding_files):
            self.assertTrue(gate_scope.affects_rust_product('invest', files)[0])
            self.assertFalse(gate_scope.affects_rust_product('wellness', files)[0])
        self.assertTrue(gate_scope.affects_rust_product('wellness', wellness_files)[0])
        self.assertFalse(gate_scope.affects_rust_product('invest', wellness_files)[0])


    def test_tag_pipeline_scope_input_fails_open(self):
        old = os.environ.get('CI_COMMIT_TAG')
        os.environ['CI_COMMIT_TAG'] = 'v-test'
        try:
            self.assertIsNone(gate_scope.changed_files())
        finally:
            if old is None:
                os.environ.pop('CI_COMMIT_TAG', None)
            else:
                os.environ['CI_COMMIT_TAG'] = old


    def test_non_incremental_pipeline_sources_fail_open(self):
        old_source = os.environ.get('CI_PIPELINE_SOURCE')
        old_tag = os.environ.pop('CI_COMMIT_TAG', None)
        os.environ['CI_PIPELINE_SOURCE'] = 'web'
        try:
            self.assertIsNone(gate_scope.changed_files())
        finally:
            if old_source is None:
                os.environ.pop('CI_PIPELINE_SOURCE', None)
            else:
                os.environ['CI_PIPELINE_SOURCE'] = old_source
            if old_tag is not None:
                os.environ['CI_COMMIT_TAG'] = old_tag

    def test_scope_machine_inputs_fail_open_everywhere(self):
        for path in ('tool/gate_scope.py', 'tool/run_scoped.sh'):
            self.assertTrue(gate_scope.affects_member('apps/invest', [path])[0], path)
            self.assertTrue(gate_scope.affects_browser('invest', [path])[0], path)
            self.assertTrue(gate_scope.affects_backend('invest', [path])[0], path)


if __name__ == '__main__':
    unittest.main(verbosity=2)
