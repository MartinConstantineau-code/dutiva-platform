# KindBudget

KindBudget is a personal Android budgeting and financial-planning app designed around a calm,
low-stimulation experience. It uses Jetpack Compose, Kotlin and Firebase, and is intentionally
not a bank, broker, tax-filing service or automated financial adviser.

## Product guide

- **Today** — a daily budget estimate and one contextual next action. Expand details or other
  tools only when needed.
- **Activity** — spending, income, refunds and budget categories.
- **Goals** — savings, debts and contribution tracking.
- **Insights** — retrospective spending patterns, exports and a link to **Plan ahead**.
- **Coach** — optional assistance; plans and registered contribution records stay out of the
  new forecast workflow's AI context.

**Plan ahead** (Phase 7) is available from Today → Other tools, or Insights → Plan ahead.
Enter a starting cash amount and dated assumptions to explore the next 7, 30 or 60 days.
A plan is not a transaction: nothing is transferred, paid, invested or added to the recorded
monthly budget. The preview is only as complete as the entered assumptions.

## Local-first AI and speech

Voice capture requests Android's offline recognizer when available. Simple spending notes and
receipts with an explicit final-total line are parsed on-device first; Firebase AI remains the
fallback for ambiguous language, complex receipts, document scanning and coach replies. The
current production local-owner path uses a SQLCipher-encrypted Room document store, mutation
outbox and device-local identity for core budgeting workflows. Google sign-in and Firestore
remain a separate cloud-owner path; local-owner portable encrypted backup/restore is available.
A tested `dosync/1` object-sync foundation now provides encrypted immutable operation batches,
exact retry, atomic transaction-group application, conflict preservation and vault-boundary
owner linking, plus a Google Drive object-storage adapter with just-in-time OAuth authorization
support. Local-owner devices can explicitly create or join an encrypted sync vault and run manual
sync; automatic background sync, device revocation and conflict-resolution UI are not enabled yet.
Real-account Drive validation requires the OAuth setup in `docs/google-drive-sync-setup.md`.
See `docs/local-first-architecture.md` for the current degradation boundaries.

## Developer documentation

| Phase | Documentation |
| --- | --- |
| 1 | [Canadian foundation](docs/canada-phase-1.md) |
| 2 | [Registered accounts and regional references](docs/canada-phase-2.md) |
| 3 | [Private Canadian planning tools](docs/canada-phase-3.md) |
| 4 | [Personal-first experience](docs/personal-first-phase-4.md) |
| 5 | [Payday and bill workflows](docs/personal-workflows-phase-5.md) |
| 6 | [Daily-use reliability and recovery](docs/personal-reliability-phase-6.md) |
| 7 | [Forecasts, dated plans and goal pacing](docs/personal-forecast-phase-7.md) |
| Local-first architecture | [Local-first account/data architecture](docs/local-first-architecture.md) |
| Google Drive sync | [Google Drive provider setup](docs/google-drive-sync-setup.md) |
| UI | [Calm design and accessibility guide](docs/design-guide.md) |

## Project structure

- `app/src/main/java/com/example/finance/`: pure financial domain calculations.
- `app/src/main/java/com/example/data/`: owner-scoped Firebase repositories, local-first core
  repository contract and records.
- `app/src/main/java/com/example/ui/`: Compose screens, interaction policy and theme.
- `app/src/main/res/values*/`: English and Canadian French strings and resources.
- `firestore.rules` / `firebase-blueprint.json`: access rules and data schema.
- `app/src/test/` / `firestore.test.js`: Kotlin and Firestore rules regression coverage.
- `scripts/`: static consistency checks.

## Firebase setup

`app/google-services.json` is intentionally not committed. Copy `app/google-services.json.example`
to `app/google-services.json` and fill in the values from a dedicated Firebase **test** project,
or download the generated file from Firebase Console → Project settings → Your Android app.
Use the same test project for Authentication, Firestore, App Check and Firebase AI. Never commit
the filled file, production credentials, debug keystores or real financial records. The app compiles
without the file so unit tests and static validation can run, but sign-in and live sync require it.

## Local validation

Use JDK 21 for Android/Robolectric validation, Android SDK platform 37.2, Node for the rules
harness, and JDK 25 or newer for the current Firebase emulator runtime. On a fresh Linux machine,
`./scripts/setup-devin-env.sh` installs those toolchains and the Android SDK packages locally.
Do not put real financial records or secrets in fixtures.

```sh
python scripts/check-personal-ui.py
python scripts/check-coach.py
python scripts/check-payday-plan.py
python scripts/check-reliability.py
python scripts/check-forecast.py
./gradlew testDebugUnitTest assembleDebug lintDebug
./gradlew connectedDebugAndroidTest   # with a booted emulator/device; covers SQLCipher migration/recovery and encrypted local backup restoration
node --check firestore.test.js
npm install
npm run test:firestore
npm run test:shared-repository
```

`test:shared-repository` runs the Firestore/local core-behavior suite against the Auth and
Firestore emulators. firebase-tools currently requires a JDK 25 runtime for the emulator
process (`EMULATOR_JAVA_HOME` or `JAVA25_HOME`); the Gradle child process uses
`GRADLE_JAVA_HOME`/`JAVA21_HOME` or `~/tools/jdk21`.

Validate with a synthetic account, then test on an Android device; do not publish Phase 7 to a
production backend before the new rules and tests have been verified.

In Android Studio, open `TodayPreview.kt` or the previews in `PersonalForecastScreen.kt` to
inspect light, dark and large-text samples without authentication or actual financial data.
The previews are source-level aids, not proof of rendered accessibility.

Phase 7 source changes have passed static validation, APK compilation, unit tests, Android
lint and Firestore emulator rules tests in branch validation. Production Firebase behavior,
real-device rendering and accessibility validation still require a configured test project
and device.
