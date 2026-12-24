import io, sys
sys.stdout.reconfigure(encoding='utf-8')
p = 'docs/adr/0025-one-marketing-site.md'
s = io.open(p, encoding='utf-8').read()

# 1. Update the Current reading marketing-amendment paragraph: the tagline is superseded same-day.
old_reading = """**Marketing amendment (2026-12-23, founder-approved):** the corporate
home uses “One record. Every function.” as the shared-store direction,
six equal view cards and first-class Personal navigation."""
new_reading = """**Marketing amendment (2026-12-23, founder-approved; repositioned the
same day):** the corporate home uses “Everything that matters, in good
order.” as the brand promise, six equal view cards and first-class
Personal navigation. The earlier “One record. Every function.” tagline
was superseded the same day: the architecture is evidence for the
promise, not the promise itself."""
assert s.count(old_reading) == 1
s = s.replace(old_reading, new_reading)

# 2. Append the repositioning amendment.
amendment = """
## Amendment — 2026-12-23 (editorial repositioning, founder-directed)

Same day, later direction: the brand positioning moves from the
architecture (“One record. Every function.”) to the value the
architecture serves.

- **Tagline.** “Everything that matters, in good order.” /
  “L’essentiel, en bon ordre.” The supporting line: thoughtfully
  designed tools for organizations and individuals, built in Canada,
  with privacy at their core. The tagline states the value; the shared
  store, the per-product accounts and the encryption are the evidence
  for it, and stay worded as direction and fact exactly as before.
- **Canonical product names everywhere.** The home's six cards use the
  names in docs/brand/product-names.md without invention: the “Core
  (Ops)” hybrid is gone; the card is Ops/Opérations. Novera is the
  marketing name in both languages in every current surface (the dated
  What's new entries keep the names their day used).
- **Navigation vocabulary.** The header's “Platform” becomes
  “Products”, matching the footer; “platform” stops being a marketing
  word for the product family.
- **Editorial standards.** Marketing copy across the site follows
  docs/NATURAL_LANGUAGE_COPY.md's spirit: no SaaS filler, no
  implementation detail presented as customer value, no absolute a fact
  sheet can't carry, French written as French rather than translated
  word for word. The shared store, one sign-in, universal offline use
  and statutory compliance are never stated as existing capabilities;
  direction wording stays until the architecture gates in ADR-0035 pass.
- The visual identity, pricing information architecture, availability
  states, entitlements and honest release status of the earlier
  amendment are unchanged.
"""
s = s.rstrip() + '\n' + amendment
io.open(p, 'w', encoding='utf-8', newline='\n').write(s)
print('ADR-0025 amended')
