# Phase 4 — Martin's personal-first KindBudget

## Decision
The confirmed preference is **minimal focus view with one next action**. Personal usability comes before public-market scope. Focus is the default for new users and existing profiles that lack the new optional personal home preference. Explicitly selecting the full overview persists that choice. The legacy focus field is mirrored for compatibility. Existing recorded income, account room, transactions, categories and goals are not reset. New profiles no longer assume a $2,400 budget; optional starter categories and savings goals require active selection.

## Interaction design
- Home presents one daily budget estimate (or a no-plan state), one primary action, a deliberately expandable calculation and secondary tools. No default reward chip, large gradients or dashboard wall.
- Next action order: urgent reminders, missing/invalid monthly plan, negative remaining plan, log a transaction. No new AI scoring or diagnosis inference.
- Budget estimates use existing recorded values, not live bank balances or CRA data. The optional breakdown identifies reserves and net spending. Purchase preview stops suggesting an amount fits without a configured plan.
- The full overview retains category cues, savings, paused purchases, recent activity, optional reward/check-in visuals and history. Frequent-entry buttons require confirmation, and undo remains accessible.
- Settings first show home preferences and budget controls. Animations are opt-in; low-stimulation mode suppresses celebration overlays. A separate subdued dark palette respects dark theme and low stimulation together. Existing earned tokens are retained.
- Navigation uses adaptive labels, a section menu when narrow or enlarged, no tab crossfade, and saved per-tab state. Activity defaults to the log, with voice and export actions in the content rather than an overlapping floating button. Existing Canadian registered-account and planning tools remain inside Savings.
- New interface strings are paired in English and Canadian French; pre-existing screens still require a broader localization audit. Canada tax rules and account tracking from phases 1–3 are preserved.

## Deployment order
1. Apply phase 4 after phases 1–3, or apply the cumulative patch on the original repository baseline.
2. Review changes, especially privacy and Firebase rules, in an isolated branch. **Deploy updated Firestore rules before releasing the updated client**; old rules reject the two new preference fields.
3. Run `python scripts/check-personal-ui.py`, `./gradlew :app:testDebugUnitTest :app:assembleDebug`, and the Firestore emulator rules suite.
4. Test on a real Android phone before using it for daily budgeting.

## Acceptance checklist (device checks still pending)
- Fresh and upgraded profiles open in Focus; full overview toggle survives restarting the app; older financial entries remain unchanged.
- At 100%, 130%, and 200% Android font size with each in-app text scale, check 320dp/narrow phone, normal phone and tablet. No truncation of daily amount, navigation labels, section controls or essential actions. Check keyboard in setup and settings.
- English and fr-CA: verify date, dollar amounts, decimal parsing, labels, and screen-reader pronunciation; no fake balance before the budget is set.
- Verify the four next-action states separately. The budget setup action opens the budget accordion directly; overspending opens the transaction log. No fabricated values.
- Switch TalkBack on; check heading navigation, touch targets of at least 48dp, action labels, switch state, selected section and hardware/back navigation. Ensure color alone does not convey required information.
- Check light/dark for all palettes and low stimulation. Celebration feedback is off by default, opt-in, and suppressed in low stimulation. Verify no automatic motion when switching tabs.
- Open full overview and check that bill review, quick log, voice entry, file import, purchase preview, check-in, planning, history and registered accounts remain reachable. Test confirmations, undo/redo, and Firebase-denied write feedback.
- No preview claims purchase affordability or actual cash availability using an unset monthly plan.
- Verify owner edits of FOCUS/DETAIL and Boolean reward preference; malformed or cross-user writes denied.

## Validation performed here
Static checks verify 104 text-role contrast pairs (all at least 4.5:1) and eight nondecorative outline contrasts (at least 3:1), plus matching translated resource keys/placeholders. Kotlin policy tests and Firestore rules tests are included. Gradle could not download its distribution in this environment, so APK compilation, unit tests, emulator tests and real-screen rendering remain unverified.
