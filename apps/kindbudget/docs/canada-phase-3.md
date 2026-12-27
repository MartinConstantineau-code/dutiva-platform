# Canada-first phase 3: private document recognition and planning

Built on phases 1 and 2. Canadian rule/reference review: 2026-12-19.

## Changes and user experience

- Savings → Canadian planning: separate one-topic workspaces for document check, first-home/mortgage, retirement and investing education. Stable navigation, largest-text-friendly vertically scrolling layouts, no new bottom-bar destination, animation, celebration or risk score. Controls use native inputs, captions, meaningful status and ≥48 dp primary touch targets.
- Private document check: Android document picker reads one PDF, image or text file with existing local ML Kit OCR and PDF rendering; only possible form types retained in transient UI state, not filenames, contents, images, amounts or identifiers. No AI call or automatic transaction. It inspects at most the first five PDF pages, and OCR and title heuristics are fallible; absence of recognition is not assurance of safety. Cancel/back returns to the planning screen without persisting data.
- Detector: federal T4 variants (including CPP, OAS, EI, FHSA, RRSP and RRIF), T3/T5/T5007/T5008/T5013, T2201/T2202/T2125, common Quebec relevés, contribution receipts, tax notices, T1/TP-1 returns, registered account statements and likely sensitive tax data. Detection is bilingual and returns only enums. Smart Drop checks all extracted source chunks individually, including filename signals; the entire mixed batch pauses before AI sorting/auto-apply. Receipt scanning and its parser block detected documents before AI parsing. Coach file/screen attachments and high-confidence form pastes are locally checked before persistence/inference; general educational questions about tax slips are still permitted. The AI service has defense-in-depth checks. Opt-in Smart Drop auto-apply is now restricted to short, single-line explicitly pasted notes; files, shared content and longer or multiline notes must be reviewed, even when the detector does not recognize a form. Recognition does NOT guarantee every sensitive document will be caught; use the local-only checker for all private files. Other legacy import/AI features are not a full sensitive-data-loss-prevention system.
- Mortgage: annual nominal fixed rate compounded semi-annually, monthly principal+interest calculation; user manually enters purchase price, down payment, quoted rate and amortization (25 years prefilled, editable). Standard purchase down payment thresholds verified for 2026; no approval/qualification claim, no insurance premium estimate, no closing costs, tax, maintenance or housing affordability inference. Below minimum pauses estimate; above minimum with under 20% down displays a warning. For years outside 2026, only payment math is shown with current-rule warning and official link. Optional two-percentage-point comparison holds the original principal/amortization constant; not a renewal forecast or stress test. FHSA and HBP first-home reference links, plus official down payment, insurer/lender, stress test and term/amortization guidance.
- Retirement: target and user-entered known/estimated monthly gross resources (same retirement age/dollar basis). One combined CPP/QPP field avoids summing hypothetical maximums; OAS/GIS, employer pension, planned withdrawals, other resources. Blanks explicitly excluded; no tax, inflation, benefit eligibility/interaction, sustainable withdrawals or actual retirement income forecast. Links to CPP/QPP statements, OAS, GIS and official Canadian Retirement Income Calculator. No balance conflation.
- Investing guides: registered account vs investment, CRA qualified/prohibited investment rules, diversification and risk, costs, currency and tax treatment, CDIC vs CIPF, CSA registration and CIRO educational sources. No security selection, trade execution or personal recommendation. AI coach guidance now requests one manageable next action, no invented benefits/returns/eligibility.
- All new scenario inputs are ephemeral Compose state (not rememberSaveable, persistence, budget, analytics, or AI context). All new user-facing strings are paired en-CA/fr-CA; source pages may open in English, with language options on official sites. No new Firestore collection or migration.

## Sources reviewed

- FCAC down payment: https://www.canada.ca/en/financial-consumer-agency/services/mortgages/down-payment.html
- FCAC term vs amortization: https://www.canada.ca/en/financial-consumer-agency/services/mortgages/mortgage-terms-amortization.html
- Example Canadian fixed-rate mortgage terms (semi-annual nominal compounding): https://www.cibc.com/content/dam/cibc-public-assets/closingdocs/mortgage/bc/5453bc-set-of-standard-charge-mortgage-terms_Version_A.pdf
- OSFI uninsured mortgage MQR: https://www.osfi-bsif.gc.ca/en/supervision/financial-institutions/banks/minimum-qualifying-rate-uninsured-mortgages
- CRA HBP / FHSA interaction: https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/rrsps-related-plans/what-home-buyers-plan.html
- CRA slips: https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/about-your-tax-return/tax-return/completing-a-tax-return/tax-slips.html
- Revenu Québec slips: https://www.revenuquebec.ca/en/businesses/rl-slips-and-summaries/rl-slips/
- Canadian retirement calculator: https://www.canada.ca/en/services/benefits/publicpensions/cpp/retirement-income-calculator.html
- CPP estimate: https://www.canada.ca/en/services/benefits/publicpensions/cpp/amount.html
- QPP statement: https://www.retraitequebec.gouv.qc.ca/en/citizens/work/your-job-quebec-pension-plan/statement-participation
- OAS: https://www.canada.ca/en/services/benefits/publicpensions/old-age-security/eligibility.html
- GIS: https://www.canada.ca/en/services/benefits/publicpensions/old-age-security/guaranteed-income-supplement/eligibility.html
- CRA qualified investments: https://www.canada.ca/en/revenue-agency/services/tax/technical-information/income-tax/income-tax-folios-index/series-3-property-investments-savings-plans/series-3-property-investments-savings-plan-folio-10-registered-plans-individuals/income-tax-folio-s3-f10-c1-qualified-investments-rrsps-resps-rrifs-rdsps-tfsas.html
- CIRO learning: https://www.ciro.ca/office-investor/investing-basics
- CIRO diversification: https://www.ciro.ca/office-investor/investing-basics/why-diversify-your-portfolio
- CIRO fees: https://www.ciro.ca/office-investor/investing-basics/fees-and-costs
- CDIC: https://www.cdic.ca/depositors/whats-covered/
- CIPF: https://www.cipf.ca/cipf-coverage/about-cipf-coverage
- CSA national registration: https://info.securities-administrators.ca/nrsmobile/nrssearch.aspx?lang=EN

## Validation and follow-up

New pure-domain JUnit cases cover all down payment boundaries, 0% interest, nominal semi-annual mortgage payment math, invalid input, retirement blanks/targets and bilingual document types, mixed batch, coach paste and false-positive cases. No live document is included. Build with the configured Android SDK, run Gradle and phase 2 Firestore tests. Test OCR with synthetic forms and instrument the importer to prove no cloud request for detected slips; manually test TalkBack, large text, dark theme, French locale, keyboard accessibility, screen rotations, cancellation and offline local check. Before production, test false negatives with real-world scan layouts and additional PDF pages. Consider dedicated long-term document storage only with explicit consent, encryption and deletion/export controls; do not store sensitive files in this phase.

This does not implement a full tax engine, actual lender quotes, personal pension entitlements or investment advisory services.
