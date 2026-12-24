"""Remap the marketing names to the founder's French-first suite (2026-12-24):

People -> Personnel, Wellbeing -> Santé, Voice -> Communication,
Talent -> Carrières, Core -> Gestion, Wealth -> Investissement,
Oversight -> Contrôle, Archive stays Archive.

Product references become the new short forms; domain artifacts
(press releases, press kit, wellness action plan) are untouched.
Dated changelog entries are history and are never rewritten.
"""

import glob
import io

BASE = 'c:/Users/Marti/src/dutiva-platform/site/'


def edit(path, pairs, required=True):
    src = io.open(path, encoding='utf-8').read()
    misses = []
    for old, new in pairs:
        if old not in src:
            if required:
                misses.append(old[:70])
        else:
            src = src.replace(old, new)
    io.open(path, 'w', encoding='utf-8').write(src)
    print(path.split('/')[-1], 'MISSED:' if misses else 'ok', misses if misses else '')


# ---------- 1. products.dart: the canonical name fields ----------
edit(BASE + 'lib/products.dart', [
    ("name: Msg.same('Dutiva People'),", "name: Msg.same('Dutiva Personnel'),"),
    ("name: Msg.same('Dutiva Wealth'),", "name: Msg.same('Dutiva Investissement'),"),
    ("name: Msg.same('Dutiva Wellbeing'),", "name: Msg.same('Dutiva Santé'),"),
    ("name: Msg.same('Dutiva Voice'),", "name: Msg.same('Dutiva Communication'),"),
    ("name: Msg.same('Dutiva Core'),", "name: Msg.same('Dutiva Gestion'),"),
    ("name: Msg.same('Dutiva Oversight'),", "name: Msg.same('Dutiva Contrôle'),"),
    ("name: Msg.same('Dutiva Talent'),", "name: Msg.same('Dutiva Carrières'),"),
    # comments
    ("/// What Voice, Core and Oversight keep: since 2026-11-28 each runs on its own",
     "/// What Communication, Gestion and Contrôle keep: since 2026-11-28 each runs on its own"),
])

# ---------- 2. full-name remap across lib/ except changes.dart ----------
full = [
    ('Dutiva People', 'Dutiva Personnel'),
    ('Dutiva Wellbeing', 'Dutiva Santé'),
    ('Dutiva Voice', 'Dutiva Communication'),
    ('Dutiva Talent', 'Dutiva Carrières'),
    ('Dutiva Core', 'Dutiva Gestion'),
    ('Dutiva Wealth', 'Dutiva Investissement'),
    ('Dutiva Oversight', 'Dutiva Contrôle'),
]
total = 0
for f in glob.glob(BASE + 'lib/**/*.dart', recursive=True):
    if f.endswith('changes.dart') or f.endswith('products.dart'):
        continue
    src = io.open(f, encoding='utf-8').read()
    n = 0
    for old, new in full:
        c = src.count(old)
        if c:
            src = src.replace(old, new)
            n += c
    if n:
        io.open(f, 'w', encoding='utf-8').write(src)
        print(f.split('/')[-1], 'full-name remap:', n)
        total += n
print('full-name total:', total)

# ---------- 3. short forms left by the English-named batch ----------
edit(BASE + 'lib/pages/home.dart', [
    ("Yes. Wellbeing, Wealth, Archive and Talent are made for you personally",
     "Yes. Santé, Investissement, Archive and Carrières are made for you personally"),
    ("Oui. Wellbeing, Wealth, Archive et Talent sont conçus pour vous",
     "Oui. Santé, Investissement, Archive et Carrières sont conçus pour vous"),
    ("Can my employer read my Wellbeing journal?", "Can my employer read my Santé journal?"),
    ("Mon employeur peut-il lire mon journal Wellbeing ?", "Mon employeur peut-il lire mon journal Santé ?"),
    ("offers Wellbeing to its people", "offers Santé to its people"),
    ("offre Wellbeing à son personnel", "offre Santé à son personnel"),
])

