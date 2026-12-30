# Validation evidence index

**Status:** generated evidence index. Regenerate with
`python3 tool/gen_validation_index.py` after adding, renaming or deleting
validation files. The index is navigation, not proof; the linked record is
the evidence. [`register.json`](register.json) is the machine-readable form
of the same metadata.

## How to read evidence

- Evidence is scoped to its date, commit, environment and input data.
- Local, disposable, synthetic or preview evidence is not production proof.
- A passing historical record does not prove the current tree still passes.
- Metadata marked `inferred` in `register.json` is a navigation signal
  extracted from the record's opening text, not independently verified
  evidence. An explicit `evidence-metadata` block in the record overrides it.
- `adr-final-acceptance.md` is a dated ADR-0001–0036 acceptance snapshot,
  not a live index of every later ADR.
- Production deployment records are operational evidence for the deployment
  they name, not standing permission to repeat the operation.

## Canonical entry points

- [ADR final acceptance snapshot](adr-final-acceptance.md) — ADR-0001–0036 acceptance matrix, frozen to its stated evidence.
- [Backend cutover verification](backend-cutover-verification.md) — production backend/web cutover and rollback evidence.
- [Backend no-CI verification](backend-no-ci-verification.md) — local runner-independent backend gate evidence.
- [Surgical site deployment](site-deploy-2026-12-23.md) — 2026-12-23 production deployment record.

## Metadata coverage

- 23 of 303 records carry explicit `evidence-metadata` blocks.
- Older records remain indexed with inferred date/product/environment signals so
  they are machine-discoverable without pretending the inference is proof.

## All validation records

