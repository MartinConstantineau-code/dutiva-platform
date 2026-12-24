import io, sys
sys.stdout.reconfigure(encoding='utf-8')
p = 'site/lib/pages/home.dart'
s = io.open(p, encoding='utf-8').read()
old = "'Des outils soigneusement conçus pour les organisations et les particuliers, bâtis au Canada avec la vie privée au cœur de leur conception : RH, communications, opérations, sécurité, mieux-être, carrières, placements et fichiers personnels, en français et en anglais.',"
new = "'Des outils soigneusement conçus pour les organisations et les particuliers, bâtis au Canada, la vie privée au cœur de leur conception : RH, communications, opérations, sécurité, mieux-être, carrières, placements et fichiers personnels.',"
assert s.count(old) == 1, s.count(old)
io.open(p, 'w', encoding='utf-8', newline='\n').write(s.replace(old, new))
print('fr description trimmed')