edit(BASE + 'lib/pages/security.dart', [
    ("Dutiva Personnel, Talent and Archive keep their copy", "Dutiva Personnel, Carrières and Archive keep their copy"),
    ("Dutiva Personnel, Talent et Archive gardent leur copie", "Dutiva Personnel, Carrières et Archive gardent leur copie"),
    ("'Dutiva Personnel and Talent, Wellbeing, Wealth, Voice, Core and Oversight. Archive keeps '",
     "'Dutiva Personnel and Carrières, Santé, Investissement, Communication, Gestion and Contrôle. Archive keeps '"),
    ("'une base de données au Canada : Dutiva Personnel et Talent, Wellbeing, Wealth, '\n",
     "'une base de données au Canada : Dutiva Personnel et Carrières, Santé, '\n"),
    ("'Voice, Core et Oversight. Archive garde vos fichiers sur votre '",
     "'Investissement, Communication, Gestion et Contrôle. Archive garde vos fichiers sur votre '"),
    ("The pages of Dutiva Personnel, Talent and Archive run only scripts",
     "The pages of Dutiva Personnel, Carrières and Archive run only scripts"),
    ("Les pages de Dutiva Personnel, Talent et Archive n’exécutent que des scripts",
     "Les pages de Dutiva Personnel, Carrières et Archive n’exécutent que des scripts"),
])

edit(BASE + 'lib/pages/sides.dart', [
    ("const Msg('Sign up for Wellbeing', 'S’inscrire à Wellbeing')", "const Msg('Sign up for Santé', 'S’inscrire à Santé')"),
    ("Msg('If your employer offers Wellbeing', 'Si votre employeur offre Wellbeing')",
     "Msg('If your employer offers Santé', 'Si votre employeur offre Santé')"),
    ("'Mira in Wellbeing and Tally in Wealth can write drafts and point things out, but '",
     "'Mira in Santé and Tally in Investissement can write drafts and point things out, but '"),
    ("'Mira dans Wellbeing et Tally dans Wealth peuvent rédiger et vous signaler des '",
     "'Mira dans Santé et Tally dans Investissement peuvent rédiger et vous signaler des '"),
])

edit(BASE + 'lib/pages/support.dart', [
    ("'Where to get help with each Dutiva app — People, Wellbeing, Wealth, Talent, Archive, '\n        'Voice, Core and Oversight — and how to reach a person when you need one.'",
     "'Where to get help with each Dutiva app — Personnel, Santé, Investissement, Carrières, '\n        'Archive, Communication, Gestion and Contrôle — and how to reach a person when you need one.'"),
    ("'Où trouver de l’aide pour chaque application Dutiva — People, Wellbeing, Wealth, '\n        'Talent, Archive, Voice, Core et Oversight — et comment joindre une personne.'",
     "'Où trouver de l’aide pour chaque application Dutiva — Personnel, Santé, Investissement, '\n        'Carrières, Archive, Communication, Gestion et Contrôle — et comment joindre une personne.'"),
    ("It covers Dutiva Personnel; Voice, Core, Oversight and Archive aren’t covered yet.",
     "It covers Dutiva Personnel; Communication, Gestion, Contrôle and Archive aren’t covered yet."),
    ("Elle couvre Dutiva Personnel; Voice, Core, Oversight et Archive n’y figurent pas encore.",
     "Elle couvre Dutiva Personnel; Communication, Gestion, Contrôle et Archive n’y figurent pas encore."),
])

edit(BASE + 'lib/pricing.dart', [
    ("People Scale and Partner too; the Talent 3-month pass doesn’t.",
     "Personnel Scale and Partner too; the Carrières 3-month pass doesn’t."),
    ("y compris Scale et Partner de People; le laissez-passer de 3 mois de Talent, non.",
     "y compris Scale et Partner de Personnel; le laissez-passer de 3 mois de Carrières, non."),
    ("'Wellbeing Plus, Wealth Plus, Archive 200 GB and Talent Plus.'",
     "'Santé Plus, Investissement Plus, Archive 200 GB and Carrières Plus.'"),
    ("'Wellbeing Plus, Wealth Plus, Archive 200 Go et Talent Plus.'",
     "'Santé Plus, Investissement Plus, Archive 200 Go et Carrières Plus.'"),
    ("'People, Voice, Core and Oversight, all at Starter.'",
     "'Personnel, Communication, Gestion and Contrôle, all at Starter.'"),
    ("'People, Voice, Core et Oversight, tous à Starter.'",
     "'Personnel, Communication, Gestion et Contrôle, tous à Starter.'"),
])

