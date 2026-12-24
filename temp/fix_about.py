import io, sys
sys.stdout.reconfigure(encoding='utf-8')
p = 'site/lib/pages/about.dart'
s = io.open(p, encoding='utf-8').read()
pairs = [
# 1. The universal-offline claim contradicts the security page's careful scoping:
# align with it ('what an app keeps on your device'), drop 'opens without a connection'.
(
    """      'Each app keeps an encrypted copy of your records on your device, so it opens without a connection.',
      'Chaque application garde une copie chiffrée de vos dossiers sur votre appareil : elle s’ouvre sans connexion.',""",
    """      'What an app keeps on your device sits in an encrypted database, and its key never leaves the device.',
      'Ce qu’une application garde sur votre appareil se trouve dans une base de données chiffrée, dont la clé ne quitte jamais l’appareil.',""",
),
# 2. 'Every app runs on Android and iOS' overstates availability for early previews;
# use the security page's careful framing.
(
    """      'Every app runs on Android and iOS, and in your browser as a web app you can install, all from the same code.',
      'Chaque application roule sur Android et iOS, et dans votre navigateur comme application Web à installer, à partir du même code.',""",
    """      'Each app is the same app on phones, computers and the web, built from one shared code, so nothing is rebuilt for each screen.',
      'Chaque application est la même sur les téléphones, les ordinateurs et le Web, construite à partir du même code : rien n’est refait pour chaque écran.',""",
),
# 3. Condense the spec-speak.
(
    """      'Amounts are exact decimals from end to end. Nothing is ever rounded by floating-point arithmetic.',
      'Les montants sont des décimales exactes du début à la fin. Rien n’est jamais arrondi par un calcul en virgule flottante.',""",
    """      'Amounts are exact decimals from end to end — never floating-point rounding.',
      'Les montants sont des décimales exactes du début à la fin — jamais d’arrondi en virgule flottante.',""",
),
# 4. 'promises' vs engagements: same word strength in both languages.
(
    """          'The same promises, in every app and on every plan.',""",
    """          'The same commitments, in every app and on every plan.',""",
),
# 5. Meta description distinct from the hero lead, aligned with the new positioning.
(
    """    'Dutiva Canada Inc. makes apps for Canadian organizations and for people, in English and '
        'French: assistants that do the legwork, and you decide how much. Founded in Ottawa in 2026.',
    // [FR self-authored]
    'Dutiva Canada Inc. conçoit des applications pour les organisations canadiennes et pour '
        'les personnes, en français et en anglais : des assistants qui font le gros du travail, '
        'et vous décidez jusqu’où. Fondée à Ottawa en 2026.',""",
    """    'Dutiva Canada Inc., Ottawa: thoughtfully designed tools for organizations and individuals, '
        'in English and French — what we make, what we hold to, how it’s built and the public record.',
    // [FR self-authored]
    'Dutiva Canada Inc., Ottawa : des outils soigneusement conçus pour les organisations et les '
        'particuliers, en français et en anglais — ce que nous concevons, ce à quoi nous tenons, '
        'comment c’est construit et le dossier public.',""",
),
]
for old, new in pairs:
    n = s.count(old)
    assert n == 1, (old[:60], n)
    s = s.replace(old, new)
io.open(p, 'w', encoding='utf-8', newline='\n').write(s)
print('about.dart ok')
