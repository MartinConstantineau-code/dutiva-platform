import io, re, glob, sys
sys.stdout.reconfigure(encoding='utf-8')
out = []
for f in glob.glob('site/lib/**/*.dart', recursive=True):
    src = io.open(f, encoding='utf-8').read()
    # letter+colon+letter/space inside what looks like prose (preceded by French-ish words)
    for m in re.finditer(r"[a-zàâäçéèêëîïôöùûü]:(?=[ ’'A-ZÉÀ])", src):
        ctx = src[max(0, m.start()-40):m.end()+12].replace('\n', ' | ')
        if re.search(r'(vous|une|des|les|aux|est|que |qui |pour|dans|avec|après|omment|valide|lassé|uvee|ossier|rench|uibe|rrep|ssin|exemple|objet|suivi|connexion|registre)', ctx, re.I):
            out.append((f.split('/')[-1], ctx.strip()))
seen = set()
for f, c in out:
    if c in seen: continue
    seen.add(c)
    print(f, '::', c)
print('count:', len(seen))
