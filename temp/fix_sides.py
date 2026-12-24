import io, sys
sys.stdout.reconfigure(encoding='utf-8')
p = 'site/lib/pages/sides.dart'
s = io.open(p, encoding='utf-8').read()
pairs = [
# 'your money' overstates an informational journal's scope; 'investments' is accurate.
(
    """        'Apps for your wellbeing, your money, your files and your next job.',
        'Des applications pour votre mieux-être, votre argent, vos fichiers et votre prochain '
            'emploi.',""",
    """        'Apps for your wellbeing, your investments, your files and your next job.',
        'Des applications pour votre mieux-être, vos placements, vos fichiers et votre prochain '
            'emploi.',""",
),
# 'keeps what you put in it to itself' is awkward; say it plainly.
(
    """          'Each one works in English and French, has its own account and keeps what you put '
              'in it to itself.',
          // [FR self-authored]
          'Chacune est en français et en anglais, a son propre compte et garde pour elle ce '
              'que vous y mettez.',""",
    """          'Each one works in English and French, with its own account and its own records — '
              'nothing passes from one to another unless you send it.',
          // [FR self-authored]
          'Chacune est en français et en anglais, avec son propre compte et ses propres '
              'dossiers : rien ne passe de l’une à l’autre sans que vous l’envoyiez.',""",
),
]
for old, new in pairs:
    n = s.count(old)
    assert n == 1, (old[:60], n)
    s = s.replace(old, new)
io.open(p, 'w', encoding='utf-8', newline='\n').write(s)
print('sides ok')
