# Comprendre Dutiva

<!-- translation-metadata
source: docs/README.md
scope: reader-guide
source-sha256: abd965c5b58171f95b28a8a4cc6b2fab3986b881a615a8a415d5b0dd440da777
review: draft
-->

**Version de lecture en français canadien — à réviser.** Traduction de la partie destinée à tous de la [page source en anglais](../README.md), qui demeure la référence. Ce texte n’est pas approuvé pour publication. Les références détaillées restent en anglais, sauf les survols de produits indiqués ci-dessous.

`dutiva-platform` est le seul dépôt maintenu de Dutiva. Sa documentation et son code constituent la référence actuelle; les autres dépôts sont retirés. Les fonctions publiques manquantes doivent être remplacées ici ou explicitement retirées.

Dutiva est une famille d’applications qui partagent des bases communes, tout en gardant leurs responsabilités et leurs renseignements distincts. Ce guide est le point de départ pour tout le monde. Vous pouvez lire le survol de chaque sujet, puis consulter les renseignements techniques au besoin. Les documents décrivent à la fois des logiciels existants et des décisions pour l’avenir. Une fonction décrite ici n’est pas nécessairement accessible à tout le monde aujourd’hui.

## Dutiva en mots simples

Dutiva est une famille d’applications pour la vie personnelle et le travail en organisation. Chaque application a un rôle précis. Leurs bases communes permettent d’utiliser des commandes familières et d’appliquer des règles importantes de manière uniforme sur différents appareils. Elles ne forment ni un compte unique ni un espace unique de renseignements personnels. Il existe huit applications autonomes et deux autres orientations de produits, décrites ci-dessous.

L’objectif est de permettre aux gens de conserver et d’utiliser leurs propres renseignements, avec des choix clairs concernant le partage et l’assistance. Les produits personnels sont conçus pour demeurer utiles sans connexion Internet; les possibilités réelles hors ligne dépendent de la fonction. Le travail partagé et certains services nécessitent toujours une connexion. Le [guide de la plateforme](../wiki/Architecture.md) et la [décision sur le stockage](../adr/0045-local-first-storage-backend.md) expliquent ce qui existe et ce qui a été approuvé pour l’avenir.

## Par où commencer?

