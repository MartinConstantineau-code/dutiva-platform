# Canada-first phase 2: registered plans and regional references

Built on phase 1. Verified source reference date: 2026-12-19.

## User experience

- Savings → Registered accounts. One plan type at a time; freely switch TFSA/CELI, FHSA/CELIAPP or RRSP/REER.
- Manual nicknames only; no account numbers, connection to financial institutions, balance forecasts or brokerage activity. Multiple accounts share a plan-type contribution-room check.
- A dated, personally checked **unused** room amount is required; no statutory maximum is treated as personal room.
- Ordinary contributions and direct RRSP-to-FHSA transfers consume room. Ordinary TFSA/RRSP withdrawals and true same-type direct transfers never add room today. FHSA withdrawals, special activities and early-year RRSP contributions require a new check.
- Current calendar year only: no automatic carry-forward, no lifetime/deduction calculation, no automated CRA eligibility or residency determination. On/earlier-than-check-date entry and entry deletion atomically clear the affected check; the user reconfirms the amount.
- No estimate or mutation while records are cached or have pending writes. A write timed out may later sync: never automatically retry; inspect records first.
- Reading history is optional; no animation, rewards, deadlines, guilt, colour-only status, or distracting new nav tab. Touch targets ≥48 dp on main actions. Native labels and polite live-region feedback; dictionaries in en-CA and fr-CA.
- Settings → Canadian finance has optional statutory marginal income-tax bracket reference (federal + all 13 jurisdictions, separately displayed, never combined into actual tax). Tax residence is independently specified; input is ephemeral, not profile data. Rates only for 2026, fail closed for current-year lookup in later years until verified; explicitly labeled 2026 historical reference remains available for filing. Quebec rate sourced directly from Revenu Québec. No credits, surtax, Quebec abatement, payroll deductions or tax-return estimate.
- Optional disability-benefit resource section: DTC, RDSP (grant/bond and withdrawal cautions), Canada Disability Benefit, Benefits Finder; no eligibility claims, medical details, or inferred disability status.

## Architecture and deployment

- Single Firestore query on `users/{uid}/registeredFinance`, owner-only rules, immutable account and activity entries, replaceable dated room documents (`room_TFSA`, `room_FHSA`, `room_RRSP`). Creation validates entry account type and reference. No extra fields, arbitrary account types or fractional cents. Strict ISO date shape in rules; Kotlin additionally validates calendar dates and prohibits future entries.
- Sensitive amounts in integer Canadian cents; no bank credentials, SIN, diagnoses, or automatic AI-context inclusion. User-initiated screen sharing may expose visible data, so avoid sharing these screens. No automatic impact on budget, cash flow, savings jars or safe-to-spend. Firestore cache behavior follows the existing application; no claim of end-to-end encryption.
- Deploy updated Firestore rules **before** enabling this UI; existing owner collections and rules unchanged. Test account creation, record editing/removal, concurrent refresh, sync and cross-user access against the emulator/staging project. Deleting records with a privileged backend or malicious owner client can bypass UI consistency checks; the estimator is not authoritative even with server confirmation.
- Future work: review account closure/non-resident/spousal, pension and HBP/LLP cases; full account/data deletion and export; RDSP direct tracking; optional document imports; native date picker instead of ISO text entry; financial professional review and usability testing with neurodivergent people.

## Official rule references (checked December 19, 2026)

- TFSA withdrawals: https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/tax-free-savings-account/withdraw.html
- FHSA participation and re-participation: https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/first-home-savings-account/contributing-your-fhsa.html
- FHSA transfer distinctions: https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/first-home-savings-account/withdrawals-transfers-out-your-fhsas.html
- RRSP deduction limit: https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/rrsps-related-plans/contributing-a-rrsp-prpp/contributions-affect-your-rrsp-prpp-deduction-limit.html
- 2026 brackets: https://www.canada.ca/en/revenue-agency/services/tax/individuals/tax-rates-brackets/current-year.html
- Quebec: https://www.revenuquebec.ca/en/citizens/income-tax-return/completing-your-income-tax-return/income-tax-rates/
- RDSP: https://www.canada.ca/en/employment-social-development/programs/disability/savings.html
- DTC: https://www.canada.ca/en/revenue-agency/services/tax/individuals/segments/tax-credits-deductions-persons-disabilities/disability-tax-credit/eligible-dtc.html
- Canada Disability Benefit: https://www.canada.ca/en/services/benefits/disability/canada-disability-benefit/eligibility.html
- Benefits Finder: https://www.canada.ca/en/services/benefits/finder.html

## Verification checklist

- Domain unit tests for exact-cent parsing, personal room, multi-account totals, dates, transfers and special events, all regional brackets, and expiry.
- Firestore emulator tests for owner isolation, invalid data, immutable activities, and removal.
- Manual UI acceptance: start without accounts; add a nickname; confirm room; log contribution; switch plan; log a historical item and confirm that the old room check vanishes; clear an entry; rotate at 200% font scale; French locale; TalkBack; dark mode; airplane mode; app restart; account switch; time-zone and year rollover.
- No production rules or app deployment performed. Run Gradle and rules tests in configured Android/Firebase environment before merge.
