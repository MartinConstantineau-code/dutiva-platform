# Validation 0190: native Linux key-store failures fail closed

Date: 2026-12-22

## Scope

This validation covers native vault-key acquisition and failure handling on
Linux for the two products that currently have Linux scaffolds, Invest and
Wellness. It uses disposable home directories, a disposable session bus, a
disposable GNOME keyring, synthetic data, and real compiled Linux profile
bundles. It is Linux runtime evidence only. It is not physical-device,
Android, iOS, macOS, Windows, production-keychain, production-deployment or
production-connectivity evidence.

## Reproduction

### Missing Secret Service

Before the correction, real Invest and Wellness Linux profile bundles were
launched in a disposable Linux session with no `org.freedesktop.secrets`
service. Neither process survived 15 seconds. Both ended with return code
`-6`; both stdout tails contained `terminate called after throwing an instance
of 'LibsecretError'` and `terminate called recursively`; accessibility exposed
no application or product text.

Invest log: `/home/ubuntu/linux-invest-missing-prefix.log`
SHA-256: `2c722627bea27646f853deb82915ea4a8de85aa23260492cc9a6b626946e0525`

Invest JSON SHA-256:
`5397e2e46849ffa380494929472954fffa19109345f5c427792df256a3567c60`

Wellness log: `/home/ubuntu/linux-wellness-missing-prefix.log`
SHA-256: `e2ec86cd1199dc26b99e41d9599b0ce0834acb11ccb660685013960352628ad7`

Wellness JSON SHA-256:
`76956f6b415798b9d6f9dbca1e411fdf4ddb7e522a25bf8b3eecba921bfd2274`

### Malformed stored key material

A schema-aware libsecret probe then wrote the malformed value `bad` into the
exact Invest secure-storage item, identified by account
`ca.dutiva.dutiva_invest.secureStorage` without relying on the plugin schema
name. Before the correction, Invest treated that malformed material as absent,
generated a replacement key, rewrote the key-store item, and presented the
destructive native-vault recovery path instead of a key-store failure:

```text
linux native runtime: FAIL: invest did not expose the key-store failure for malformed key material (rewrote_key=True); apps=['ca.dutiva.dutiva_invest'], text sample=['Start fresh on this device', 'This device’s encrypted copy couldn’t be opened. If restarting the app doesn’t open it, you can start fresh. Anything not yet sent to the server, or kept only on this device, will not be in the new copy.', 'ca.dutiva.dutiva_invest', 'dutiva_invest']
```

Log: `/home/ubuntu/linux-invest-malformed-prefix.log`
SHA-256: `62913a3503cea329f142ffe6a02c635a4ba8af7b577fd124f431e6d70c2bd4d5`

An earlier malformed-value attempt used `secret-tool` and did not address the
same libsecret item as the Flutter plugin. It is not used as proof. The final
pre-fix evidence above used schema-independent libsecret item search and exact
account matching.

## Root cause

The apps independently implemented key acquisition with direct
`FlutterSecureStorage` calls. On Linux, the plugin can terminate the process
when the Secret Service is absent, so the product had no opportunity to fail
closed or explain the environment. Separately, every app treated missing or
incorrect-length material as absence and generated replacement key material.
Malformed existing key material was therefore overwritten even though the
encrypted vault might still belong to that original key.

A missing or malfunctioning key store is not evidence that encrypted vault
bytes are corrupt. Presenting destructive vault recovery for that failure
class was architecturally wrong.

Validation also exposed a Library-specific migration defect: the background
open path required the legacy store key even though a migrated vault derives
its store key from the separate Library items key. An absent legacy key after
migration could therefore suppress the background look even though the
foreground app opened the same vault.

The runtime harness initially terminated only the launcher process. Flutter's
Linux application process can outlive the launcher, which contaminated later
accessibility evidence. The harness now terminates the launcher process group
and verifies that no application process remains.

## Correction

Library's foreground and background paths now share
`apps/library/lib/device_keys.dart` for the legacy migration-key rule. A valid
legacy key is reused exactly; absent or malformed legacy material becomes an
inert zero-byte migration input without being rewritten; genuine key-store
failures still fail closed. The background path requires only the current
Library items key plus that migration input.

