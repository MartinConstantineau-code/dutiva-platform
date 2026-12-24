import io, sys
sys.stdout.reconfigure(encoding='utf-8')
p = 'site/lib/site.dart'
s = io.open(p, encoding='utf-8').read()
old = """  static const socialAlt = Msg(
    'Dutiva: Canadian software for organizations and individuals',
    'Dutiva : logiciels canadiens pour les organisations et les particuliers',
  ); // [FR self-authored]"""
new = """  static const socialAlt = Msg(
    'Dutiva — Everything that matters, in good order. For organizations and individuals.',
    'Dutiva — L’essentiel, en bon ordre. Pour les organisations et les particuliers.',
  ); // [FR self-authored]"""
assert s.count(old) == 1, s.count(old)
io.open(p, 'w', encoding='utf-8', newline='\n').write(s.replace(old, new))
print('socialAlt updated')
