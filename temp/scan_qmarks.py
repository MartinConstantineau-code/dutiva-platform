import io, re, glob, sys
sys.stdout.reconfigure(encoding='utf-8')
hits = []
for f in glob.glob('site/lib/**/*.dart', recursive=True):
    src = io.open(f, encoding='utf-8').read()
    for m in re.finditer(r"[a-zàâäçéèêëîïôöùûü]\?(?=[\"'’\) ,.\n])", src):
        ctx = src[max(0, m.start()-48):m.end()+15].replace('\n', ' | ')
        head = src[max(0, m.start()-12):m.start()]
        if re.search(r'(Object|String|bool|int|List|Map|num|double|void|final|var|dynamic)\b\W*$', head):
            continue
        hits.append((f, ctx))
seen = set()
out = []
for f, ctx in hits:
    key = ctx.strip()
    if key in seen: continue
    seen.add(key)
    # only show contexts that look like French (contain a French word or accent)
    if re.search(r'(vous|Vous|une|des|les|aux|est|que|qui|pour|dans|avec|être|après|comment|Comment|Préavis|problème|organisation|facturation|applique|écrire|allez|cherche|dirigez|avis|sentez)', ctx):
        out.append((f.split('/')[-1], key))
for f, key in out:
    print(f, '::', key)
print('french-looking distinct:', len(out))