`packages/dutiva_vault` now owns the shared native-key boundary:

- stored keys must be exactly 32 bytes encoded as 64 hexadecimal digits;
- malformed material throws `NativeKeyStoreFailure(read, malformed_key)` and
  is never overwritten;
- platform read/write failures keep their operation and platform diagnostic
  code without carrying key material;
- Linux preflights `org.freedesktop.secrets` over the session bus before the
  plugin is touched;
- explicit `SECRET_BACKEND=file` and supported Flatpak/Snap portal-file cases
  remain with the plugin's backend rules;
- an unavailable service throws
  `NativeKeyStoreFailure(read|write, secret_service_unavailable)`;
- generation happens only after a genuine absent-key read; and
- browser builds use a conditional unsupported stub because browser vault keys
  use the browser vault design rather than the native platform keychain.

Invest, Wellness, Careers, HR, Library, Ops, Press and Sentinel now use that
shared helper rather than duplicating generation/parsing. Library keeps its
separate legacy migration-key behavior: malformed legacy migration material
is left untouched because a migrated vault does not need that key, while real
key-store failures still fail closed.

All eight apps surface a bilingual key-store failure distinct from encrypted
vault corruption:

```text
This device’s key store couldn’t be used. The encrypted copy was not touched. Unlock or start the key store, then reopen the app; starting fresh cannot repair the key store.
```

```text
Le trousseau de cet appareil n’a pas pu être utilisé. La copie chiffrée n’a pas été touchée. Déverrouillez ou démarrez le trousseau, puis rouvrez l’application; repartir à neuf ne répare pas le trousseau.
```

Neither English nor French offers a start-fresh/destructive recovery action
for this failure. The French string is marked `[FR self-authored]` pending
human review, and the review inventory is regenerated in the final commit.

The background notification helper uses the same shared key reader. The Linux
runtime harness uses a disposable session bus/home/keyring, schema-independent
exact-account libsecret inspection, process-group cleanup, ciphertext and
owner-only file checks, reopen checks, malformed-key preservation/restoration,
and product-key non-sharing checks.

## Regression evidence

Focused shared-helper suite:

`/home/ubuntu/native-vault-test.log`
SHA-256: `580849bbbc45ca9d66a38e66dc180cb7868b105d2cf3496a2bbaf85f86662c8b`

The malformed, deterministic-generation, unavailable-service and platform
error classifications pass; the file is included in the package test run.

Library migration-key helper evidence:

`/home/ubuntu/library-device-keys-test.log`
SHA-256: `913ef46837c63a8392fec7d92291fddcead6447de8e4101bac7919c46c820a6c`

Four tests pass for absent, malformed, valid and genuinely failing key-store
input. Library analysis is clean (`library-analyze.log` SHA-256
`0a53a3973ad3aecf6484e36352a4364030c56b1eed15e2c0b68a5caaf5919c4a`). The full
Library suite passed 140/140 (`library-full-test.log` SHA-256
`bcf1bf93edecd22aa86d556b612b79ca5258bbdd5a8202244b6e9bc6368c9136`).

Cross-product widget evidence:

`/home/ubuntu/native-key-widget-tests.log`
SHA-256: `d5c5c5e8fb62f67da025dd2a1d737ff06a2681269371f91e9f24b834e8f9edb2`

Both English and French key-store-failure tests pass in all eight apps, with
no `start-fresh-device` or `start-fresh` action. Format and analyzer checks
are clean (`native-format.log` SHA-256
`12b7ffa7886c778a5eea62425b27095da33bbe4e1a0e9331c999e5a92dc441db`,
`native-analyze.log` SHA-256
`bffa2634fb43feebfa788ea1fbcfccf73f31ae8b2afd51ebdeb45bcebb3ff6c2`).

