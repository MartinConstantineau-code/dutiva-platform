import io, sys
sys.stdout.reconfigure(encoding='utf-8')

def fix(path, pairs):
    s = io.open(path, encoding='utf-8').read()
    for old, new in pairs:
        n = s.count(old)
        assert n == 1, (path, old[:50], n)
        s = s.replace(old, new)
    io.open(path, 'w', encoding='utf-8', newline='\n').write(s)
    print('ok', path)

fix('site/lib/pages/mocks.dart', [
    ("'Préavis après 3 ans?'", "'Préavis après 3 ans ?'"),
    ("'Comment allez-vous?'", "'Comment allez-vous ?'"),
    ("'Mira : l’écrire?'", "'Mira : l’écrire ?'"),
])
fix('site/lib/pages/product_previews.dart', [
    ('"Comment vous sentez-vous?"', '"Comment vous sentez-vous ?"'),
    ('"Qu’est-ce qui me ferait changer d’avis?"', '"Qu’est-ce qui me ferait changer d’avis ?"'),
])
fix('site/lib/pages/security.dart', [
    ("'Vous avez trouvé un problème?'", "'Vous avez trouvé un problème ?'"),
])
fix('site/lib/pages/sides.dart', [
    ("'Vous dirigez aussi une organisation?'", "'Vous dirigez aussi une organisation ?'"),
    ("'Vous cherchez quelque chose pour vous?'", "'Vous cherchez quelque chose pour vous ?'"),
])
fix('site/lib/pages/support.dart', [
    ("'Accès bloqué ou question de facturation?", "'Accès bloqué ou question de facturation ?"),
    ("s’applique? — Outil gratuit", "s’applique ? — Outil gratuit"),
])