edit(BASE + 'lib/pages/bands.dart', [
    ("mailto:support@dutiva.ca?subject=Dutiva%20Wellbeing", "mailto:support@dutiva.ca?subject=Dutiva%20Sant%C3%A9"),
])

# ---------- 4. plan_abouts.dart: original short forms straight to final ----------
edit(BASE + 'lib/pages/plan_abouts.dart', [
    ("Write a pitch to a contact in Press, then send it from your own email.",
     "Write a pitch to a contact in Communication, then send it from your own email."),
    ("Rédigez une proposition à un contact dans Press, puis envoyez-la de votre propre courriel.",
     "Rédigez une proposition à un contact dans Communication, puis envoyez-la de votre propre courriel."),
    ("Press opens your mail app with the pitch filled in; Press itself never sends. Mark it sent, then record how it went.",
     "Communication opens your mail app with the pitch filled in; Communication itself never sends. Mark it sent, then record how it went."),
    ("Press ouvre votre application de courriel avec la proposition remplie; Press n’envoie jamais rien. Marquez-la comme envoyée, puis notez le résultat.",
     "Communication ouvre votre application de courriel avec la proposition remplie; Communication n’envoie jamais rien. Marquez-la comme envoyée, puis notez le résultat."),
    ("Ops refuses a loop, so no company can end up owning itself.", "Gestion refuses a loop, so no company can end up owning itself."),
    ("Ops refuse les boucles : aucune société ne peut finir par se détenir elle-même.", "Gestion refuse les boucles : aucune société ne peut finir par se détenir elle-même."),
    ("Write a message to a contact in Ops, then send it from your own email.", "Write a message to a contact in Gestion, then send it from your own email."),
    ("Rédigez un message à un contact dans Ops, puis envoyez-le de votre propre courriel.", "Rédigez un message à un contact dans Gestion, puis envoyez-le de votre propre courriel."),
    ("Ops opens your mail app with the draft filled in and never sends anything itself.", "Gestion opens your mail app with the draft filled in and never sends anything itself."),
    ("Ops ouvre votre application de courriel avec l’ébauche remplie et n’envoie jamais rien.", "Gestion ouvre votre application de courriel avec l’ébauche remplie et n’envoie jamais rien."),
    ("The companies, trusts and other entities you manage in Ops.", "The companies, trusts and other entities you manage in Gestion."),
    ("Les sociétés, fiducies et autres entités que vous gérez dans Ops.", "Les sociétés, fiducies et autres entités que vous gérez dans Gestion."),
    ("then Sentinel can watch it.", "then Contrôle can watch it."),
    ("puis Sentinel peut le surveiller.", "puis Contrôle peut le surveiller."),
    ("Sentinel only probes an asset after you’ve proven it’s yours.", "Contrôle only probes an asset after you’ve proven it’s yours."),
    ("Sentinel ne sonde un actif qu’après que vous avez prouvé qu’il est à vous.", "Contrôle ne sonde un actif qu’après que vous avez prouvé qu’il est à vous."),
    ("Sentinel looks and reports; it never changes your systems.", "Contrôle looks and reports; it never changes your systems."),
    ("Sentinel observe et rapporte; il ne modifie jamais vos systèmes.", "Contrôle observe et rapporte; il ne modifie jamais vos systèmes."),
    ("Fixing a finding is yours to do. Sentinel checks again and closes it once it’s gone.", "Fixing a finding is yours to do. Contrôle checks again and closes it once it’s gone."),
    ("Corriger un constat vous revient. Sentinel vérifie de nouveau et le ferme une fois réglé.", "Corriger un constat vous revient. Contrôle vérifie de nouveau et le ferme une fois réglé."),
    ("How often Sentinel runs your checks on its own.", "How often Contrôle runs your checks on its own."),
    ("La fréquence à laquelle Sentinel lance vos vérifications de lui-même.", "La fréquence à laquelle Contrôle lance vos vérifications de lui-même."),
    ("Each probe Sentinel runs, and each one it refuses, is written to the asset’s probe log.", "Each probe Contrôle runs, and each one it refuses, is written to the asset’s probe log."),
    ("Chaque sonde que Sentinel lance, et chaque sonde qu’il refuse, est inscrite au journal de l’actif.", "Chaque sonde que Contrôle lance, et chaque sonde qu’il refuse, est inscrite au journal de l’actif."),
    ("crisis, Wellness shows fixed words of support and the 9-8-8 line.", "crisis, Santé shows fixed words of support and the 9-8-8 line."),
    ("en crise, Mieux-être affiche des mots de soutien fixes et la ligne 9-8-8.", "en crise, Santé affiche des mots de soutien fixes et la ligne 9-8-8."),
    ("An encrypted backup of your Wellness record, kept with Dutiva", "An encrypted backup of your Santé record, kept with Dutiva"),
    ("Une sauvegarde chiffrée de votre dossier Mieux-être, gardée chez Dutiva", "Une sauvegarde chiffrée de votre dossier Santé, gardée chez Dutiva"),
    ("Novera never trades for you.", "Investissement never trades for you."),
    ("Novera ne fait jamais d’opération pour vous.", "Investissement ne fait jamais d’opération pour vous."),
    ("Read, view and play your files inside Library.", "Read, view and play your files inside Archive."),
    ("Lisez, regardez et écoutez vos fichiers dans Bibliothèque.", "Lisez, regardez et écoutez vos fichiers dans Archive."),
    ("Library works from your device first, and syncs when you’re back online.", "Archive works from your device first, and syncs when you’re back online."),
    ("Bibliothèque fonctionne d’abord à partir de votre appareil, et se synchronise au retour de la connexion.", "Archive fonctionne d’abord à partir de votre appareil, et se synchronise au retour de la connexion."),
    ("// --------------------------------------------------------------- Press --", "// --------------------------------------------------------------- Communication --"),
    ("// ----------------------------------------------------------------- Ops --", "// ----------------------------------------------------------------- Gestion --"),
    ("// ------------------------------------------------------------- Sentinel --", "// ------------------------------------------------------------- Contrôle --"),
    ("// ------------------------------------------------------------- Wellness --", "// ------------------------------------------------------------- Santé --"),
    ("// -------------------------------------------------------------- Library --", "// -------------------------------------------------------------- Archive --"),
    ("// -------------------------------------------------------------- Careers --", "// -------------------------------------------------------------- Carrières --"),
])