Documentation/generated review checks are clean: `check_docs` reported 354
Markdown files clean (`native-docs-check.log` SHA-256
`5e4948e53c46037b4c28e645c771970dc100d54c8af3f7fe765a844763d0889f`), and the
French review inventory is up to date at 6,025 strings
(`native-fr-review-check.log` SHA-256
`9f7c3bdfb4ea70f2e449fa97e06cf7c7fa3cb31ad23a5ae3c475845641dbdf8c`).

Static merge contract:

`/home/ubuntu/native-static.log`
SHA-256: `ecc7576510d2169e7d2b31315148711e1b8db1f10802781af16de9eb80bb9c3f`

Thirty-five tests pass, including executable wiring for the helper,
conditional export, Linux service preflight, app error surfaces, Library's
legacy migration-key behavior, the bilingual copy, the runtime harness's
schema-independent exact-account inspection, non-empty vault wait, and
process-group cleanup.

## Real Linux runtime evidence

Final Invest build log:
`/home/ubuntu/native-invest-final-build.log`
SHA-256: `4f77f561490571010088d5eb952ec2ea83c03aa7f7f1a7029bef34761599f8fa`

Final Wellness build log:
`/home/ubuntu/native-wellness-final-build.log`
SHA-256: `3f819e6ed2e6bae0ff93a06b71b8bd6c1e173643ed4d85efcd62279cfe107d78`

Final real-bundle harness log:
`/home/ubuntu/linux-native-final.log`
SHA-256: `d55a2cfa888f4a23e5185d622a8335fba5d42ceecbfd847d45127ef27d1f5243`

Final real-bundle harness JSON:
`/home/ubuntu/linux-native-final.json`
SHA-256: `6147b5eee14ca914441b1134ac7f21668099d4245567c0556f4ba4be8fc15960`

The final drill passed for both products. For each product it proved:

- with no Secret Service, the process stayed alive;
- the exact bilingual key-store copy appeared;
- no start-fresh/destructive action was exposed;
- no vault file was created or touched;
- with the disposable keyring available, the real product reached its sign-in
  surface through the accessibility tree;
- the vault bytes were ciphertext, not plaintext SQLite;
- vault and SQLite sidecar files were owner-only;
- closing and reopening reused the same vault file and exactly the same key;
- after the exact product keychain item was corrupted to malformed material,
  the malformed bytes were preserved and the non-destructive key-store copy
  appeared without a recovery action;
- byte-restoring the valid original key allowed the product to reopen; and
- no product process remained after harness cleanup.

Across products, Invest and Wellness did not share a native vault key. Their
exact keychain accounts remained
`ca.dutiva.dutiva_invest.secureStorage` and
`ca.dutiva.dutiva_wellness.secureStorage`.

## Mutation evidence

`/home/ubuntu/native-key-mutations.log`
SHA-256: `ba08288e196188b348d2d2a554202cedc55ef0beb88bfaf6ea88256f59a214bf`

Six targeted mutations were detected and the original files were restored
byte-exact:

1. weakening the exact 64-digit hexadecimal key shape;
2. removing the Linux Secret Service preflight;
3. treating malformed key material as absent so it can be overwritten;
4. removing Invest's key-store failure surface; and
5. removing process-group cleanup from the Linux runtime harness; and
6. making Library background opening require the legacy migration key again.

## Boundaries and remaining decisions

- No production deployment, production migration, merge, physical-device test
  or real member data access occurred.
- The exact plugin schema-name anomaly observed during inspection
  (`xdg:schema` rendered as `,`) is not claimed as a proven memory or pointer
  defect. The harness avoids depending on that schema name.
- Missing Linux scaffolds in products other than Invest and Wellness are not
  established as current defects.
- Android, iOS, macOS, Windows and physical Linux device evidence remain
  separate release-evidence gaps.
- This validation does not decide or implement production keychain custody.

## Final tree checks

Canonical full gates on the final source tree passed with rc 0 and
`== all gates passed`.

Log: `/home/ubuntu/gates-0190.log`
SHA-256: `0db5b18fbc2c2bb73f97f0616108919d36033b735ca2a5959acf1192c0f56966`

Controlled CI and the final commit hash are recorded on the linked issue
after push.