| Record | Title | Kind | Date | Environment | Result | Products |
|---|---|---|---|---|---|---|
| [0001-native-platform-spike.md](0001-native-platform-spike.md) | Validation: ADR-0001 native-platform spike and implementation evidence | focused validation | 2026-11-09 | unspecified | see-record | invest |
| [0001-platform-decision-history.md](0001-platform-decision-history.md) | Historical decision record: ADR-0001 | focused validation | 2026-12-06 | unspecified | see-record | hr, careers, invest, wellness, press, ops, sentinel, library |
| [0004-voice-history.md](0004-voice-history.md) | Historical decision and validation record: ADR-0004 | focused validation | 2026-11-21 | unspecified | see-record | wellness |
| [0008-browser-own-transport.md](0008-browser-own-transport.md) | Browser own-endpoint transport validation | focused validation | — | synthetic | see-record | — |
| [0009-ai-gateway-request-limits.md](0009-ai-gateway-request-limits.md) | AI gateway request-body limits — 2026-12-16 | focused validation | 2026-12-16 | synthetic | see-record | invest |
| [0010-sentinel-edge-request-limits.md](0010-sentinel-edge-request-limits.md) | Sentinel edge request-body limits — 2026-12-16 | focused validation | 2026-12-16 | synthetic | see-record | sentinel |
| [0011-press-ops-edge-request-limits.md](0011-press-ops-edge-request-limits.md) | Press/Ops edge request-body limits — 2026-12-16 | focused validation | 2026-12-16 | synthetic | see-record | press, ops |
| [0012-wellness-edge-request-limits.md](0012-wellness-edge-request-limits.md) | Wellness edge request-body limits — 2026-12-16 | focused validation | 2026-12-16 | unspecified | see-record | wellness |
| [0013-hr-json-request-limits.md](0013-hr-json-request-limits.md) | HR/Careers and Sentinel-probe JSON request limits — 2026-12-16 | focused validation | 2026-12-16 | unspecified | see-record | hr, careers, sentinel |
| [0014-raw-webhook-request-limits.md](0014-raw-webhook-request-limits.md) | Raw webhook/request body limits | focused validation | 2026-12-16 | unspecified | see-record | hr, invest |
| [0015-org-assistant-upstream-limits.md](0015-org-assistant-upstream-limits.md) | Organization-assistant upstream response limits | focused validation | 2026-12-16 | unspecified | see-record | press, ops, sentinel |
| [0016-hr-upstream-response-limits.md](0016-hr-upstream-response-limits.md) | HR model-upstream response limits | focused validation | 2026-12-16 | unspecified | see-record | hr |
| [0017-wellness-invest-upstream-response-limits.md](0017-wellness-invest-upstream-response-limits.md) | Wellness and Invest model-upstream response limits | focused validation | 2026-12-16 | unspecified | see-record | invest, wellness |
| [0018-assistant-history.md](0018-assistant-history.md) | Historical decision and implementation record: ADR-0018 | focused validation | 2026-11-22 | unspecified | see-record | invest, wellness |
| [0019-live-web-response-limits.md](0019-live-web-response-limits.md) | Live-web response limits | focused validation | 2026-12-16 | unspecified | see-record | hr, wellness, press |
| [0020-invest-market-web-response-limits.md](0020-invest-market-web-response-limits.md) | Invest market and web response limits | focused validation | 2026-12-16 | synthetic | see-record | invest |
| [0021-sentinel-source-response-limits.md](0021-sentinel-source-response-limits.md) | Sentinel source response limits | focused validation | 2026-12-16 | synthetic | see-record | sentinel |
| [0022-hr-public-upstream-response-limits.md](0022-hr-public-upstream-response-limits.md) | HR public upstream response limits | focused validation | 2026-12-16 | synthetic | see-record | hr |
| [0023-fixed-provider-response-limits.md](0023-fixed-provider-response-limits.md) | Validation 0023 — fixed-provider upstream response limits | focused validation | — | unspecified | see-record | hr, wellness, press |
| [0024-upstream-timeout-boundaries.md](0024-upstream-timeout-boundaries.md) | Validation 0024 — fixed-provider upstream timeout boundaries | focused validation | — | unspecified | see-record | hr, invest, wellness |
| [0025-law-redirect-and-speech-stream-boundaries.md](0025-law-redirect-and-speech-stream-boundaries.md) | Validation 0025 — law redirect and generated-speech stream boundaries | focused validation | — | unspecified | passed | — |
| [0026-web-push-endpoint-boundary.md](0026-web-push-endpoint-boundary.md) | Validation 0026 — web-push endpoint network boundary | focused validation | — | unspecified | see-record | wellness |
| [0027-sql-harness-and-realized-export.md](0027-sql-harness-and-realized-export.md) | Validation 0027 — SQL harness version and realized-export boundaries | focused validation | — | disposable | see-record | invest |
| [0028-library-validation.md](0028-library-validation.md) | Library implementation and playback validation | focused validation | 2026-11-24 | unspecified | see-record | library |
| [0029-shelf-validation.md](0029-shelf-validation.md) | Shelf compression and reconstruction validation | focused validation | 2026-11-24 | unspecified | see-record | library |
| [0030-bedrock-stream-response-limits.md](0030-bedrock-stream-response-limits.md) | Validation 0030 — Bedrock stream response limits | focused validation | — | unspecified | see-record | invest, wellness |
| [0031-product-core-migration.md](0031-product-core-migration.md) | Validation and migration history: ADR-0031 | focused validation | 2026-12-03 | unspecified | see-record | wellness, press, library |
| [0032-eval-response-limits.md](0032-eval-response-limits.md) | Validation 0032 — assistant eval response limits | focused validation | — | unspecified | see-record | press, ops |
| [0033-backfill-response-limits.md](0033-backfill-response-limits.md) | Validation 0033 — Invest alert-backfill transport limits | focused validation | — | synthetic | see-record | invest |
| [0034-autonomy-history.md](0034-autonomy-history.md) | Historical decision and implementation record: ADR-0034 | focused validation | 2026-12-03 | unspecified | see-record | hr, careers, invest, wellness, press, ops, sentinel, library |
| [0034-browser-vault-quota.md](0034-browser-vault-quota.md) | Validation 0034 — browser-vault quota failure | focused validation | — | unspecified | see-record | invest |
| [0035-browser-vault-matrix.md](0035-browser-vault-matrix.md) | Validation 0035 — browser-vault compatibility matrix smoke | focused validation | — | synthetic | see-record | invest |
| [0035-identity-rehearsal-validation.md](0035-identity-rehearsal-validation.md) | Identity provider rehearsal evidence | focused validation | 2026-12-05 | synthetic | passed | invest, wellness |
| [0036-advisor-recovery-authority.md](0036-advisor-recovery-authority.md) | Validation 0036 — Advisor recovery authority recheck | focused validation | — | unspecified | see-record | hr |
| [0037-sentinel-integration-handoff.md](0037-sentinel-integration-handoff.md) | ADR-0037 integration handoff — managed protection | focused validation | 2026-12-14 | unspecified | passed | sentinel |
| [0037-sentinel-management-foundation.md](0037-sentinel-management-foundation.md) | Sentinel managed protection: engineering foundation | focused validation | — | unspecified | see-record | sentinel |
| [0038-advisor-grouped-external-recovery.md](0038-advisor-grouped-external-recovery.md) | Validation 0038 — Advisor grouped external-effect recovery | focused validation | — | unspecified | see-record | hr |
| [0039-agent-uncertain-application.md](0039-agent-uncertain-application.md) | Validation 0039 — Uncertain agent application must not be hidden | focused validation | — | unspecified | passed | hr |
| [0040-advisor-execution-in-progress.md](0040-advisor-execution-in-progress.md) | Validation 0040 — Advisor execution-in-progress classification | focused validation | — | local | passed | hr |
| [0041-advisor-proposal-races.md](0041-advisor-proposal-races.md) | Validation 0041 — Advisor proposal race execution evidence | focused validation | — | unspecified | passed | hr |
| [0042-ops-execution-in-progress.md](0042-ops-execution-in-progress.md) | Validation 0042 — Ops Helm execution-in-progress classification | focused validation | — | unspecified | passed | ops |
| [0043-attachment-scanner-url.md](0043-attachment-scanner-url.md) | Validation 0043 — support attachment scanner endpoint URL | focused validation | — | unspecified | see-record | — |
| [0044-mira-web-endpoint-urls.md](0044-mira-web-endpoint-urls.md) | Validation 0044 — Mira web search/fetch endpoint URLs | focused validation | — | synthetic | passed | wellness |
| [0045-provider-chain-endpoints.md](0045-provider-chain-endpoints.md) | Validation 0045 — Wellness provider-chain endpoint URLs | focused validation | — | synthetic | passed | wellness |
| [0046-invest-provider-endpoints.md](0046-invest-provider-endpoints.md) | Validation 0046 — Invest provider endpoint URLs | focused validation | — | synthetic | passed | invest, wellness |
| [0047-shared-model-provider-endpoints.md](0047-shared-model-provider-endpoints.md) | Validation 0047 — Press/Ops/Sentinel/HR model provider endpoint URLs | focused validation | — | synthetic | passed | hr, press, ops, sentinel |
| [0048-endpoint-authority-shape.md](0048-endpoint-authority-shape.md) | Validation 0048 — canonical endpoint URL authorities | focused validation | — | unspecified | passed | hr, invest, wellness, press, ops, sentinel |
| [0049-library-schema.md](0049-library-schema.md) | Validation 0049 — Library hosted-storage schema foundation | focused validation | — | unspecified | see-record | library |
| [0050-library-storage.md](0050-library-storage.md) | Validation 0050: Library ciphertext object sessions | focused validation | 2026-12-17 | disposable | passed | library |
| [0051-library-sync.md](0051-library-sync.md) | Validation 0051: Library ciphertext sync admission and feed | focused validation | 2026-12-17 | disposable | passed | library |
| [0052-library-local-end-to-end.md](0052-library-local-end-to-end.md) | Validation 0052: Library local end-to-end ciphertext sync | focused validation | 2026-12-17 | local | passed | library |
| [0053-library-export-erasure.md](0053-library-export-erasure.md) | Validation 0053: Library ciphertext export and account-data erasure | focused validation | 2026-12-17 | disposable | passed | library |
| [0054-library-lifecycle-sweep.md](0054-library-lifecycle-sweep.md) | Validation 0054: Library ciphertext-object lifecycle sweep | focused validation | 2026-12-17 | unspecified | see-record | library |
| [0055-library-recovery-envelope.md](0055-library-recovery-envelope.md) | Validation 0055: Library wrapped recovery-envelope writes | focused validation | 2026-12-17 | unspecified | see-record | library |
| [0056-library-cors-founder-actions.md](0056-library-cors-founder-actions.md) | Validation 0056: Library browser CORS and founder-action runbook | focused validation | 2026-12-17 | unspecified | see-record | library |
| [0057-library-sweep-scheduler.md](0057-library-sweep-scheduler.md) | Validation 0057: Library lifecycle-sweep database scheduler | focused validation | 2026-12-17 | unspecified | see-record | library |
| [0058-library-recompaction.md](0058-library-recompaction.md) | Validation 0058: Library hosted recompaction object generations | focused validation | 2026-12-17 | local | see-record | library |
| [0059-library-hosted-sign-in.md](0059-library-hosted-sign-in.md) | Validation 0059: Library hosted sign-in foundation | focused validation | 2026-12-17 | unspecified | see-record | library |
| [0060-library-hosted-device-registration.md](0060-library-hosted-device-registration.md) | Validation 0060: Library hosted device registration | focused validation | 2026-12-17 | unspecified | see-record | library |
| [0061-library-hosted-device-inventory.md](0061-library-hosted-device-inventory.md) | Validation 0061: Library hosted device inventory | focused validation | 2026-12-17 | unspecified | see-record | library |
| [0062-library-hosted-collection-sync.md](0062-library-hosted-collection-sync.md) | Validation 0062: Library hosted collection sync | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0063-library-hosted-object-upload.md](0063-library-hosted-object-upload.md) | Validation 0063: Library hosted object upload | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0064-library-item-chunk-generations.md](0064-library-item-chunk-generations.md) | Validation 0064: Library item chunk generations | focused validation | 2026-12-18 | disposable | see-record | library |
| [0065-library-hosted-object-download.md](0065-library-hosted-object-download.md) | Validation 0065: Library hosted object download | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0066-library-hosted-cache-repair.md](0066-library-hosted-cache-repair.md) | Validation 0066: Library hosted cache repair | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0067-library-hosted-sync-pass.md](0067-library-hosted-sync-pass.md) | Validation 0067: Library hosted sync pass | focused validation | 2026-12-18 | unspecified | passed | library |
| [0068-library-hosted-item-state.md](0068-library-hosted-item-state.md) | Validation 0068: Library hosted item state foundation | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0069-library-hosted-item-sync.md](0069-library-hosted-item-sync.md) | Validation 0069: Library hosted item metadata sync | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0070-library-committed-upload-lifecycle.md](0070-library-committed-upload-lifecycle.md) | Validation 0070: Library committed-upload object lifecycle | focused validation | 2026-12-18 | disposable | see-record | library |
| [0071-library-object-cleanup-orchestration.md](0071-library-object-cleanup-orchestration.md) | Validation 0071: Library hosted object-cleanup orchestration | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0072-library-replacement-object-cleanup.md](0072-library-replacement-object-cleanup.md) | Validation 0072: Library replacement object cleanup | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0073-library-hosted-recompaction-client.md](0073-library-hosted-recompaction-client.md) | Validation 0073: Library hosted recompaction client | focused validation | 2026-12-18 | disposable | see-record | library |
| [0074-library-hosted-activation-ui.md](0074-library-hosted-activation-ui.md) | Validation 0074: Library hosted activation UI | focused validation | 2026-12-18 | disposable | see-record | library |
| [0075-library-hosted-device-inventory-ui.md](0075-library-hosted-device-inventory-ui.md) | Validation 0075: Library hosted device inventory and activation key guard | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0076-library-hosted-safe-sign-out.md](0076-library-hosted-safe-sign-out.md) | Validation 0076: Library hosted safe sign-out | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0077-library-hosted-key-adoption.md](0077-library-hosted-key-adoption.md) | Validation 0077: Library hosted second-device key adoption | focused validation | 2026-12-18 | local | see-record | library |
| [0078-dependency-security-gate.md](0078-dependency-security-gate.md) | Validation 0078: dependency-security gate | focused validation | 2026-12-18 | unspecified | passed | — |
| [0079-snapshot-test-temp-hygiene.md](0079-snapshot-test-temp-hygiene.md) | Validation 0079: Snapshot test temporary-file hygiene | focused validation | 2026-12-18 | unspecified | passed | invest |
| [0080-library-hosted-two-device-transfer.md](0080-library-hosted-two-device-transfer.md) | Validation 0080: Library hosted two-device transfer in the browser | focused validation | 2026-12-18 | disposable | see-record | library |
| [0081-library-device-rename.md](0081-library-device-rename.md) | Validation 0081: Library hosted device rename | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0082-library-independent-item-sync.md](0082-library-independent-item-sync.md) | Validation 0082: Library independent hosted item sync | focused validation | 2026-12-18 | synthetic | see-record | library |
| [0083-library-large-upload-metered.md](0083-library-large-upload-metered.md) | Validation 0083: Library large uploads on metered networks | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0084-library-auth-erasure.md](0084-library-auth-erasure.md) | Validation 0084: Library Auth-user erasure | focused validation | 2026-12-18 | unspecified | see-record | library |
| [0085-library-self-serve-erasure.md](0085-library-self-serve-erasure.md) | Validation 0085: Library self-serve hosted erasure | focused validation | 2026-12-19 | unspecified | see-record | library |
| [0086-library-pending-erasure.md](0086-library-pending-erasure.md) | Validation 0086: Library erasure from pending device activation | focused validation | 2026-12-19 | unspecified | see-record | library |
| [0087-library-device-revocation.md](0087-library-device-revocation.md) | Validation 0087: Library hosted device revocation | focused validation | 2026-12-19 | unspecified | see-record | library |
| [0088-library-revoked-device-recovery.md](0088-library-revoked-device-recovery.md) | Validation 0088: Library revoked-device recovery | focused validation | 2026-12-19 | local | see-record | library |
| [0089-invest-realized-export-boundaries.md](0089-invest-realized-export-boundaries.md) | Validation 0089: Invest realized-export boundaries | focused validation | 2026-12-19 | disposable | see-record | invest |
| [0090-library-pulled-upload-completion.md](0090-library-pulled-upload-completion.md) | Validation 0090: Library pulled-item upload completion | focused validation | 2026-12-19 | synthetic | see-record | library |
| [0091-invest-realized-export-malformed-rows.md](0091-invest-realized-export-malformed-rows.md) | Validation 0091: Invest realized-export malformed rows | focused validation | 2026-12-19 | unspecified | see-record | invest |
| [0092-invest-realized-export-snapshot-concurrency.md](0092-invest-realized-export-snapshot-concurrency.md) | Validation 0092: Invest realized-export snapshot concurrency | focused validation | 2026-12-19 | disposable | passed | invest |
| [0093-invest-realized-export-auth-expiry.md](0093-invest-realized-export-auth-expiry.md) | Validation 0093: Invest realized-export authentication expiry | focused validation | 2026-12-19 | synthetic | see-record | invest |
| [0094-sentinel-firewall-external-network-loss.md](0094-sentinel-firewall-external-network-loss.md) | Validation 0094: Sentinel firewall external-network-loss recovery | focused validation | 2026-12-19 | unspecified | see-record | sentinel |
| [0095-wellness-journal-letter-local-day.md](0095-wellness-journal-letter-local-day.md) | Validation 0095: Wellness journal letter member-local days | focused validation | 2026-12-19 | synthetic | see-record | wellness |
| [0096-wellness-mira-device-timezone.md](0096-wellness-mira-device-timezone.md) | Validation 0096: Wellness Mira device-calendar time zones | focused validation | 2026-12-19 | synthetic | see-record | wellness |
| [0097-wellness-server-ordered-sync-concurrency.md](0097-wellness-server-ordered-sync-concurrency.md) | Validation 0097: Wellness server-ordered sync concurrency | focused validation | 2026-12-19 | disposable | see-record | wellness |
| [0098-wellness-member-row-postgrest-tombstone-race.md](0098-wellness-member-row-postgrest-tombstone-race.md) | Validation 0098: Wellness member-row PostgREST tombstone race | focused validation | 2026-12-19 | disposable | see-record | wellness |
| [0099-wellness-member-sync-exact-receipts.md](0099-wellness-member-sync-exact-receipts.md) | Validation 0099: Wellness member-sync exact operation receipts | focused validation | 2026-12-19 | disposable | see-record | wellness |
| [0100-native-vault-restore-filesystem.md](0100-native-vault-restore-filesystem.md) | Validation 0100: native vault restore filesystem safety | focused validation | 2026-12-19 | synthetic | see-record | — |
| [0101-native-vault-file-permissions.md](0101-native-vault-file-permissions.md) | Validation 0101: native SQLCipher vault file permissions | focused validation | 2026-12-19 | local | see-record | — |
| [0102-owner-only-member-files.md](0102-owner-only-member-files.md) | Validation 0102: owner-only member files on native desktops | focused validation | 2026-12-19 | local | see-record | invest, wellness, library |
| [0103-owner-only-product-exports.md](0103-owner-only-product-exports.md) | Validation 0103: owner-only Careers, Press and Sentinel exports | focused validation | 2026-12-19 | synthetic | see-record | careers, invest, wellness, press, sentinel, library |
| [0104-browser-startup-reset-scope.md](0104-browser-startup-reset-scope.md) | Validation 0104: browser startup reset scope | focused validation | — | unspecified | passed | invest |
| [0105-sentinel-managed-enrollment-status.md](0105-sentinel-managed-enrollment-status.md) | Validation 0105: Sentinel managed-enrollment status read model | focused validation | 2026-12-19 | disposable | see-record | sentinel |
| [0106-sentinel-managed-product-control.md](0106-sentinel-managed-product-control.md) | Validation 0106: Sentinel managed-enrollment product control | focused validation | 2026-12-19 | disposable | see-record | sentinel |
| [0107-sentinel-managed-offboarding.md](0107-sentinel-managed-offboarding.md) | Validation 0107: Sentinel managed-asset offboarding product control | focused validation | 2026-12-19 | disposable | see-record | sentinel |
| [0108-sentinel-managed-audit-export.md](0108-sentinel-managed-audit-export.md) | Validation 0108: Sentinel managed-audit export product integration | focused validation | 2026-12-19 | disposable | see-record | sentinel |
| [0109-sentinel-managed-plan-read-model.md](0109-sentinel-managed-plan-read-model.md) | Validation 0109: Sentinel managed-plan review read model | focused validation | 2026-12-19 | disposable | see-record | sentinel |
| [0110-sentinel-managed-plan-review-surface.md](0110-sentinel-managed-plan-review-surface.md) | Validation 0110: Sentinel managed-plan review product surface | focused validation | 2026-12-19 | disposable | see-record | sentinel |
| [0111-sentinel-managed-plan-approval-actions.md](0111-sentinel-managed-plan-approval-actions.md) | Validation 0111: Sentinel managed-plan approval actions | focused validation | 2026-12-19 | unspecified | see-record | sentinel |
| [0112-sentinel-managed-review-reservation.md](0112-sentinel-managed-review-reservation.md) | Validation 0112: Sentinel managed-plan review reservation | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0113-sentinel-managed-execution-pause.md](0113-sentinel-managed-execution-pause.md) | Validation 0113: Sentinel emergency managed-execution pause control | focused validation | 2026-12-20 | disposable | see-record | sentinel |
| [0114-sentinel-agent-enrollment-key.md](0114-sentinel-agent-enrollment-key.md) | Validation 0114: Sentinel agent enrollment key custody and proof | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0115-sentinel-agent-enrollment-renewal.md](0115-sentinel-agent-enrollment-renewal.md) | Validation 0115: Sentinel agent enrollment-renewal proof | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0116-sentinel-agent-receipt-proof.md](0116-sentinel-agent-receipt-proof.md) | Validation 0116: Sentinel agent signed-receipt proof | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0117-sentinel-agent-command-verification.md](0117-sentinel-agent-command-verification.md) | Validation 0117: Sentinel agent signed-command verification | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0118-sentinel-agent-command-replay.md](0118-sentinel-agent-command-replay.md) | Validation 0118: Sentinel agent verified-command replay state | focused validation | 2026-12-20 | synthetic | see-record | sentinel |
| [0119-sentinel-agent-rotation-proof.md](0119-sentinel-agent-rotation-proof.md) | Validation 0119: Sentinel agent enrollment-rotation proof | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0120-sentinel-agent-rotation-custody.md](0120-sentinel-agent-rotation-custody.md) | Validation 0120: Sentinel agent rotation custody replacement | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0121-sentinel-agent-renewal-retry.md](0121-sentinel-agent-renewal-retry.md) | Validation 0121: Sentinel agent durable renewal retry | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0122-sentinel-enrollment-expiry.md](0122-sentinel-enrollment-expiry.md) | Validation 0122: Sentinel enrollment expiry for renewal scheduling | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0123-sentinel-enrollment-schedule.md](0123-sentinel-enrollment-schedule.md) | Validation 0123: Sentinel durable enrollment renewal schedule input | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0124-sentinel-agent-command-work.md](0124-sentinel-agent-command-work.md) | Validation 0124: Sentinel agent command-work binding | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0125-sentinel-signed-firewall-execution.md](0125-sentinel-signed-firewall-execution.md) | Validation 0125: Sentinel signed loopback-firewall execution in the disposable lab | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0126-sentinel-truthful-receipt-lifecycle.md](0126-sentinel-truthful-receipt-lifecycle.md) | Validation 0126: Sentinel truthful outcomes and signed receipt lifecycle | focused validation | 2026-12-20 | disposable | see-record | sentinel |
| [0127-sentinel-signed-work-interruption-recovery.md](0127-sentinel-signed-work-interruption-recovery.md) | Validation 0127: Sentinel signed-work interruption recovery | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0128-sentinel-signer-trust-pinning.md](0128-sentinel-signer-trust-pinning.md) | Validation 0128: Sentinel local signer-trust pinning | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0129-sentinel-signer-revocation.md](0129-sentinel-signer-revocation.md) | Validation 0129: Sentinel local signer revocation | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0130-hr-advisor-live-recovery.md](0130-hr-advisor-live-recovery.md) | Validation 0130: HR Advisor live edge recovery | focused validation | 2026-12-20 | disposable | see-record | hr |
| [0131-sentinel-signed-rollback.md](0131-sentinel-signed-rollback.md) | Validation 0131: Sentinel signed loopback rollback | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0132-sentinel-dispatch-transport.md](0132-sentinel-dispatch-transport.md) | Validation 0132: Sentinel disposable dispatcher transport | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0133-sentinel-transported-receipt.md](0133-sentinel-transported-receipt.md) | Validation 0133: Sentinel transported signed receipt | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0134-sentinel-post-claim-cancellation.md](0134-sentinel-post-claim-cancellation.md) | Validation 0134: Sentinel post-claim cancellation refusal | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0135-sentinel-nonterminal-receipt-progression.md](0135-sentinel-nonterminal-receipt-progression.md) | Validation 0135: Sentinel nonterminal receipt progression | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0136-invest-row-sync-admission-race.md](0136-invest-row-sync-admission-race.md) | Validation 0136: Invest row-sync admission race | focused validation | 2026-12-20 | disposable | see-record | invest |
| [0137-sentinel-execution-precheck-channel.md](0137-sentinel-execution-precheck-channel.md) | Validation 0137: Sentinel execution-time precheck channel | focused validation | 2026-12-20 | disposable | see-record | sentinel |
| [0138-invest-internal-tier-confirmed-identity.md](0138-invest-internal-tier-confirmed-identity.md) | Validation 0138: Invest internal-tier confirmed identity | focused validation | 2026-12-20 | disposable | passed | invest |
| [0139-invest-internal-tier-export-role-freshness.md](0139-invest-internal-tier-export-role-freshness.md) | Validation 0139: Invest internal-tier export and role freshness | focused validation | 2026-12-20 | disposable | see-record | invest |
| [0140-cross-product-isolation-boundaries.md](0140-cross-product-isolation-boundaries.md) | Validation 0140: cross-product isolation boundaries | focused validation | 2026-12-20 | unspecified | see-record | invest, wellness |
| [0141-backend-project-isolation.md](0141-backend-project-isolation.md) | Validation 0141: backend project and HR legacy execution isolation | focused validation | 2026-12-20 | unspecified | see-record | hr, careers, invest, wellness, press |
| [0142-invest-export-calendar-zone.md](0142-invest-export-calendar-zone.md) | Validation 0142: Invest export calendar zone and binding parity | focused validation | 2026-12-20 | unspecified | see-record | invest |
| [0143-sentinel-renewal-scheduler-step.md](0143-sentinel-renewal-scheduler-step.md) | Validation 0143: Sentinel enrollment-renewal scheduler step | focused validation | 2026-12-20 | disposable | see-record | sentinel |
| [0144-sentinel-renewal-service-loop.md](0144-sentinel-renewal-service-loop.md) | Validation 0144: Sentinel enrollment-renewal service loop | focused validation | 2026-12-20 | disposable | see-record | sentinel |
| [0145-sentinel-enrollment-status-polling.md](0145-sentinel-enrollment-status-polling.md) | Validation 0145: Sentinel enrollment-status polling | focused validation | 2026-12-20 | disposable | see-record | sentinel |
| [0146-sentinel-renewal-status-service.md](0146-sentinel-renewal-status-service.md) | Validation 0146: Sentinel renewal service status integration | focused validation | 2026-12-20 | unspecified | see-record | sentinel |
| [0147-cross-product-browser-matrix.md](0147-cross-product-browser-matrix.md) | Validation 0147: cross-product browser isolation matrix | focused validation | 2026-12-20 | synthetic | see-record | invest, wellness |
| [0148-library-canada-east-config.md](0148-library-canada-east-config.md) | Validation 0148: Library Canada East object configuration | focused validation | 2026-12-20 | unspecified | see-record | library |
| [0149-library-upload-quota-reservation.md](0149-library-upload-quota-reservation.md) | Validation 0149: Library open-upload quota reservation | focused validation | 2026-12-20 | disposable | see-record | library |
| [0150-library-browser-runtime-isolation.md](0150-library-browser-runtime-isolation.md) | Validation 0150: Library browser runtime, isolation failure classification and text accessibility | focused validation | 2026-12-20 | local | see-record | library |
| [0151-library-hosted-usage-presentation.md](0151-library-hosted-usage-presentation.md) | Validation 0151: Library server-backed hosted usage presentation | focused validation | 2026-12-20 | disposable | see-record | library |
| [0152-library-copyable-browser-text.md](0152-library-copyable-browser-text.md) | Validation 0152: Library copyable browser text accessibility | focused validation | 2026-12-20 | synthetic | see-record | library |
| [0153-cross-product-copyable-browser-text.md](0153-cross-product-copyable-browser-text.md) | Validation 0153: cross-product copyable browser text | focused validation | 2026-12-21 | synthetic | see-record | invest, library |
| [0154-controlled-ci-secret-scan.md](0154-controlled-ci-secret-scan.md) | Validation 0154: controlled CI execution and secret-scan remediation | focused validation | 2026-12-21 | synthetic | see-record | hr |
| [0155-library-metadata-usage-measurement.md](0155-library-metadata-usage-measurement.md) | Validation 0155: Library encrypted metadata-byte measurement | focused validation | 2026-12-21 | disposable | see-record | library |
| [0156-library-browser-matrix-gate-wiring.md](0156-library-browser-matrix-gate-wiring.md) | Validation 0156: Library browser matrix gate wiring | focused validation | 2026-12-21 | unspecified | see-record | library |
| [0157-browser-vault-save-warning-accessibility.md](0157-browser-vault-save-warning-accessibility.md) | Validation 0157: browser-vault save-warning accessibility and retry durability | focused validation | 2026-12-21 | synthetic | see-record | library |
| [0158-browser-vault-gate-wiring.md](0158-browser-vault-gate-wiring.md) | Validation 0158: browser-vault regression gate wiring and recovery proof | focused validation | 2026-12-21 | unspecified | see-record | invest |
| [0159-cross-product-browser-recovery-localization.md](0159-cross-product-browser-recovery-localization.md) | Validation 0159: cross-product browser recovery localization coverage | focused validation | 2026-12-21 | unspecified | see-record | hr, careers, invest, wellness, press, ops, sentinel, library |
| [0160-invest-browser-preview-export-zone.md](0160-invest-browser-preview-export-zone.md) | Validation 0160: Invest browser-preview gate wiring and export date-line proof | focused validation | 2026-12-21 | unspecified | see-record | invest |
| [0161-invest-signed-browser-export-zone.md](0161-invest-signed-browser-export-zone.md) | Validation 0161: signed-in Invest release-browser export zone | focused validation | 2026-12-21 | synthetic | see-record | invest |
| [0162-invest-fill-currency-and-export-wiring.md](0162-invest-fill-currency-and-export-wiring.md) | Validation 0162: Invest fill currency and export wiring | focused validation | 2026-12-21 | synthetic | passed | invest |
| [0163-invest-fill-currency-preservation.md](0163-invest-fill-currency-preservation.md) | Validation 0163: Invest fill currency preservation and export | focused validation | 2026-12-21 | disposable | see-record | invest |
| [0164-invest-numeric-input-boundaries.md](0164-invest-numeric-input-boundaries.md) | Validation 0164: Invest numeric-input precision and boundaries | focused validation | 2026-12-21 | disposable | see-record | invest |
| [0165-postgres-readiness-hardening.md](0165-postgres-readiness-hardening.md) | Validation 0165: disposable PostgreSQL durable readiness | focused validation | 2026-12-21 | disposable | see-record | — |
| [0166-browser-vault-write-interruption.md](0166-browser-vault-write-interruption.md) | Validation 0166: browser-vault write interruption | focused validation | 2026-12-21 | synthetic | see-record | — |
| [0167-library-pointer-copy.md](0167-library-pointer-copy.md) | Validation 0167: Library browser pointer-drag copy | focused validation | 2026-12-21 | unspecified | see-record | library |
| [0168-cross-product-release-browser-recovery.md](0168-cross-product-release-browser-recovery.md) | Validation 0168: cross-product release browser-vault recovery | focused validation | 2026-12-21 | synthetic | see-record | hr, careers, invest, wellness, press, ops, sentinel, library |
| [0169-cross-product-browser-unsupported-setup.md](0169-cross-product-browser-unsupported-setup.md) | Validation 0169: cross-product release browser unsupported setup | focused validation | 2026-12-21 | unspecified | see-record | library |
| [0170-browser-vault-erasure-failure.md](0170-browser-vault-erasure-failure.md) | Validation 0170: browser vault erasure-failure recovery | focused validation | 2026-12-21 | unspecified | see-record | — |
| [0171-browser-vault-partial-states.md](0171-browser-vault-partial-states.md) | Validation 0171: browser vault historical partial states | focused validation | 2026-12-21 | local | see-record | library |
| [0172-controlled-shell-runner-gates.md](0172-controlled-shell-runner-gates.md) | Validation 0172: controlled local shell-runner gates | focused validation | 2026-12-21 | unspecified | see-record | — |
| [0173-browser-vault-save-retry.md](0173-browser-vault-save-retry.md) | Validation 0173: browser vault durable-save retry | focused validation | 2026-12-21 | unspecified | passed | press, library |
| [0174-wellness-real-core-postgrest.md](0174-wellness-real-core-postgrest.md) | Validation 0174: real Wellness core through PostgREST | focused validation | 2026-12-21 | disposable | passed | wellness |
| [0175-wellness-multidevice-convergence.md](0175-wellness-multidevice-convergence.md) | Validation 0175: Wellness multi-device journal convergence | focused validation | 2026-12-21 | synthetic | passed | wellness |
| [0176-wellness-journal-conditional-writes.md](0176-wellness-journal-conditional-writes.md) | Validation 0176: Wellness journal conditional writes | focused validation | 2026-12-21 | unspecified | passed | wellness |
| [0177-wellness-record-conditional-writes.md](0177-wellness-record-conditional-writes.md) | Validation 0177: Wellness record conditional writes | focused validation | 2026-12-21 | unspecified | passed | wellness |
| [0178-wellness-guide-conditional-writes.md](0178-wellness-guide-conditional-writes.md) | Validation 0178: Wellness field-guide conditional writes | focused validation | 2026-12-21 | unspecified | passed | wellness |
| [0179-wellness-habit-conditional-writes.md](0179-wellness-habit-conditional-writes.md) | Validation 0179: Wellness habit conditional writes | focused validation | 2026-12-21 | unspecified | passed | wellness |
| [0180-wellness-habit-tick-conditional-writes.md](0180-wellness-habit-tick-conditional-writes.md) | Validation 0180: Wellness habit-tick conditional writes | focused validation | 2026-12-21 | unspecified | passed | wellness |
| [0181-wellness-checkin-conditional-writes.md](0181-wellness-checkin-conditional-writes.md) | Validation 0181: Wellness check-in and day-mode conditional writes | focused validation | 2026-12-21 | unspecified | passed | wellness |
| [0182-wellness-journey-conditional-writes.md](0182-wellness-journey-conditional-writes.md) | Validation 0182: Wellness journey-consent conditional writes | focused validation | 2026-12-22 | unspecified | passed | wellness |
| [0183-wellness-legacy-cutover-controls.md](0183-wellness-legacy-cutover-controls.md) | Validation 0183: Wellness legacy-cutover measurement and dormant enforcement | focused validation | 2026-12-22 | unspecified | passed | wellness |
| [0184-native-device-vault-recovery.md](0184-native-device-vault-recovery.md) | Validation 0184: native device-vault recovery | focused validation | 2026-12-22 | unspecified | see-record | — |
| [0185-invest-cash-amount-boundaries.md](0185-invest-cash-amount-boundaries.md) | Validation 0185: Invest cash and recurring amount boundaries | focused validation | 2026-12-22 | disposable | see-record | invest |
| [0186-owner-only-atomic-publication-durability.md](0186-owner-only-atomic-publication-durability.md) | Validation 0186: owner-only atomic publication and durability | focused validation | 2026-12-22 | unspecified | passed | library |
| [0187-invest-split-position-numeric-boundary.md](0187-invest-split-position-numeric-boundary.md) | Validation 0187 — Invest split and position numeric database boundary | focused validation | 2026-12-22 | disposable | passed | invest |
| [0188-wellness-legacy-journal-iana-days.md](0188-wellness-legacy-journal-iana-days.md) | Validation 0188 — Legacy Wellness journal dates use historical member calendar rules | focused validation | 2026-12-22 | synthetic | passed | wellness |
| [0189-deployment-sha256-pin-checkout.md](0189-deployment-sha256-pin-checkout.md) | Validation 0189: SHA-256 deployment pin checkout | focused validation | 2026-12-22 | unspecified | see-record | hr, invest, wellness |
| [0190-native-linux-key-store-fail-closed.md](0190-native-linux-key-store-fail-closed.md) | Validation 0190: native Linux key-store failures fail closed | focused validation | 2026-12-22 | synthetic | see-record | invest, wellness |
| [0191-wellness-journal-conflict-visibility.md](0191-wellness-journal-conflict-visibility.md) | Validation 0191: Wellness journal conflict visibility | focused validation | 2026-12-22 | unspecified | passed | wellness |
| [0192-wellness-journal-conflict-resolution.md](0192-wellness-journal-conflict-resolution.md) | Validation 0192: Wellness journal conflict resolution evidence | focused validation | 2026-12-22 | unspecified | passed | wellness |
| [0193-native-linux-runtime-required-gate.md](0193-native-linux-runtime-required-gate.md) | Validation 0193: native Linux runtime drill is a required gate | focused validation | 2026-12-22 | unspecified | passed | — |
| [0194-wellness-record-conflict-resolution.md](0194-wellness-record-conflict-resolution.md) | Validation 0194: Wellness record conflict resolution evidence | focused validation | 2026-12-22 | unspecified | passed | wellness |
| [0195-wellness-record-conflict-visibility.md](0195-wellness-record-conflict-visibility.md) | Validation 0195: Wellness record conflict visibility evidence | focused validation | 2026-12-22 | unspecified | passed | wellness |
| [0196-wellness-guide-conflict-visibility.md](0196-wellness-guide-conflict-visibility.md) | Validation 0196: Wellness guide-line conflict visibility evidence | focused validation | 2026-12-22 | unspecified | passed | wellness |
| [0197-wellness-guide-conflict-resolution.md](0197-wellness-guide-conflict-resolution.md) | Validation 0197: Wellness guide conflict resolution evidence | focused validation | 2026-12-22 | unspecified | passed | wellness |
| [0198-wellness-journey-conflict-resolution.md](0198-wellness-journey-conflict-resolution.md) | Validation 0198: Wellness journey-consent conflict resolution evidence | focused validation | 2026-12-22 | unspecified | passed | wellness |
| [0199-wellness-journey-conflict-visibility.md](0199-wellness-journey-conflict-visibility.md) | Validation 0199: Wellness journey-consent conflict visibility evidence | focused validation | 2026-12-23 | unspecified | passed | wellness |
| [0200-wellness-checkin-conflict-visibility.md](0200-wellness-checkin-conflict-visibility.md) | Validation 0200: Wellness check-in/day-mode conflict visibility evidence | focused validation | 2026-12-23 | unspecified | passed | wellness |
| [0201-wellness-checkin-conflict-resolution.md](0201-wellness-checkin-conflict-resolution.md) | Validation 0201: Wellness check-in/day-mode conflict-resolution evidence | focused validation | 2026-12-23 | unspecified | passed | wellness |
| [0202-wellness-habit-conflict-visibility.md](0202-wellness-habit-conflict-visibility.md) | Validation 0202: Wellness habit-row/tick conflict visibility | focused validation | 2026-12-23 | unspecified | passed | wellness |
| [0203-wellness-habit-conflict-resolution.md](0203-wellness-habit-conflict-resolution.md) | Validation 0203: Wellness habit-row/tick conflict-resolution prerequisites | focused validation | 2026-12-23 | unspecified | passed | wellness |
| [0204-wellness-collection-pagination.md](0204-wellness-collection-pagination.md) | Validation 0204: Wellness member-row collection pagination | focused validation | 2026-12-23 | synthetic | see-record | wellness |
| [0205-wellness-active-path-server-authority.md](0205-wellness-active-path-server-authority.md) | Validation 0205: Wellness active-path server authority | focused validation | 2026-12-23 | disposable | see-record | wellness |
| [0206-wellness-path-enrollment-pagination.md](0206-wellness-path-enrollment-pagination.md) | Validation 0206: Wellness path-enrolment pagination | focused validation | 2026-12-23 | synthetic | see-record | wellness |
| [0207-wellness-practice-catalogue-pagination.md](0207-wellness-practice-catalogue-pagination.md) | Validation 0207: Wellness practice-catalogue pagination | focused validation | 2026-12-23 | synthetic | see-record | wellness |
| [0208-invest-collection-pagination.md](0208-invest-collection-pagination.md) | Validation 0208: Invest collection pagination | focused validation | 2026-12-23 | synthetic | see-record | invest |
| [0209-wellness-path-step-atomic-writes.md](0209-wellness-path-step-atomic-writes.md) | Validation 0209: Wellness path-step atomic writes | focused validation | — | disposable | see-record | wellness |
| [0210-invest-checkups-collection-pagination.md](0210-invest-checkups-collection-pagination.md) | Validation 0210: Invest check-up collection pagination | focused validation | — | disposable | see-record | invest |
| [0211-invest-market-price-chunking.md](0211-invest-market-price-chunking.md) | Validation 0211: Invest market-price chunking | focused validation | — | disposable | see-record | invest |
| [0212-invest-tally-transcript-pagination.md](0212-invest-tally-transcript-pagination.md) | Validation 0212: Invest Tally transcript pagination | focused validation | — | disposable | see-record | invest |
| [0213-invest-account-charter-mute-pagination.md](0213-invest-account-charter-mute-pagination.md) | Validation 0213: Invest account, Charter and mute pagination | focused validation | — | disposable | see-record | invest |
| [0214-invest-news-server-scoped-read.md](0214-invest-news-server-scoped-read.md) | Validation 0214 — Invest news scope is read on the server | focused validation | — | disposable | see-record | invest |
| [0215-invest-export-keyset-pagination.md](0215-invest-export-keyset-pagination.md) | Validation 0215 — member-copy export keyset pagination | focused validation | — | disposable | see-record | invest |
| [0216-press-desk-keyset-pagination.md](0216-press-desk-keyset-pagination.md) | Validation 0216 — Press desk reads complete keyset pages | focused validation | — | synthetic | see-record | press |
| [0217-keyset-logic-tree-encoding.md](0217-keyset-logic-tree-encoding.md) | Validation 0217 — Keyset logic-tree cursors encode punctuation as data | focused validation | — | disposable | see-record | — |
| [0218-hr-careers-keyset-pagination.md](0218-hr-careers-keyset-pagination.md) | Validation 0218 — Careers and HR complete id-keyset paging | focused validation | — | unspecified | see-record | hr, careers |
| [0219-ops-keyset-pagination.md](0219-ops-keyset-pagination.md) | Validation 0219 — Ops complete id-keyset paging | focused validation | — | synthetic | see-record | ops |
| [0220-memory-change-sequence-pagination.md](0220-memory-change-sequence-pagination.md) | Validation 0220 — memory change-sequence complete paging | focused validation | — | unspecified | see-record | wellness |
| [0221-conversation-backward-keyset-pagination.md](0221-conversation-backward-keyset-pagination.md) | Validation 0221 — conversation backward keyset pagination | focused validation | — | unspecified | see-record | — |
| [0222-inbox-preview-keyset-paging.md](0222-inbox-preview-keyset-paging.md) | Validation 0222 — inbox preview keyset paging | focused validation | — | unspecified | see-record | — |
| [0223-conversation-overlap-pagination.md](0223-conversation-overlap-pagination.md) | Validation 0223 — conversation overlap pagination | focused validation | — | unspecified | see-record | — |
| [0224-conversation-page-continuity.md](0224-conversation-page-continuity.md) | Validation 0224 — conversation page continuity | focused validation | — | unspecified | see-record | — |
| [0225-conversation-history-completion.md](0225-conversation-history-completion.md) | Validation 0225 — conversation history completion | focused validation | — | unspecified | see-record | — |
| [0226-thread-list-keyset-paging.md](0226-thread-list-keyset-paging.md) | Validation 0226 — thread-list keyset paging | focused validation | — | unspecified | see-record | — |
| [0227-blocked-member-keyset-paging.md](0227-blocked-member-keyset-paging.md) | Validation 0227 — blocked-member keyset paging | focused validation | — | disposable | see-record | — |
| [0228-note-request-keyset-paging.md](0228-note-request-keyset-paging.md) | Validation 0228 — private-note request keyset paging | focused validation | — | unspecified | see-record | — |
| [0229-invitation-keyset-paging.md](0229-invitation-keyset-paging.md) | Validation 0229 — invitation keyset paging | focused validation | — | unspecified | see-record | hr, press, ops |
| [0230-sentinel-invitation-keyset-paging.md](0230-sentinel-invitation-keyset-paging.md) | Validation 0230: Sentinel open-invitation keyset paging | focused validation | — | disposable | see-record | sentinel |
| [0231-library-device-keyset-paging.md](0231-library-device-keyset-paging.md) | Validation 0231: Library hosted-device keyset paging | focused validation | — | synthetic | see-record | library |
| [0232-saved-post-keyset-paging.md](0232-saved-post-keyset-paging.md) | Validation 0232: Wellness saved-post keyset paging | focused validation | — | disposable | see-record | wellness |
| [0233-sentinel-estate-keyset-paging.md](0233-sentinel-estate-keyset-paging.md) | Validation 0233: Sentinel estate keyset paging | focused validation | — | disposable | see-record | sentinel |
| [0234-shared-checkin-keyset-paging.md](0234-shared-checkin-keyset-paging.md) | Validation 0234: Wellness shared-checkin keyset paging | focused validation | — | disposable | see-record | wellness |
| [0235-membership-agent-ceiling-completeness.md](0235-membership-agent-ceiling-completeness.md) | Validation 0235: organization ceilings arrive with memberships | focused validation | — | disposable | passed | ops, sentinel |
| [0236-profile-keyset-paging.md](0236-profile-keyset-paging.md) | Validation 0236: Wellness profile keyset paging | focused validation | — | disposable | see-record | wellness |
| [0237-press-suggestion-keyset-paging.md](0237-press-suggestion-keyset-paging.md) | Validation 0237: Press pending-suggestion keyset paging | focused validation | — | disposable | see-record | press |
| [0238-malformed-collection-shape-fail-closed.md](0238-malformed-collection-shape-fail-closed.md) | Validation 0238: malformed collection shape fails closed | focused validation | — | local | see-record | hr, careers, press, ops |
| [0239-hr-law-update-keyset-paging.md](0239-hr-law-update-keyset-paging.md) | Validation 0239: HR law-update keyset paging | focused validation | — | disposable | see-record | hr |
| [0240-membership-shape-fail-closed.md](0240-membership-shape-fail-closed.md) | Validation 0240: organization-membership shape fails closed | focused validation | — | unspecified | see-record | hr, careers, press, ops, sentinel |
| [0241-ops-team-shape-fail-closed.md](0241-ops-team-shape-fail-closed.md) | Validation 0241: Ops team shape fails closed | focused validation | — | unspecified | see-record | ops |
| [0242-membership-row-shape-fail-closed.md](0242-membership-row-shape-fail-closed.md) | Validation 0242: organization-membership row shape fails closed | focused validation | — | unspecified | see-record | hr, careers, press, ops, sentinel |
| [0243-deployment-revision-object-id-docs.md](0243-deployment-revision-object-id-docs.md) | Validation 0243: deployment revision object-ID documentation | focused validation | 2026-12-24 | unspecified | see-record | — |
| [0244-main-integration-migration-chain.md](0244-main-integration-migration-chain.md) | Validation 0244: main integration and Invest migration-chain ordering | focused validation | 2026-12-24 | unspecified | see-record | invest |
| [0245-thread-reply-keyset-paging.md](0245-thread-reply-keyset-paging.md) | Validation 0245: Wellness thread-reply keyset paging | focused validation | — | disposable | see-record | wellness |
| [0246-room-thread-keyset-paging.md](0246-room-thread-keyset-paging.md) | Validation 0246: Wellness room-thread keyset paging | focused validation | — | disposable | passed | wellness |
| [0247-feed-pool-keyset-paging.md](0247-feed-pool-keyset-paging.md) | Validation 0247: Wellness feed-pool keyset paging | focused validation | — | disposable | passed | wellness |
| [0248-room-cursor-ordering-completion.md](0248-room-cursor-ordering-completion.md) | Validation 0248: Wellness room cursor ordering completion | focused validation | — | disposable | see-record | wellness |
| [0249-sweep-scan-keyset-paging.md](0249-sweep-scan-keyset-paging.md) | Validation 0249: Ops/HR sweep scan keyset paging | focused validation | — | synthetic | see-record | hr, ops |
| [0250-invest-realized-export-count-matrix.md](0250-invest-realized-export-count-matrix.md) | Validation 0250 — Invest realized-export fill-count matrix | focused validation | 2026-12-28 | synthetic | passed | invest |
| [0251-invest-export-zone-override.md](0251-invest-export-zone-override.md) | Validation 0251 — Invest realized export: member-chosen year zone at export time | focused validation | 2026-12-24 | unspecified | passed | invest |
| [0252-memory-consent-cutover-rehearsal.md](0252-memory-consent-cutover-rehearsal.md) | Validation 0252 — memory consent-v2 production-cutover rehearsal and privacy review package | focused validation | — | unspecified | see-record | wellness |
| [0253-shelf-hybrid-transfer.md](0253-shelf-hybrid-transfer.md) | Validation 0253 — hybrid X25519 + ML-KEM-768 Library device transfer (ADR-0039) | focused validation | 2026-12-24 | unspecified | see-record | library |
| [0254-sentinel-command-hybrid-signature.md](0254-sentinel-command-hybrid-signature.md) | Validation 0254 — Sentinel command-chain hybrid signature migration | focused validation | — | unspecified | passed | sentinel |
| [0255-sentinel-device-chain-hybrid.md](0255-sentinel-device-chain-hybrid.md) | Validation 0255 — Sentinel device-chain hybrid signature migration | focused validation | — | unspecified | passed | sentinel |
| [0256-membership-revocation-stale-cache.md](0256-membership-revocation-stale-cache.md) | Validation 0256 — Organization membership revocation and stale-cache enforcement | focused validation | 2026-12-24 | unspecified | passed | hr, press, ops, sentinel |
| [0257-reversible-close-cache-policy.md](0257-reversible-close-cache-policy.md) | Validation 0257 — Reversible organization closing/deletion cache policy | focused validation | 2026-12-25 | unspecified | see-record | press, sentinel |
| [0258-module-scope-cache-policy.md](0258-module-scope-cache-policy.md) | Validation 0258 — Ops member module-scope cache policy | focused validation | 2026-12-25 | unspecified | see-record | press, ops, sentinel |
| [0259-helm-transcript-module-provenance.md](0259-helm-transcript-module-provenance.md) | Validation 0259 — Helm transcript module provenance and redaction | focused validation | 2026-12-25 | unspecified | see-record | ops |
| [0260-supabase-compat-scaffold.md](0260-supabase-compat-scaffold.md) | Validation 0260 — self-hosted Supabase compatibility scaffold and portable sweep endpoints | focused validation | 2026-12-28 | disposable | passed | invest, wellness, press, ops, sentinel, library, hr |
| [0261-library-sync-conformance-harness.md](0261-library-sync-conformance-harness.md) | Validation 0261 — Library DLS1 conformance harness first increment | focused validation | 2026-12-28 | disposable | passed | library |
| [0262-library-sync-adversarial-doubles.md](0262-library-sync-adversarial-doubles.md) | Validation 0262 — Library DLS1 adversarial doubles harness | focused validation | 2026-12-29 | disposable | passed | library |
| [0263-library-sync-spec15-coverage.md](0263-library-sync-spec15-coverage.md) | Validation 0263 — Library DLS1 spec-15 coverage completion | focused validation | 2026-12-29 | disposable | passed | library |
| [0264-economie-wave-r1-setup-browser.md](0264-economie-wave-r1-setup-browser.md) | Validation 0264 — Économie Wave R1 setup browser evidence | focused validation | 2026-12-30 | local | passed | economie |
| [0265-economie-wave-r1-ledger.md](0265-economie-wave-r1-ledger.md) | Validation 0265 — Économie Wave R1 ledger essentials | focused validation | 2026-12-30 | local | passed | economie |
| [0266-economie-wave-r1-planning.md](0266-economie-wave-r1-planning.md) | Validation 0266 — Économie Wave R1 planning operations | focused validation | 2026-12-30 | local | passed | economie |
| [0267-economie-wave-r1-history-data.md](0267-economie-wave-r1-history-data.md) | Validation 0267 — Économie Wave R1 history and data controls | focused validation | 2026-12-30 | local | passed | economie |
| [0268-economie-wave-r1-activity.md](0268-economie-wave-r1-activity.md) | Validation 0268 — Économie Wave R1 deterministic Activity intelligence | focused validation | 2026-12-30 | local | passed | economie |
| [0269-economie-wave-r1-ai.md](0269-economie-wave-r1-ai.md) | Validation 0269 — Économie Wave R1 bounded AI insight evidence and surface | focused validation | 2026-12-30 | local | mixed | economie |
| [0270-economie-wave-r1-polish.md](0270-economie-wave-r1-polish.md) | Validation 0270 — Économie Wave R1 polish and accessibility pass | focused validation | 2026-12-30 | local | passed | economie |
| [adr-compliance-round-11.md](adr-compliance-round-11.md) | Architecture compliance traceability — round 11 | ADR acceptance/history | 2026-12-07 | unspecified | see-record | hr, careers, invest, wellness, press |
| [adr-engineering-continuation.md](adr-engineering-continuation.md) | Engineering continuation — 2026-12-08 | ADR acceptance/history | 2026-12-08 | unspecified | passed | — |
| [adr-final-acceptance.md](adr-final-acceptance.md) | Architectural acceptance evidence snapshot — ADR-0001–0036, 2026-12 | ADR acceptance/history | 2026-12-06 | mixed | informational | hr, careers, invest, wellness, press, ops, sentinel, library |
| [adr-phase-h-closure.md](adr-phase-h-closure.md) | Architectural acceptance closure — phase H, 2026-12-08 | ADR acceptance/history | 2026-12-08 | unspecified | see-record | hr, invest, wellness |
| [adr-phases-j-q-verification.md](adr-phases-j-q-verification.md) | ADR closure J–Q — independent bounded verification, 2026-12-08 | ADR acceptance/history | 2026-12-08 | synthetic | passed | hr, invest, wellness, press, ops, sentinel, library |
| [adr-reconciliation-audit.md](adr-reconciliation-audit.md) | Dutiva ADR reconciliation — audit register | ADR acceptance/history | — | unspecified | see-record | library |
| [adr-round-10-test-gates.md](adr-round-10-test-gates.md) | Round 10 — deletion acknowledgement integrity and explicit test gates | ADR acceptance/history | — | unspecified | see-record | hr |
| [adr-round-12-contracts.md](adr-round-12-contracts.md) | Round 12 — coordinated authorization contracts and implementation candidates | ADR acceptance/history | — | unspecified | see-record | invest, wellness |
| [adr-round-13-compatibility.md](adr-round-13-compatibility.md) | Round 13 — versioned creation and migration compatibility | ADR acceptance/history | — | unspecified | see-record | invest, wellness |
| [adr-round-14-client-privacy.md](adr-round-14-client-privacy.md) | Round 14 — rejected privacy operations and client integration gate | ADR acceptance/history | — | unspecified | see-record | — |
| [adr-round-4-backend-enforcement.md](adr-round-4-backend-enforcement.md) | Round 4 — platform, voice and backend enforcement audit | ADR acceptance/history | — | unspecified | see-record | — |
| [adr-round-5-remediation.md](adr-round-5-remediation.md) | Round 5 — implementation remediation and remaining verification | ADR acceptance/history | — | synthetic | passed | hr, careers, invest, wellness |
| [adr-round-6-authorization.md](adr-round-6-authorization.md) | Round 6 — authorization integrity and cross-device consent design | ADR acceptance/history | — | unspecified | see-record | hr, careers |
| [adr-round-7-verification.md](adr-round-7-verification.md) | Round 7 — transactional consent, settlement integrity and executable contract fixtures | ADR acceptance/history | — | unspecified | see-record | hr, wellness |
| [adr-round-8-integration.md](adr-round-8-integration.md) | Round 8 — consolidate reviews and validate transactional consent | ADR acceptance/history | — | unspecified | see-record | hr, invest |
| [adr-round-9-release-handoff.md](adr-round-9-release-handoff.md) | Round 9 — replay and ambiguous delivery integrity; release handoff | ADR acceptance/history | — | unspecified | see-record | hr |
| [adr-rounds-15-20-closure.md](adr-rounds-15-20-closure.md) | Rounds 15–20 — finite closure program: execution evidence and open release gates | ADR acceptance/history | — | synthetic | see-record | hr, wellness |
| [backend-cutover-verification.md](backend-cutover-verification.md) | Backend import verification and cutover gates (2026-12-08) | backend consolidation | 2026-12-08 | production | passed | hr, careers, invest, wellness, press, ops, sentinel |
| [backend-monorepo-consolidation.md](backend-monorepo-consolidation.md) | Backend source consolidation — implementation decision and cutover checklist | backend consolidation | 2026-12-08 | unspecified | see-record | library |
| [backend-no-ci-verification.md](backend-no-ci-verification.md) | No-CI backend verification — 2026-12-08 | backend consolidation | 2026-12-15 | local | passed | hr, careers, invest, wellness, press, ops, sentinel, library |
| [be03-server-language-comparison.md](be03-server-language-comparison.md) | BE-03 server-language evidence report | review/history | 2026-12-29 | disposable | see-record | — |
| [brand-editorial-refinement.md](brand-editorial-refinement.md) | Brand and editorial refinement — December 2026 | review/history | 2026-12-23 | unspecified | see-record | — |
| [cloud-off-review.md](cloud-off-review.md) | Cloud-off review: server calls that still reach outside | review/history | 2026-11-28 | unspecified | see-record | wellness |
| [cost-audit-2026-12-28.md](cost-audit-2026-12-28.md) | Cost audit — 2026-12-28 | review/history | 2026-12-28 | unspecified | see-record | — |
| [documentation-migration-cleanup.md](documentation-migration-cleanup.md) | Documentation migration and cleanup evidence | review/history | 2026-12-29 | local | see-record | — |
| [implementation-log.md](implementation-log.md) | Implementation log | implementation history | 2026-12-26 | unspecified | informational | hr, careers, invest, wellness, press, ops, sentinel, library |
| [library-pilot-inventory.md](library-pilot-inventory.md) | Library pilot hosted-capability inventory | review/history | 2026-12-27 | local | see-record | library |
| [library-provider-evidence.md](library-provider-evidence.md) | Library object-provider evidence and first-validation decision support | review/history | 2026-12-27 | local | see-record | library |
| [library-sync-alternatives.md](library-sync-alternatives.md) | Library synchronization alternatives evaluation | review/history | 2026-12-27 | disposable | see-record | library |
| [personal-ai-reuse-review.md](personal-ai-reuse-review.md) | Personal AI reuse review — 2026-12-08 | review/history | 2026-12-08 | unspecified | see-record | hr |
| [personal-app-source-import.md](personal-app-source-import.md) | Validation: personal app source import | review/history | 2026-12-27 | local | informational | — |
| [phase0-managed-backend-inventory.md](phase0-managed-backend-inventory.md) | Phase 0 managed-backend capability and verdict inventory | review/history | 2026-12-27 | unspecified | see-record | hr |
| [sec02-identity-provider-comparison.md](sec02-identity-provider-comparison.md) | SEC-02 identity-provider evidence report | review/history | 2026-12-29 | local | see-record | — |
| [site-deploy-2026-12-23.md](site-deploy-2026-12-23.md) | Surgical site deployment — 2026-12-23 (verification record) | deployment evidence | 2026-12-26 | production | passed | hr, careers, invest, wellness, press, ops, sentinel, library |
