import io, sys
sys.stdout.reconfigure(encoding='utf-8')
p = 'site/lib/pages/changes.dart'
s = io.open(p, encoding='utf-8').read()
old = """    Msg('One platform, clearer pricing', 'Une plateforme, des tarifs plus clairs'),
    Msg(
      'A new home puts every view on equal footing. Personal remains easy to find. Each product has a pricing page, with plan differences and the full comparison.',
      'La nouvelle page d’accueil met chaque vue sur un pied d’égalité. L’espace personnel reste facile à trouver. Chaque produit a une page de tarifs, avec les différences et la comparaison complète.',
    ),"""
new = """    Msg('A new tagline, clearer pricing', 'Une nouvelle accroche, des tarifs plus clairs'),
    Msg(
      'The home has new words — Everything that matters, in good order — and presents the products side by side, with personal uses easy to find. Each product now has its own pricing page, with plan differences and the full comparison.',
      'L’accueil a de nouveaux mots — L’essentiel, en bon ordre — et présente les produits côte à côte, les usages personnels bien en évidence. Chaque produit a maintenant sa propre page de tarifs, avec les différences et la comparaison complète.',
    ),"""
assert s.count(old) == 1, s.count(old)
io.open(p, 'w', encoding='utf-8', newline='\n').write(s.replace(old, new))
print('changes entry revised')
