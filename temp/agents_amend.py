import io, sys
sys.stdout.reconfigure(encoding='utf-8')
p = 'site/AGENTS.md'
s = io.open(p, encoding='utf-8').read()
old = """## Marketing amendment (2026-12-23)

The founder approved the store-first landing direction and Personal as a
first-class scope. The current production copy must qualify future-state
claims until ADR-0002 / ADR-0035 and the implementation support a shared
store, one identity and the promised access/sync/output behavior. Core is
the target view linked to the still-named Ops product. Keep its current
route. The home uses a single compact shared development notice derived
from the product stages; the full product pages retain their chips."""
new = """## Marketing amendment (2026-12-23, repositioned the same day)

The founder approved the ecosystem landing and Personal as a first-class
scope, then directed the editorial repositioning the same day: the brand
promise is **Everything that matters, in good order.** / **L’essentiel,
en bon ordre.** — the value; the shared store, one sign-in and the rest
of the architecture are its evidence, worded as direction, never as the
promise itself. The current production copy must qualify future-state
claims until ADR-0002 / ADR-0035 and the implementation support a shared
store, one identity and the promised access/sync/output behavior. The
product cards carry the canonical names of docs/brand/product-names.md
(Ops, never a hybrid); keep every current route. The home uses a single
compact shared development notice derived from the product stages; the
full product pages retain their chips."""
assert s.count(old) == 1, s.count(old)
s = s.replace(old, new)

# Also update the 'store-first' description in the body of the doc.
old2 = """**Editorial product previews** (`lib/pages/product_previews.dart`) open all eight product pages and the founder-approved corporate home is text-led and store-first, with six peer view cards and a prominent Personal section."""
new2 = """**Editorial product previews** (`lib/pages/product_previews.dart`) open all eight product pages and the founder-approved corporate home is text-led and value-first, with six peer product cards and a prominent Personal section."""
assert s.count(old2) == 1, ('old2', s.count(old2))
s = s.replace(old2, new2)

# And the 'Held since the 2026-11-30 audit' line mentioning 'six equally prominent views'
old3 = "- **The corporate home** presents the Dutiva parent brand, six equally prominent views, explicit shared-store direction, Personal as first-class navigation and section, all eight distinct product routes and the full company footer."
new3 = "- **The corporate home** presents the Dutiva parent brand, six equally prominent product cards, the shared-store direction stated as a goal, Personal as first-class navigation and section, all eight distinct product routes and the full company footer."
assert s.count(old3) == 1, ('old3', s.count(old3))
s = s.replace(old3, new3)

io.open(p, 'w', encoding='utf-8', newline='\n').write(s)
print('site/AGENTS.md updated')