edit(BASE + 'lib/pages/plan_tables.dart', [
    ("// --------------------------------------------------------------- Press --", "// --------------------------------------------------------------- Communication --"),
    ("// ----------------------------------------------------------------- Ops --", "// ----------------------------------------------------------------- Gestion --"),
    ("// ------------------------------------------------------------- Sentinel --", "// ------------------------------------------------------------- Contrôle --"),
    ("// ------------------------------------------------------------- Wellness --", "// ------------------------------------------------------------- Santé --"),
    ("// -------------------------------------------------------------- Library --", "// -------------------------------------------------------------- Archive --"),
    ("// -------------------------------------------------------------- Careers --", "// -------------------------------------------------------------- Carrières --"),
])

edit(BASE + 'lib/pages/coming.dart', [
    ("/// Press's standing disclaimer (FACTS.md), near every call to action.", "/// Communication's standing disclaimer (FACTS.md), near every call to action."),
    ("// ------------------------------------------------------------------ Press --", "// ------------------------------------------------------------------ Communication --"),
    ("/// Ops's required framing (FACTS.md).", "/// Gestion's required framing (FACTS.md)."),
    ("// -------------------------------------------------------------------- Ops --", "// -------------------------------------------------------------------- Gestion --"),
    ("/// Sentinel's required framing (FACTS.md).", "/// Contrôle's required framing (FACTS.md)."),
    ("// --------------------------------------------------------------- Sentinel --", "// --------------------------------------------------------------- Contrôle --"),
])

# ---------- 5. changes.dart: only the live chrome line ----------
edit(BASE + 'lib/pages/changes.dart', [
    ("'Dutiva HR keeps its own detailed log:', 'Dutiva RH tient aussi son propre journal détaillé :'",
     "'Dutiva Personnel keeps its own detailed log:', 'Dutiva Personnel tient aussi son propre journal détaillé :'"),
    ("${esc(const Msg('HR changelog', 'Journal des modifications RH').of(l))}",
     "${esc(const Msg('Personnel changelog', 'Journal des modifications de Personnel').of(l))}"),
])

print('done')
