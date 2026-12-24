import io

def edit(path, pairs):
    src = io.open(path, encoding='utf-8').read()
    misses = []
    for old, new in pairs:
        if old not in src:
            misses.append(old[:60])
        else:
            src = src.replace(old, new)
    io.open(path, 'w', encoding='utf-8').write(src)
    print(path, 'MISSED:' if misses else 'ok', misses if misses else '')

base = 'c:/Users/Marti/src/dutiva-platform/site/'

edit(base + 'lib/pages/plan_abouts.dart', [
    ("Write a pitch to a contact in Press, then send it from your own email.",
     "Write a pitch to a contact in Voice, then send it from your own email."),
    ("Rédigez une proposition à un contact dans Press, puis envoyez-la de votre propre courriel.",
     "Rédigez une proposition à un contact dans Voice, puis envoyez-la de votre propre courriel."),
    ("Press opens your mail app with the pitch filled in; Press itself never sends. Mark it sent, then record how it went.",
     "Voice opens your mail app with the pitch filled in; Voice itself never sends. Mark it sent, then record how it went."),
    ("Press ouvre votre application de courriel avec la proposition remplie; Press n’envoie jamais rien. Marquez-la comme envoyée, puis notez le résultat.",
     "Voice ouvre votre application de courriel avec la proposition remplie; Voice n’envoie jamais rien. Marquez-la comme envoyée, puis notez le résultat."),
    ("Ops refuses a loop, so no company can end up owning itself.", "Core refuses a loop, so no company can end up owning itself."),
    ("Ops refuse les boucles : aucune société ne peut finir par se détenir elle-même.", "Core refuse les boucles : aucune société ne peut finir par se détenir elle-même."),
    ("Write a message to a contact in Ops, then send it from your own email.", "Write a message to a contact in Core, then send it from your own email."),
    ("Rédigez un message à un contact dans Ops, puis envoyez-le de votre propre courriel.", "Rédigez un message à un contact dans Core, puis envoyez-le de votre propre courriel."),
    ("Ops opens your mail app with the draft filled in and never sends anything itself.", "Core opens your mail app with the draft filled in and never sends anything itself."),
    ("Ops ouvre votre application de courriel avec l’ébauche remplie et n’envoie jamais rien.", "Core ouvre votre application de courriel avec l’ébauche remplie et n’envoie jamais rien."),
    ("The companies, trusts and other entities you manage in Ops.", "The companies, trusts and other entities you manage in Core."),
    ("Les sociétés, fiducies et autres entités que vous gérez dans Ops.", "Les sociétés, fiducies et autres entités que vous gérez dans Core."),
    ("then Sentinel can watch it.", "then Oversight can watch it."),
    ("puis Sentinel peut le surveiller.", "puis Oversight peut le surveiller."),
    ("Sentinel only probes an asset after you’ve proven it’s yours.", "Oversight only probes an asset after you’ve proven it’s yours."),
    ("Sentinel ne sonde un actif qu’après que vous avez prouvé qu’il est à vous.", "Oversight ne sonde un actif qu’après que vous avez prouvé qu’il est à vous."),
    ("Sentinel looks and reports; it never changes your systems.", "Oversight looks and reports; it never changes your systems."),
    ("Sentinel observe et rapporte; il ne modifie jamais vos systèmes.", "Oversight observe et rapporte; il ne modifie jamais vos systèmes."),
    ("Fixing a finding is yours to do. Sentinel checks again and closes it once it’s gone.", "Fixing a finding is yours to do. Oversight checks again and closes it once it’s gone."),
    ("Corriger un constat vous revient. Sentinel vérifie de nouveau et le ferme une fois réglé.", "Corriger un constat vous revient. Oversight vérifie de nouveau et le ferme une fois réglé."),
    ("How often Sentinel runs your checks on its own.", "How often Oversight runs your checks on its own."),
    ("La fréquence à laquelle Sentinel lance vos vérifications de lui-même.", "La fréquence à laquelle Oversight lance vos vérifications de lui-même."),
    ("Each probe Sentinel runs, and each one it refuses, is written to the asset’s probe log.", "Each probe Oversight runs, and each one it refuses, is written to the asset’s probe log."),
    ("Chaque sonde que Sentinel lance, et chaque sonde qu’il refuse, est inscrite au journal de l’actif.", "Chaque sonde que Oversight lance, et chaque sonde qu’il refuse, est inscrite au journal de l’actif."),
    ("crisis, Wellness shows fixed words of support and the 9-8-8 line.", "crisis, Wellbeing shows fixed words of support and the 9-8-8 line."),
    ("en crise, Mieux-être affiche des mots de soutien fixes et la ligne 9-8-8.", "en crise, Wellbeing affiche des mots de soutien fixes et la ligne 9-8-8."),
    ("An encrypted backup of your Wellness record, kept with Dutiva", "An encrypted backup of your Wellbeing record, kept with Dutiva"),
    ("Une sauvegarde chiffrée de votre dossier Mieux-être, gardée chez Dutiva", "Une sauvegarde chiffrée de votre dossier Wellbeing, gardée chez Dutiva"),
    ("Novera never trades for you.", "Wealth never trades for you."),
    ("Novera ne fait jamais d’opération pour vous.", "Wealth ne fait jamais d’opération pour vous."),
    ("Read, view and play your files inside Library.", "Read, view and play your files inside Archive."),
    ("Lisez, regardez et écoutez vos fichiers dans Bibliothèque.", "Lisez, regardez et écoutez vos fichiers dans Archive."),
    ("Library works from your device first, and syncs when you’re back online.", "Archive works from your device first, and syncs when you’re back online."),
    ("Bibliothèque fonctionne d’abord à partir de votre appareil, et se synchronise au retour de la connexion.", "Archive fonctionne d’abord à partir de votre appareil, et se synchronise au retour de la connexion."),
    ("// --------------------------------------------------------------- Press --", "// --------------------------------------------------------------- Voice --"),
    ("// ----------------------------------------------------------------- Ops --", "// ----------------------------------------------------------------- Core --"),
    ("// ------------------------------------------------------------- Sentinel --", "// ------------------------------------------------------------ Oversight --"),
    ("// ------------------------------------------------------------- Wellness --", "// ----------------------------------------------------------- Wellbeing --"),
    ("// -------------------------------------------------------------- Library --", "// -------------------------------------------------------------- Archive --"),
    ("// -------------------------------------------------------------- Careers --", "// --------------------------------------------------------------- Talent --"),
])

edit(base + 'lib/pages/plan_tables.dart', [
    ("// --------------------------------------------------------------- Press --", "// --------------------------------------------------------------- Voice --"),
    ("// ----------------------------------------------------------------- Ops --", "// ----------------------------------------------------------------- Core --"),
    ("// ------------------------------------------------------------- Sentinel --", "// ------------------------------------------------------------ Oversight --"),
    ("// ------------------------------------------------------------- Wellness --", "// ----------------------------------------------------------- Wellbeing --"),
    ("// -------------------------------------------------------------- Library --", "// -------------------------------------------------------------- Archive --"),
    ("// -------------------------------------------------------------- Careers --", "// --------------------------------------------------------------- Talent --"),
])

edit(base + 'lib/pages/coming.dart', [
    ("/// Press's standing disclaimer (FACTS.md), near every call to action.", "/// Voice's standing disclaimer (FACTS.md), near every call to action."),
    ("// -------------