| Ce que vous voulez comprendre | Où trouver la réponse |
|---|---|
| Dutiva et le lien entre ses applications | [Fonctionnement de Dutiva](../wiki/Architecture.md) |
| Le rôle de chaque produit | [Nos produits](#nos-produits) |
| L’emplacement et la protection des renseignements | [Confidentialité et sécurité](../README.md#privacy-and-security) |
| Le fonctionnement des assistants et leurs accès | [Intelligence artificielle](../README.md#artificial-intelligence) |
| L’apparence et l’adaptation aux besoins | [Design, accessibilité et langues](../README.md#design-accessibility-and-languages) |
| La gestion des coûts | [Coûts et disponibilité](../README.md#costs-and-availability) |
| Ce qui existe, est prévu ou a été vérifié | [Feuille de route](../wiki/Roadmap.md), [plans en cours](../plans/README.md), [preuves de validation](../validation/README.md) |

## Confidentialité et sécurité

Vos renseignements privés et vos autorisations sont séparés par produit, sauf l’exception de compte approuvée entre Personnel et Carrières. Conserver un renseignement, le synchroniser, permettre à un assistant de le lire et autoriser une action sont des choix distincts. Le chiffrement sur un appareil ne signifie pas automatiquement qu’un service ne peut pas lire les données qui lui sont envoyées. Les liens ci-dessous précisent les règles et leurs exceptions. Les règles approuvées se trouvent dans la [décision sur la confidentialité et l’identité](../adr/0046-identity-privacy-security.md) et la [décision sur l’IA](../adr/0047-ai-speech-autonomy.md); elles ne prouvent pas que toutes les fonctions ont été mises en service.

| Votre question | Où trouver la réponse |
|---|---|
| Mes comptes sont-ils liés? | [Séparation des produits et exception Personnel/Carrières](../wiki/Carrying-Memories.md#overview) |
| Qu’est-ce qui reste sur mon appareil? Si je le perds? | [Stockage, clés et récupération](../wiki/Store-and-Encryption.md#overview), [synchronisation](../wiki/Sync.md) |
| Un assistant peut-il utiliser mes renseignements? | [Mémoire, autorisation et chiffrement](../wiki/Memory-and-AI.md#overview) |
| Un assistant peut-il faire quelque chose pour moi? | [Limites des actions des assistants](../wiki/Core-Assistant-Autonomy.md) |
| Puis-je envoyer un souvenir à une autre application? | [Partager un souvenir](../wiki/Carrying-Memories.md) |
| Les téléchargements de modèles d’IA sont-ils partagés? | [Fichiers publics de modèles](../wiki/Memory-and-AI.md#on-the-device) |
| Où ma voix est-elle envoyée? | [Parole et autorisations](../wiki/Voice.md#where-speech-goes) |
| Qu’est-ce qui doit encore faire l’objet d’un examen de confidentialité ou juridique? | [Documents à examiner et conditions de mise en service](../drafts/README.md#privacy-review-inputs) |

Pour les dossiers d’organisation, la suppression d’un compte et l’exportation, consultez la page du produit concerné. L’accès d’un membre à des dossiers d’organisation n’équivaut pas à la propriété d’un coffre personnel. Ne présumez pas que la suppression d’un compte efface immédiatement les copies indépendantes, les documents qu’une organisation doit conserver ou les données d’un appareil hors ligne.

## Nos produits

Les huit applications autonomes ont chacune leur page. Les [noms officiels](../brand/product-names.md) sont en français dans les deux langues; les anciens noms restent dans les textes des applications et les identifiants techniques jusqu’à l’approbation d’une migration distincte. Les survols expliquent l’objectif, la portée actuelle et les limites avant les détails techniques. Une configuration de serveur absente, un aperçu volontaire et un coffre local sont des situations différentes. Voir [les modes de fonctionnement et d’essai](../wiki/Testing.md#build-and-test-modes). Une fonction documentée n’est pas nécessairement mise en service.

| Produit | À quoi il sert |
|---|---|
| [Dutiva Santé](Wellness-App.md) | Bien-être personnel et communauté |
| [Dutiva Investissement](Invest-App.md) | Comprendre et consigner ses placements |
| [Dutiva Personnel](HR-App.md) | Gérer les équipes et les responsabilités au travail |
| [Dutiva Carrières](Careers-App.md) | Chercher un emploi et gérer ses candidatures |
| [Dutiva Archive](Library-App.md) | Conserver ses fichiers personnels dans un coffre privé |
| [Dutiva Communication](Press-App.md) | Communications et relations avec les médias |
| [Dutiva Gestion](Ops-App.md) | Activités des organisations |
| [Dutiva Contrôle](Sentinel-App.md) | Détection et signalement de constats de sécurité |

[Dutiva Économie et Dutiva Intelligence](Imported-personal-apps.md) sont les produits approuvés de gestion budgétaire et d’assistance personnelle. KindBudget, Nova et GenAI autonome sont des applications transférées en vue de leur regroupement, et non des produits supplémentaires déjà intégrés au noyau commun. Le travail sur le registre local d’Économie a commencé; voir [la référence actuelle du noyau](../wiki/Core-Economie.md).

## Intelligence artificielle

Un assistant peut aider à comprendre des renseignements ou à préparer du travail. Il n’a ni accès ni pouvoir illimités. Ce qu’il peut lire et faire dépend du produit, des autorisations et du type d’action. Certains modèles fonctionnent sur l’appareil; d’autres nécessitent un service configuré. Voir [mémoire et IA](../wiki/Memory-and-AI.md), [les actions des assistants](../wiki/Core-Assistant-Autonomy.md) et [la voix de Mira](../wiki/Voice.md). Ces pages établissent les règles précises, les réglages par défaut et les fonctions disponibles.

## Design, accessibilité et langues

Dutiva vise des commandes familières, un langage clair et des interfaces qui aident à se concentrer. Les règles communes de conception tiennent compte des différentes tailles d’écran et des besoins d’accessibilité. Les applications sont conçues en anglais et en français du Canada; les nouvelles traductions doivent encore être révisées. Voir [le guide de conception](../wiki/Design-System.md) et [le guide des langues](../wiki/Internationalization.md) pour l’état actuel et le travail restant.

## Coûts et disponibilité

L’orientation approuvée consiste à permettre à chaque produit de fonctionner sans infrastructure payante incontournable. Des services payants facultatifs peuvent offrir plus de commodité ou de capacité; le matériel, l’accès Internet et les services externes peuvent tout de même coûter de l’argent. C’est une exigence d’architecture, et non une promesse que toutes les configurations ou fonctions sont gratuites aujourd’hui. Voir [les prix et les coûts](../adr/0048-pricing-cost.md) et les limites de disponibilité de chaque produit.

Une décision indique qu’une orientation est approuvée. Une fonction implantée existe dans le code. Une fonction testée a fait l’objet d’une vérification précise. Une mise en service ou une disponibilité dans un service en ligne exige des preuves distinctes. La [feuille de route](../wiki/Roadmap.md) indique où trouver les travaux en cours; le [registre de validation](../validation/README.md) consigne les vérifications datées. Aucune de ces mentions ne garantit à elle seule qu’une application est prête pour le public.

## Renseignements techniques

Vous pouvez vous arrêter ici si vous souhaitez simplement comprendre Dutiva. Pour les exigences exactes, les instructions de contribution et la carte de la documentation, consultez [la suite du guide source en anglais](../README.md#more-technical-details). Les décisions, spécifications et preuves d’origine demeurent les références faisant autorité.
