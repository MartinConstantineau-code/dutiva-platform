import io
p = 'docs/adr/0025-one-marketing-site.md'
s = io.open(p, encoding='utf-8').read()
old = "- **Editorial standards.** Marketing copy across the site follows\n  docs/NATURAL_LANGUAGE_COPY.md's spirit: no SaaS filler, no\n  implementation detail presented as customer value, no absolute a fact\n  sheet can't carry, French written as French rather than translated\n  word for word."
new = "- **Editorial standards.** Marketing copy across the site: no SaaS\n  filler, no implementation detail presented as customer value, no\n  absolute a fact sheet can't carry, French written as French rather\n  than translated word for word."
assert s.count(old) == 1
io.open(p, 'w', encoding='utf-8', newline='\n').write(s.replace(old, new))
print('reference fixed')
