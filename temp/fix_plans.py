import io, sys
sys.stdout.reconfigure(encoding='utf-8')
p = 'site/lib/pages/pricing.dart'
s = io.open(p, encoding='utf-8').read()
old = """            'Paid plans are for when you need more: more people, more storage or more of the '
                'assistant running on our servers. Prices are in Canadian dollars, before tax, and '
                'paying for a year gets you two months free.',
            'Les forfaits payants servent quand il vous en faut plus : plus de personnes, plus de '
                'stockage, ou plus de l’assistant sur nos serveurs. Les prix sont en dollars '
                'canadiens, avant taxes, et payer à l’année vous donne deux mois gratuits.',"""
new = """            'Paid plans are for when you need more: more people, more storage or more assistant '
                'replies. Prices are in Canadian dollars, before tax, and paying for a year gets '
                'you two months free.',
            'Les forfaits payants servent quand il vous en faut plus : plus de personnes, plus de '
                'stockage ou plus de réponses de l’assistant. Les prix sont en dollars canadiens, '
                'avant taxes, et payer à l’année vous donne deux mois gratuits.',"""
assert s.count(old) == 1
io.open(p, 'w', encoding='utf-8', newline='\n').write(s.replace(old, new))
print('plans hero refined')
