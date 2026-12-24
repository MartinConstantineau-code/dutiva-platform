# -*- coding: utf-8 -*-
import sys
sys.stdout.reconfigure(encoding='utf-8')
candidates = [
'Des outils soigneusement conçus pour les organisations et les particuliers, bâtis au Canada avec la vie privée au cœur de leur conception : RH, communications, opérations, sécurité, mieux-être, carrières, placements et fichiers personnels, en français et en anglais.',
'Des outils soigneusement conçus pour les organisations et les particuliers, bâtis au Canada, la vie privée au cœur de leur conception : RH, communications, opérations, sécurité, mieux-être, carrières, placements et fichiers personnels.',
'Thoughtfully designed tools for organizations and individuals, built in Canada with privacy at their core: HR, communications, operations, security, wellbeing, careers, an investment journal and personal files, in English and French.',
]
for c in candidates:
    print(len(c), c[:80])
