# Canada-first financial foundation (P0)

This change adds a Canadian context to KindBudget while preserving the existing Firestore transaction schema and budgeting behaviour.

## Included
- A Canadian domain package: all 13 provinces/territories, CAD base formatting, English/French account types and account metadata, dated sales-tax and registered-plan statutory reference rules.
- Optional, owner-controlled province/territory setting. Empty means unknown; this setting is **not verified tax residence**. Existing profiles remain readable.
- A purchase preview for standard-rate tax (off by default). User must confirm place of supply and that the price excludes standard tax; the estimate cannot be directly recorded as an actual purchase or savings transfer. Enter the actual total and turn the estimate off to log.
- Canadian account reference list, not live registered accounts. TFSA/FHSA/RRSP reference figures are distinguished from personal room.
- French-Canadian decimal entry and translation resources for the new Canadian settings and sales-tax controls, as a localization foundation. The rest of the app still needs a full translation pass.
- Explicit Canadian instructions for the Coach and Smart Drop AI, with verified dated reference values in the Coach context when available; no personalized securities recommendations or invented contribution room.
- Replace US tax examples, mark tax-relevant transactions as flags for review, not confirmed deductions, and remove the inaccurate tax-savings estimate based on a user-chosen reserve percentage.
- CSV headers explicitly identify CAD. Downstream consumers of the old English CSV headers may need adjustment.

## Official source snapshots (verified 2026-12-19)
- [CRA standard sales tax rates](https://www.canada.ca/en/revenue-agency/services/tax/businesses/topics/gst-hst-businesses/charge-collect-which-rate/calculator.html)
- [CRA TFSA contribution room](https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/tax-free-savings-account/contributing/calculate-room.html)
- [CRA FHSA participation room](https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/first-home-savings-account/contributing-your-fhsa.html)
- [CRA RRSP deduction limit](https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/rrsps-related-plans/contributing-a-rrsp-prpp/contributions-affect-your-rrsp-prpp-deduction-limit.html)

Rules are explicitly bounded to calendar 2026; update and reverify tables for 2027 before displaying future estimates. Standard sales tax does not infer product taxability, exemptions, rebates, special taxes or actual place of supply. No personalized contribution room, tax return liability, benefit eligibility or currency conversion is computed.

## Deployment and acceptance
1. Run `./gradlew testDebugUnitTest` and Android Compose tests, including `CanadianFinanceTest`; validate French and English screens and large system font size.
2. Run the existing Firestore emulator tests, including optional, invalid and cross-user province checks.
3. Deploy updated Firestore rules before distributing the Android change.
4. On a legacy profile, verify the province initially shows not set and no tax is added automatically. Select Ontario and confirm CAD 100 becomes an estimated CAD 113 only after explicitly enabling standard sales tax. Confirm log/transfer are disabled for an estimate.
5. Confirm explicit tax-included prices are unchanged. Check Québec 9.975% QST and all other provinces. Outside the verified calendar year, show no estimate.
6. Validate French input `12,50` never becomes 1250; verify CAD formatting and source links on a device. Verify the account list is reference only.

## Follow-on (P1+)
- Persist actual registered accounts and a contribution/withdrawal/transfer ledger, with verified user-supplied room and tax-year boundaries.
- Continue Canadian tax modelling (federal/provincial brackets, payroll, credits, benefits, registered-account eligibility, filing deadlines); do not treat an estimate as liability.
- Add explicitly currency-aware transaction storage and imports with deterministic review gates. Prompt guidance is **not** a hard guarantee that an AI parser will recognize source currency or tax-document semantics.
- Full French UI and accessibility validation, investment education and benefit discovery.
- Consider legal/privacy review before release; Canadian education is not a registered securities advice service.
