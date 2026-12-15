// Writing the Charter on the native app (phase 8): the builder's ten
// articles, its lint lines and its chrome. Ported word for word from the
// Invest web app (`src/surfaces/charter/articles/messages.ts`,
// `checks/messages.ts`, the builder's entries in `messages.ts`, and the
// lines `compiled.ts` writes); the French is the web's.

part of '../../invest.dart';

/// The ten articles' questions, fields and hints (the web's `a`).
abstract final class InvestCharterArticles {
  static const a1 = Msg('Where you are today', 'Votre point de départ');
  static const a1q = Msg('Where am I today?', 'Où en suis-je aujourd’hui?');
  static const a2 = Msg('Your goals', 'Vos objectifs');
  static const a2q = Msg('What’s the money for, and when?', 'À quoi sert l’argent, et pour quand?');
  static const a3 = Msg('Risk', 'Le risque');
  static const a3q = Msg(
    'How much loss can I live with and afford, and what return do I need?',
    'Quelle perte puis-je supporter, me permettre, et quel rendement me faut-il?',
  );
  static const a4 = Msg('Accounts and taxes', 'Comptes et impôts');
  static const a4q = Msg(
    'Which account holds what, and why?',
    'Quel compte détient quoi, et pourquoi?',
  );
  static const a5 = Msg('Your mix', 'Votre répartition');
  static const a5q = Msg(
    'What’s the mix, and how far can it drift?',
    'Quelle répartition, et jusqu’où peut-elle s’écarter?',
  );
  static const a6 = Msg('Size limits', 'Limites de taille');
  static const a6q = Msg('How big can one bet get?', 'Quelle taille peut prendre un placement?');
  static const a7 = Msg('Money in', 'L’argent qui entre');
  static const a7q = Msg(
    'How does money come in, and how does it get invested?',
    'Comment l’argent entre-t-il, et comment est-il placé?',
  );
  static const a8 = Msg('When markets test you', 'Quand les marchés vous éprouvent');
  static const a8q = Msg(
    'What will I do when markets test me?',
    'Que ferai-je quand les marchés m’éprouveront?',
  );
  static const a9 = Msg('Costs and what could go wrong', 'Coûts et imprévus');
  static const a9q = Msg(
    'What does it cost, and what could derail it?',
    'Combien ça coûte, et qu’est-ce qui pourrait dérailler?',
  );
  static const a10 = Msg('Reviews and changes', 'Révisions et changements');
  static const a10q = Msg(
    'When is it reviewed, and how will I know it isn’t working?',
    'Quand est-il révisé, et comment saurai-je qu’il ne fonctionne pas?',
  );
  static const perMonth = Msg('a month', 'par mois');
  static const months = Msg('months', 'mois');
  static const add = Msg('Add', 'Ajouter');
  static const remove = Msg('Remove', 'Retirer');
  static const reason = Msg('Why', 'Pourquoi');
  static const reasonHint = Msg(
    'Your reason, shown back when this rule fires.',
    'Votre raison, rappelée quand la règle se déclenche.',
  );
  static const yes = Msg('Yes', 'Oui');
  static const no = Msg('No', 'Non');
  static const name = Msg('Name', 'Nom');
  static const none = Msg('None', 'Aucun');
  static const takeHome = Msg('Take-home pay, per month', 'Salaire net, par mois');
  static const essential = Msg('Essential spending, per month', 'Dépenses essentielles, par mois');
  static const essentialHint = Msg(
    'Rent, food, bills — what you can’t skip.',
    'Loyer, épicerie, factures — ce qu’on ne peut pas sauter.',
  );
  static const otherIncome = Msg('Other income, per month', 'Autres revenus, par mois');
  static const emergencyCash = Msg(
    'Cash set aside for emergencies',
    'Argent mis de côté pour les urgences',
  );
  static const emergencyHint = Msg(
    'Not counted as invested. It’s the floor under everything else.',
    'Pas compté comme placé. C’est le plancher sous tout le reste.',
  );
  static const floor = Msg(
    'Emergency floor, in months of essential spending',
    'Fonds d’urgence minimal, en mois de dépenses essentielles',
  );
  static const floorHint = Msg(
    'Often 3 for a steady salary, 6 for income that changes.',
    'Souvent 3 pour un salaire stable, 6 pour un revenu variable.',
  );
  static const netWorth = Msg(
    'Net worth (what you own minus what you owe)',
    'Valeur nette (ce que vous possédez moins vos dettes)',
  );
  static const employment = Msg('How you earn', 'Comment vous gagnez votre vie');
  static const empSalaried = Msg('Salary', 'Salaire');
  static const empHourly = Msg('Hourly', 'À l’heure');
  static const empSelf = Msg('Self-employed', 'Travailleur autonome');
  static const empVariable = Msg('Income that changes', 'Revenu variable');
  static const debts = Msg('Debts', 'Dettes');
  static const debtName = Msg('Debt', 'Dette');
  static const debtRate = Msg('Rate (%)', 'Taux (%)');
  static const debtBalance = Msg('Balance', 'Solde');
  static const addDebt = Msg('Add a debt', 'Ajouter une dette');
  static const debtThreshold = Msg(
    'A debt counts as high-interest above (%)',
    'Une dette est à taux élevé au-delà de (%)',
  );
  static const insurance = Msg('Insurance you have', 'Assurances que vous avez');
  static const insLife = Msg('Life', 'Vie');
  static const insDisability = Msg('Disability', 'Invalidité');
  static const insCritical = Msg('Critical illness', 'Maladie grave');
  static const dependants = Msg('People who depend on your income', 'Personnes à votre charge');
  static const runwayIs = Msg(
    'Your emergency fund covers {n} months.',
    'Votre fonds d’urgence couvre {n} mois.',
  );
  static const savingsIs = Msg(
    'You put away {pct} of your take-home pay.',
    'Vous mettez de côté {pct} de votre salaire net.',
  );
  static const goalsHint = Msg(
    'Each goal stands alone. The app never adds them into one number.',
    'Chaque objectif est à part. L’application ne les additionne jamais.',
  );
  static const addGoal = Msg('Add a goal', 'Ajouter un objectif');
  static const goalName = Msg('What it’s for', 'À quoi il sert');
  static const goalNameExample = Msg(
    'First home down payment',
    'Mise de fonds d’une première maison',
  );
  static const goalAmount = Msg(
    'How much, in today’s dollars',
    'Combien, en dollars d’aujourd’hui',
  );
  static const goalDate = Msg('By when', 'Pour quand');
  static const goalPriority = Msg('How much it matters', 'Son importance');
  static const prEssential = Msg(
    'Essential — missing it would change my life',
    'Essentiel — le rater changerait ma vie',
  );
  static const prImportant = Msg('Important — I’d adjust', 'Important — je m’adapterais');
  static const prAspirational = Msg('Nice to have', 'Souhaitable');
  static const goalFlex = Msg('If it falls short', 'S’il manque de l’argent');
  static const flexFixed = Msg('Nothing can move', 'Rien ne peut bouger');
  static const flexDate = Msg('The date can move', 'La date peut bouger');
  static const flexAmount = Msg('The amount can move', 'Le montant peut bouger');
  static const goalAccounts = Msg('Accounts that fund it', 'Comptes qui le financent');
  static const goalBalance = Msg('Saved for it so far', 'Déjà mis de côté');
  static const goalMonthly = Msg('Planned each month', 'Prévu chaque mois');
  static const needsRate = Msg(
    'Needs about {pct} a year to get there.',
    'Demande environ {pct} par an pour y arriver.',
  );
  static const funded = Msg(
    'Already covered without any growth.',
    'Déjà couvert, même sans rendement.',
  );
  static const unreachable = Msg(
    'Out of reach at any normal return. Change the amount, date or monthly sum.',
    'Hors d’atteinte à un rendement normal. Changez le montant, la date ou la somme mensuelle.',
  );
  static const fundedRatio = Msg(
    '{pct} funded at the base case ({rate} a year).',
    'Financé à {pct} selon le scénario de base ({rate} par an).',
  );
  static const levers = Msg(
    'To close the gap: add {add} a month, or wait {months} months longer, or aim {cut} lower.',
    'Pour combler l’écart : ajoutez {add} par mois, ou attendez {months} mois de plus, ou visez {cut} de moins.',
  );
  static const leversNote = Msg(
    'These are three numbers, not advice. The choice is yours.',
    'Ce sont trois chiffres, pas un conseil. Le choix vous revient.',
  );
  static const assumptions = Msg('Return assumptions', 'Hypothèses de rendement');
  static const assumptionsHint = Msg(
    'Used by every projection. No hidden numbers — edit them here.',
    'Utilisées par chaque projection. Aucun chiffre caché — modifiez-les ici.',
  );
  static const mixCash = Msg('Cash', 'Liquidités');
  static const mixFixed = Msg('Bonds and GICs', 'Obligations et CPG');
  static const mixEquity = Msg('Stocks', 'Actions');
  static const low = Msg('Low', 'Bas');
  static const base = Msg('Base', 'Base');
  static const high = Msg('High', 'Haut');
  static const assumptionsSource = Msg('Source', 'Source');
  static const rehearsalTitle = Msg('Rehearse a drop', 'Répéter une baisse');
  static const rehearsalHint = Msg(
    'This counts more than any quiz. Picture each drop with your real money.',
    'Ceci compte plus qu’un questionnaire. Imaginez chaque baisse avec votre vrai argent.',
  );
  static const rehearsalValue = Msg(
    'Your portfolio is {value}.',
    'Votre portefeuille vaut {value}.',
  );
  static const rehearsalNoValue = Msg(
    'Add your holdings first to rehearse with real numbers. Until then we use \$10,000.',
    'Ajoutez d’abord vos placements pour répéter avec de vrais chiffres. D’ici là, on utilise 10 000 \$.',
  );
  static const rehearsalDrop = Msg(
    'A {pct} drop takes it to {after}. That’s {loss} — about {months} months of take-home pay.',
    'Une baisse de {pct} l’amène à {after}. C’est {loss} — environ {months} mois de salaire net.',
  );
  static const rehearsalDropNoPay = Msg(
    'A {pct} drop takes it to {after}. That’s {loss}.',
    'Une baisse de {pct} l’amène à {after}. C’est {loss}.',
  );
  static const rehearsalHistory = Msg(
    'Broad markets fell this far in 2008 and 2020. Single stocks have fallen far more.',
    'Les marchés ont baissé autant en 2008 et en 2020. Des titres seuls ont baissé bien plus.',
  );
  static const rehearsalAsk = Msg('What would you do?', 'Que feriez-vous?');
  static const ansAdd = Msg('Add more', 'Ajouter');
  static const ansHold = Msg('Hold', 'Garder');
  static const ansTrim = Msg('Sell some', 'Vendre un peu');
  static const ansSell = Msg('Sell most', 'Vendre presque tout');
  static const rehearsalReason = Msg(
    'In your own words: why will you hold?',
    'Dans vos mots : pourquoi garderez-vous?',
  );
  static const rehearsalReasonExample = Msg(
    'I hold and keep adding. I rehearsed this. My goals are 10+ years out.',
    'Je garde et je continue d’ajouter. J’ai répété ceci. Mes objectifs sont à plus de 10 ans.',
  );
  static const sleeveRehearsal = Msg(
    'Your speculation share is about {value}. A 70% drop would take {loss}. Speculative holdings can fall that far even when the market is fine.',
    'Votre part spéculative vaut environ {value}. Une baisse de 70 % retirerait {loss}. Ces placements peuvent baisser autant même quand le marché va bien.',
  );
  static const riskRead = Msg('What your answers add up to', 'Ce que vos réponses donnent');
  static const toleranceIs = Msg(
    'What you can stomach: a {pct} drop.',
    'Ce que vous pouvez supporter : une baisse de {pct}.',
  );
  static const capacityIs = Msg(
    'What you can afford to lose: a {pct} drop (score {score} of 100).',
    'Ce que vous pouvez vous permettre de perdre : une baisse de {pct} (score de {score} sur 100).',
  );
  static const bindingIs = Msg(
    'Your plan uses the lower one: {profile}, a −{pct} limit.',
    'Votre plan retient la plus basse : {profile}, une limite de −{pct}.',
  );
  static const needIs = Msg(
    'Your essential goals need about {pct} a year. Your risk level’s mix expects about {expected} in the base case.',
    'Vos objectifs essentiels demandent environ {pct} par an. La répartition de votre niveau de risque prévoit environ {expected} selon le scénario de base.',
  );
  static const factorHorizon = Msg(
    'Time until your nearest essential goal',
    'Temps avant votre objectif essentiel le plus proche',
  );
  static const factorRunway = Msg('Emergency fund', 'Fonds d’urgence');
  static const factorIncome = Msg('How steady your income is', 'Stabilité de votre revenu');
  static const factorDependants = Msg('People who depend on you', 'Personnes à votre charge');
  static const factorDebt = Msg('No high-interest debt', 'Aucune dette à taux élevé');
  static const factorShare = Msg(
    'Share of your net worth that’s invested',
    'Part de votre valeur nette qui est placée',
  );
  static const factorPoints = Msg('{n} of {max}', '{n} sur {max}');
  static const mmNeedAbove = Msg(
    'Your goals need more risk than you can take. Change a goal — the app won’t quietly raise your risk.',
    'Vos objectifs demandent plus de risque que vous pouvez prendre. Changez un objectif — l’application n’augmentera pas votre risque en douce.',
  );
  static const mmToleranceAbove = Msg(
    'You’re comfortable with more risk than your situation can absorb. The plan uses what you can afford.',
    'Vous acceptez plus de risque que votre situation peut absorber. Le plan retient ce que vous pouvez vous permettre.',
  );
  static const mmProfileAbove = Msg(
    'You’re taking more risk than your goals need. That’s fine if a nice-to-have goal is the reason.',
    'Vous prenez plus de risque que vos objectifs l’exigent. C’est correct si un objectif souhaitable le justifie.',
  );
  static const profConservative = Msg('Conservative', 'Prudent');
  static const profBalanced = Msg('Balanced', 'Équilibré');
  static const profGrowth = Msg('Growth', 'Croissance');
  static const profAggressive = Msg('Aggressive', 'Audacieux');
  static const accountsHint = Msg(
    'Tax figures from the rules pack {v}, {day}. Confirm your own room in CRA My Account — its numbers can lag.',
    'Chiffres fiscaux du paquet de règles {v}, {day}. Confirmez vos droits dans Mon dossier de l’ARC — ses chiffres peuvent tarder.',
  );
  static const accHeld = Msg('I have this account', 'J’ai ce compte');
  static const accJob = Msg('Its job, in one sentence', 'Son rôle, en une phrase');
  static const accRoom = Msg('Room available this year', 'Droits disponibles cette année');
  static const accContributed = Msg('Put in this year', 'Versé cette année');
  static const accForeign = Msg(
    'Cost of foreign holdings here',
    'Coût des placements étrangers ici',
  );
  static const accT1135 = Msg('Remind me about the T1135 form', 'Me rappeler le formulaire T1135');
  static const tfsa = Msg('TFSA', 'CELI');
  static const rrsp = Msg('RRSP', 'REER');
  static const fhsa = Msg('FHSA', 'CELIAPP');
  static const lira = Msg('LIRA', 'CRI');
  static const nonreg = Msg('Non-registered', 'Non enregistré');
  static const jobTfsa = Msg(
    'Long-term growth, never taxed',
    'Croissance à long terme, jamais imposée',
  );
  static const jobRrsp = Msg(
    'Retirement; contributions lower my taxes',
    'Retraite; les cotisations réduisent mes impôts',
  );
  static const jobFhsa = Msg('My first home', 'Ma première maison');
  static const jobLira = Msg('Locked-in retirement money', 'Épargne-retraite immobilisée');
  static const jobNonreg = Msg(
    'Overflow once the other room is full',
    'Le surplus une fois les autres droits remplis',
  );
  static const ruleTfsa = Msg(
    'Annual limit {limit}. Money you take out comes back as room on January 1 of next year.',
    'Plafond annuel {limit}. Un retrait redevient des droits le 1er janvier suivant.',
  );
  static const ruleRrsp = Msg(
    'Room is the lesser of {pct} of last year’s earned income or {limit}, plus unused room. Deadline {day}.',
    'Les droits sont le moindre de {pct} du revenu gagné l’an dernier ou {limit}, plus les droits inutilisés. Échéance le {day}.',
  );
  static const ruleFhsa = Msg(
    '{annual} a year, {lifetime} in total. Unused money can move to an RRSP.',
    '{annual} par an, {lifetime} au total. L’argent inutilisé peut passer à un REER.',
  );
  static const ruleLira = Msg(
    'Can’t fund any goal before retirement.',
    'Ne peut financer aucun objectif avant la retraite.',
  );
  static const ruleNonreg = Msg(
    'Foreign holdings costing more than {limit} in total need a T1135 form.',
    'Des placements étrangers coûtant plus de {limit} au total exigent le formulaire T1135.',
  );
  static const placementTitle = Msg(
    'Where each kind of holding lives',
    'Où vit chaque type de placement',
  );
  static const pl1 = Msg(
    'US dividend payers go in the RRSP first. The Canada–US treaty spares RRSPs the 15% US tax; TFSAs don’t get that.',
    'Les titres américains à dividendes vont d’abord au REER. Le traité Canada–États-Unis lui épargne l’impôt américain de 15 %; pas au CELI.',
  );
  static const pl2 = Msg(
    'The most speculative holdings go in the TFSA or non-registered, not the RRSP. A loss in a TFSA can’t be claimed, and that room is gone.',
    'Les placements les plus spéculatifs vont au CELI ou en non enregistré, pas au REER. Une perte dans un CELI n’est pas déductible, et ces droits sont perdus.',
  );
  static const pl3 = Msg(
    'Coins held directly (SOL, ETH) stay outside registered accounts. Crypto ETFs can be held inside them.',
    'Les cryptos détenues directement (SOL, ETH) restent hors des comptes enregistrés. Les FNB de cryptos peuvent y être.',
  );
  static const pl4 = Msg(
    'Interest-paying holdings go in registered accounts first. Interest is fully taxed outside them.',
    'Les placements à intérêts vont d’abord dans les comptes enregistrés. L’intérêt est entièrement imposé ailleurs.',
  );
  static const pl5 = Msg(
    'FHSA holdings get safer as the home date nears.',
    'Les placements du CELIAPP deviennent plus sûrs à l’approche de l’achat.',
  );
  static const pl6 = Msg(
    'Frequent trading in a TFSA gets a warning. The CRA can tax it as business income.',
    'Des opérations fréquentes dans un CELI déclenchent un avertissement. L’ARC peut les imposer comme revenu d’entreprise.',
  );
  static const sleevesHint = Msg(
    'Your check-up’s role puts each holding in one of three parts.',
    'Le rôle de chaque suivi place le placement dans l’un des trois volets.',
  );
  static const sleeveCore = Msg('Core', 'Base');
  static const sleeveConviction = Msg('Conviction', 'Conviction');
  static const sleeveSpeculation = Msg('Speculation', 'Spéculation');
  static const sleeveCoreHint = Msg(
    'Broad funds and quality leaders that do most of the work.',
    'Fonds larges et chefs de file solides qui font l’essentiel.',
  );
  static const sleeveConvictionHint = Msg(
    'Single bets with a checked reason.',
    'Placements ciblés avec une raison vérifiée.',
  );
  static const sleeveSpeculationHint = Msg(
    'Bets that could go to zero. Sized as if they will.',
    'Des paris qui peuvent tomber à zéro. Dimensionnés comme s’ils le feront.',
  );
  static const sleeveTarget = Msg('Target (% of what’s invested)', 'Cible (% de ce qui est placé)');
  static const bandType = Msg('How far it can drift', 'Jusqu’où il peut s’écarter');
  static const bandAbs = Msg('± points', '± points');
  static const bandRel = Msg('± % of the target', '± % de la cible');
  static const sleeveSum = Msg(
    'These add up to {pct}. They need to add up to 100%.',
    'Le total est de {pct}. Il doit être de 100 %.',
  );
  static const specAccounts = Msg(
    'Accounts that may hold speculation',
    'Comptes qui peuvent détenir de la spéculation',
  );
  static const specAccountsHint = Msg(
    'Never an account that funds an essential goal.',
    'Jamais un compte qui finance un objectif essentiel.',
  );
  static const assetTitle = Msg('Asset classes (%)', 'Catégories d’actifs (%)');
  static const acCash = Msg('Cash', 'Liquidités');
  static const acFixed = Msg('Bonds and GICs', 'Obligations et CPG');
  static const acCa = Msg('Canadian stocks', 'Actions canadiennes');
  static const acUs = Msg('US stocks', 'Actions américaines');
  static const acIntl = Msg('International stocks', 'Actions internationales');
  static const acCrypto = Msg('Crypto', 'Cryptos');
  static const acOther = Msg('Other', 'Autre');
  static const equityIs = Msg(
    'Stocks and crypto add up to {pct}.',
    'Actions et cryptos totalisent {pct}.',
  );
  static const themesTitle = Msg(
    'Themes — one bet, many tickers',
    'Thèmes — un pari, plusieurs titres',
  );
  static const themesHint = Msg(
    'Six chip makers are one bet on AI, not six. Group them and cap the group.',
    'Six fabricants de puces font un seul pari sur l’IA. Regroupez-les et plafonnez le groupe.',
  );
  static const addTheme = Msg('Add a theme', 'Ajouter un thème');
  static const themeName = Msg('Theme', 'Thème');
  static const themeNameExample = Msg('AI compute', 'Calcul pour l’IA');
  static const themeCap = Msg('Cap (%)', 'Plafond (%)');
  static const themeSymbols = Msg(
    'Tickers, separated by commas',
    'Symboles, séparés par des virgules',
  );
  static const themePartial = Msg(
    'Counted in part, like MSFT:40 or an index fund’s share',
    'Comptés en partie, comme MSFT:40 ou la part d’un fonds indiciel',
  );
  static const otherThemeCap = Msg('Any other theme, cap (%)', 'Tout autre thème, plafond (%)');
  static const tiersHint = Msg(
    'Each check-up’s kind of bet sets its size limit. The limit at cost caps new money; the limit at market value caps drift as prices move.',
    'Le type de pari de chaque suivi fixe sa limite. La limite au coût plafonne l’argent neuf; la limite à la valeur marchande plafonne l’écart quand les prix bougent.',
  );
  static const t1 = Msg(
    'Compounders and index funds',
    'Valeurs de croissance durable et fonds indiciels',
  );
  static const t2 = Msg(
    'Cyclical and priced-for-perfection',
    'Cycliques et valorisées à la perfection',
  );
  static const t3 = Msg(
    'Cash options and crypto networks',
    'Options sur liquidités et réseaux cryptos',
  );
  static const t4 = Msg('Milestone bets', 'Paris sur des jalons');
  static const costCap = Msg('At cost (%)', 'Au coût (%)');
  static const marketCap = Msg('At market (%)', 'Au marché (%)');
  static const tierRule = Msg(
    'Past its limit, a holding needs a look — never an automatic sale.',
    'Au-delà de sa limite, un placement est à revoir — jamais vendu d’office.',
  );
  static const letRunTitle = Msg('Winners you let run', 'Les gagnants que vous laissez courir');
  static const letRunHint = Msg(
    'A written decision instead of drift nobody chose.',
    'Une décision écrite plutôt qu’un écart que personne n’a choisi.',
  );
  static const addLetRun = Msg('Let one run', 'En laisser courir un');
  static const letRunUntil = Msg('Until (optional)', 'Jusqu’au (facultatif)');
  static const symbol = Msg('Ticker', 'Symbole');
  static const trimTitle = Msg('Trim ladders', 'Paliers d’allègement');
  static const trimHint = Msg(
    'Above this share, trim back to that one.',
    'Au-delà de cette part, revenir à celle-là.',
  );
  static const addTrim = Msg('Add a trim ladder', 'Ajouter un palier');
  static const trimAbove = Msg('Above (%)', 'Au-delà de (%)');
  static const trimTo = Msg('Trim to (%)', 'Revenir à (%)');
  static const ownTitle = Msg('Your own rules', 'Vos propres règles');
  static const ownHint = Msg(
    'Write a rule with a number and a unit, like “No single holding above 12%”. Start a sentence with “Because” for a reason.',
    'Écrivez une règle avec un chiffre et une unité, comme « Aucun titre au-dessus de 12 % ». Commencez par « Parce que » pour une raison.',
  );
  static const ownExample = Msg('No single holding above 12%', 'Aucun titre au-dessus de 12 %');
  static const addOwn = Msg('Add a rule', 'Ajouter une règle');
  static const ownMissingNumber = Msg(
    'Can’t read this rule: add a number.',
    'Règle illisible : indiquez un chiffre.',
  );
  static const ownMissingUnit = Msg(
    'Can’t read this rule: add the unit (%, \$, months, days).',
    'Règle illisible : indiquez l’unité (%, \$, mois, jours).',
  );
  static const ownMissingSubject = Msg(
    'Can’t read this rule: say what it’s about — a holding, a sleeve, cash, the emergency fund or trades.',
    'Règle illisible : dites sur quoi elle porte — un titre, un volet, les liquidités, le fonds d’urgence ou les opérations.',
  );
  static const contribution = Msg('How much goes in each time', 'Combien entre chaque fois');
  static const frequency = Msg('How often', 'À quelle fréquence');
  static const freqWeekly = Msg('Every week', 'Chaque semaine');
  static const freqBiweekly = Msg('Every two weeks', 'Aux deux semaines');
  static const freqSemimonthly = Msg('Twice a month', 'Deux fois par mois');
  static const freqMonthly = Msg('Every month', 'Chaque mois');
  static const source = Msg('Where it comes from', 'D’où il vient');
  static const sourceExample = Msg('Paycheque', 'Paie');
  static const goalsSum = Msg(
    'That’s {planned} a month. Your goals plan {goals} a month.',
    'Ça fait {planned} par mois. Vos objectifs prévoient {goals} par mois.',
  );
  static const waterfall = Msg('Where each dollar goes first', 'Où va chaque dollar en premier');
  static const waterfallHint = Msg(
    'A starting order to edit, not advice. Tally can explain the RRSP vs TFSA trade-off.',
    'Un ordre de départ à modifier, pas un conseil. Tally peut expliquer le choix REER ou CELI.',
  );
  static const wfEmergency = Msg(
    'Emergency fund up to its floor',
    'Fonds d’urgence jusqu’à son minimum',
  );
  static const wfDebt = Msg('High-interest debt', 'Dettes à taux élevé');
  static const wfFhsa = Msg(
    'FHSA, if a home goal has room',
    'CELIAPP, si un objectif maison a des droits',
  );
  static const wfRrsp = Msg('RRSP', 'REER');
  static const wfTfsa = Msg('TFSA', 'CELI');
  static const wfNonreg = Msg('Non-registered', 'Non enregistré');
  static const moveUp = Msg('Move up', 'Monter');
  static const moveDown = Msg('Move down', 'Descendre');
  static const deployment = Msg('How new money gets invested', 'Comment l’argent neuf est placé');
  static const depRecurring = Msg('Regular purchases', 'Achats réguliers');
  static const depLump = Msg('All at once', 'D’un coup');
  static const depSplit = Msg('Split over time', 'Réparti dans le temps');
  static const windfall = Msg(
    'A windfall goes in over (months)',
    'Un montant imprévu est placé sur (mois)',
  );
  static const broker = Msg('Broker', 'Courtier');
  static const orderRule = Msg('Order rule', 'Règle d’ordre');
  static const orderRuleExample = Msg(
    'Limit orders only for small, risky names',
    'Ordres à cours limité seulement pour les petits titres risqués',
  );
  static const precommitTitle = Msg(
    'What you’ll do at each drop',
    'Ce que vous ferez à chaque baisse',
  );
  static const precommitHint = Msg(
    'When a drop happens, the app opens on these words — yours, written today.',
    'Quand une baisse arrive, l’application s’ouvre sur ces mots — les vôtres, écrits aujourd’hui.',
  );
  static const precommitAt = Msg(
    'When the portfolio is this far below its high (%)',
    'Quand le portefeuille est à ce point sous son sommet (%)',
  );
  static const precommitWords = Msg('Your words', 'Vos mots');
  static const addPrecommit = Msg('Add a drop', 'Ajouter une baisse');
  static const coolingOff = Msg(
    'Wait before an out-of-plan trade (hours)',
    'Délai avant une opération hors plan (heures)',
  );
  static const coolingOffHint = Msg(
    'Between 24 and 72. An out-of-plan trade breaks a limit, skips your plan or sells during a drop.',
    'Entre 24 et 72. Une opération hors plan dépasse une limite, contourne votre plan ou vend pendant une baisse.',
  );
  static const guardrails = Msg('Guardrails', 'Garde-fous');
  static const grMaxOut = Msg(
    'Most out-of-plan trades a month',
    'Maximum d’opérations hors plan par mois',
  );
  static const grMargin = Msg(
    'Allow margin, options or leverage',
    'Permettre la marge, les options ou l’effet de levier',
  );
  static const grMomentum = Msg(
    'No new position within {days} days of a {pct} rise',
    'Aucune nouvelle position dans les {days} jours suivant une hausse de {pct}',
  );
  static const grMomentumOn = Msg(
    'Momentum rule (catches buying on hype)',
    'Règle d’élan (évite d’acheter sur l’emballement)',
  );
  static const grMomentumDays = Msg('Days', 'Jours');
  static const grMomentumRise = Msg('Rise (%)', 'Hausse (%)');
  static const grHeadline = Msg(
    'No trade within this many hours of news about it',
    'Aucune opération dans ce nombre d’heures après une nouvelle',
  );
  static const grQuiet = Msg(
    'Quiet hours — no trading from the app',
    'Heures calmes — aucune opération dans l’application',
  );
  static const grFrom = Msg('From', 'De');
  static const grTo = Msg('To', 'À');
  static const grQuietZone = Msg(
    'On your time — {tz}. If you change the hours, they’ll use this device’s time zone.',
    'À votre heure — {tz}. Si vous changez les heures, elles suivront le fuseau de cet appareil.',
  );
  static const breakGlass = Msg(
    'Any guardrail can be overridden right away, with a reason. 3 overrides in 12 months start a review.',
    'Tout garde-fou peut être levé sur-le-champ, avec une raison. 3 dérogations en 12 mois lancent une révision.',
  );
  static const feeBudget = Msg('Most you’ll pay in fees a year (%)', 'Frais annuels maximums (%)');
  static const merNow = Msg(
    'Fund fees today, weighted (%)',
    'Frais des fonds aujourd’hui, pondérés (%)',
  );
  static const fxNow = Msg('Currency exchange cost (%)', 'Coût de change (%)');
  static const feeDollars = Msg(
    'On {value}, {pct} is {dollars} a year — about {drag} over 20 years.',
    'Sur {value}, {pct} représente {dollars} par an — environ {drag} sur 20 ans.',
  );
  static const feeOver = Msg(
    'Your fees are above your budget.',
    'Vos frais dépassent votre budget.',
  );
  static const risksTitle = Msg('What could go wrong', 'Ce qui pourrait mal tourner');
  static const risksHint = Msg(
    'Tick what’s covered and say how.',
    'Cochez ce qui est couvert et dites comment.',
  );
  static const riskCovered = Msg('Covered', 'Couvert');
  static const rkMarket = Msg('Markets fall', 'Baisse des marchés');
  static const rkInflation = Msg('Prices rise', 'Hausse des prix');
  static const rkCashNeeded = Msg('Cash needed at a bad time', 'Besoin d’argent au mauvais moment');
  static const rkJobLoss = Msg('Job loss or less income', 'Perte d’emploi ou baisse de revenu');
  static const rkDisability = Msg('Disability or serious illness', 'Invalidité ou maladie grave');
  static const rkDeath = Msg(
    'Death — beneficiaries and a will',
    'Décès — bénéficiaires et testament',
  );
  static const rkConcentration = Msg('Too much in one bet', 'Trop dans un seul pari');
  static const rkPlatform = Msg('One broker holds everything', 'Un seul courtier détient tout');
  static const playbooksTitle = Msg(
    'If this happens, I’ll do that',
    'Si cela arrive, je ferai ceci',
  );
  static const pbIncomeDrop = Msg('My income drops', 'Mon revenu baisse');
  static const pbIncomeDropEx = Msg(
    'Pause contributions from the bottom of the list up. Use the emergency fund before selling the core.',
    'Suspendre les cotisations du bas de la liste vers le haut. Utiliser le fonds d’urgence avant de vendre la base.',
  );
  static const pbWindfall = Msg(
    'A windfall or an inheritance',
    'Un montant imprévu ou un héritage',
  );
  static const pbWindfallEx = Msg(
    'Invest it the planned way and review the Charter.',
    'Le placer selon le plan et réviser la charte.',
  );
  static const pbGoalMiss = Msg(
    'A goal is short by more than 10% at a review',
    'Un objectif manque de plus de 10 % à une révision',
  );
  static const pbGoalMissEx = Msg(
    'Look at the three levers and pick one within 30 days.',
    'Regarder les trois leviers et en choisir un dans les 30 jours.',
  );
  static const pbLifeEvent = Msg(
    'A move, marriage, child or separation',
    'Un déménagement, un mariage, un enfant ou une séparation',
  );
  static const pbLifeEventEx = Msg(
    'Review the Charter; redo my starting numbers and the rehearsal.',
    'Réviser la charte; refaire mes chiffres de départ et la répétition.',
  );
  static const annualReview = Msg('Next yearly review', 'Prochaine révision annuelle');
  static const annualReviewHint = Msg(
    'January is a good time — the tax figures refresh then.',
    'Janvier convient bien — les chiffres fiscaux sont mis à jour.',
  );
  static const quarterly = Msg(
    'A 10-minute check each quarter',
    'Une vérification de 10 minutes chaque trimestre',
  );
  static const falsifyTitle = Msg(
    'How you’ll know it isn’t working',
    'Comment saurez-vous qu’il ne fonctionne pas',
  );
  static const falsifyHint = Msg(
    'Say now what result would prove the plan wrong. It’s checked first at each yearly review.',
    'Dites dès maintenant quel résultat prouverait que le plan a tort. C’est vérifié en premier à chaque révision.',
  );
  static const falsifyExample = Msg(
    'If I make more than 6 out-of-plan trades in a year, my plan is too loose or too risky.',
    'Si je fais plus de 6 opérations hors plan en un an, mon plan est trop lâche ou trop risqué.',
  );
  static const addFalsify = Msg('Add a test', 'Ajouter un test');
  static const reviewTriggers = Msg(
    'A job change, income moving more than 20%, marriage or separation, a child, a windfall, a home purchase or 3 overrides also start a review.',
    'Un changement d’emploi, un revenu qui bouge de plus de 20 %, un mariage ou une séparation, un enfant, un montant imprévu, un achat de maison ou 3 dérogations lancent aussi une révision.',
  );
  static const stressRule = Msg(
    'A risk change signed while the portfolio is more than 15% below its high waits 7 days, then needs your OK again.',
    'Un changement de risque signé quand le portefeuille est à plus de 15 % sous son sommet attend 7 jours, puis demande à nouveau votre accord.',
  );
}

/// The Charter's lint lines, by the web's key (`CH2_a1`, `CH20`, ...):
/// what is left before signing, never a rule id on screen (the web's `c`).
abstract final class InvestCharterChecks {
  static const lines = <String, Msg>{
    'toFinish': Msg('To finish', 'À terminer'),
    'toImprove': Msg('Worth improving', 'À améliorer'),
    'CH0': Msg(
      'This draft can’t be read: one of its saved answers isn’t valid. Fix it in the Builder before signing.',
      'Ce brouillon ne se lit pas : une de ses réponses enregistrées n’est pas valide. Corrigez-la dans le rédacteur avant de signer.',
    ),
    'CH1': Msg(
      'Can’t read “{ref}”. Give it a number and say what it’s about.',
      'Impossible de lire « {ref} ». Donnez-lui un chiffre et dites sur quoi elle porte.',
    ),
    'CH2_a1': Msg(
      'Fill in your pay, essential spending, emergency cash, floor and how you earn.',
      'Indiquez votre salaire, vos dépenses essentielles, votre fonds d’urgence, son minimum et votre type de revenu.',
    ),
    'CH2_none': Msg('Add at least one goal.', 'Ajoutez au moins un objectif.'),
    'CH2_goal': Msg(
      'Give “{ref}” an amount, a date, how much it matters and an account.',
      'Donnez à « {ref} » un montant, une date, une importance et un compte.',
    ),
    'CH2_goalUnnamed': Msg(
      'Give each goal a name, an amount, a date, how much it matters and an account.',
      'Donnez à chaque objectif un nom, un montant, une date, une importance et un compte.',
    ),
    'REHEARSAL': Msg(
      'Rehearse each of the four drops. It sets the risk you can stomach.',
      'Répétez chacune des quatre baisses. Cela fixe le risque que vous pouvez supporter.',
    ),
    'CH3_rule': Msg(
      '“{ref}” needs a unit — %, \$, months or days.',
      '« {ref} » doit avoir une unité — %, \$, mois ou jours.',
    ),
    'CH3_sleeves': Msg(
      'Your three parts add up to {n}%. Make them add up to 100%.',
      'Vos trois volets totalisent {n} %. Faites-les totaliser 100 %.',
    ),
    'CH4': Msg(
      '{n} rules have no reason yet. Your reason is shown back when a rule fires.',
      '{n} règles n’ont pas encore de raison. Elle vous est rappelée quand la règle se déclenche.',
    ),
    'CH4_words': Msg(
      'Write your own words for each drop.',
      'Écrivez vos propres mots pour chaque baisse.',
    ),
    'CH5': Msg(
      'Your emergency fund is below its floor while money goes to speculation. Fill the floor first, or set speculation to 0%.',
      'Votre fonds d’urgence est sous son minimum alors que de l’argent va à la spéculation. Remplissez-le d’abord, ou mettez la spéculation à 0 %.',
    ),
    'CH6': Msg(
      'You have high-interest debt while money goes to conviction or speculation bets.',
      'Vous avez une dette à taux élevé alors que de l’argent va à des paris ciblés ou spéculatifs.',
    ),
    'CH7': Msg(
      '“{ref}” needs more growth than even the high case gives. Change its amount, date or monthly sum.',
      '« {ref} » demande plus de croissance que le scénario haut. Changez son montant, sa date ou sa somme mensuelle.',
    ),
    'CH8': Msg(
      'Your asset classes hold more stocks than your risk level allows.',
      'Vos catégories d’actifs comptent plus d’actions que votre niveau de risque le permet.',
    ),
    'CH9': Msg(
      'Speculation can’t use an account that funds an essential goal.',
      'La spéculation ne peut pas utiliser un compte qui finance un objectif essentiel.',
    ),
    'CH12': Msg(
      'More has gone into your {ref} than its room. Check your room in CRA My Account.',
      'Plus d’argent est entré dans votre {ref} que ses droits. Vérifiez-les dans Mon dossier de l’ARC.',
    ),
    'CH13': Msg(
      'Foreign holdings outside registered accounts cost more than the T1135 threshold. Set the reminder.',
      'Vos placements étrangers hors comptes enregistrés dépassent le seuil du T1135. Activez le rappel.',
    ),
    'CH15': Msg(
      'Your planned contributions don’t match what your goals plan each month.',
      'Vos cotisations prévues ne correspondent pas à ce que vos objectifs prévoient chaque mois.',
    ),
    'CH16': Msg(
      'A LIRA is locked until retirement. It can’t fund “{ref}”.',
      'Un CRI est immobilisé jusqu’à la retraite. Il ne peut pas financer « {ref} ».',
    ),
    'CH17': Msg(
      'People depend on you, and no life or disability cover is recorded.',
      'Des personnes dépendent de vous et aucune assurance vie ou invalidité n’est inscrite.',
    ),
    'CH18': Msg(
      '{n} overrides in 12 months. Time for a review.',
      '{n} dérogations en 12 mois. C’est le moment d’une révision.',
    ),
    'CH19': Msg(
      'You’re loosening a limit you went past in the last 30 days. You may be moving the goalposts.',
      'Vous assouplissez une limite dépassée dans les 30 derniers jours. Vous déplacez peut-être les poteaux.',
    ),
    'CH20': Msg(
      '{n} conviction or speculation holdings have a check-up that isn’t on track. Each one needs a checked reason.',
      '{n} placements ciblés ou spéculatifs ont un suivi qui n’est pas en bonne voie. Chacun a besoin d’une raison vérifiée.',
    ),
    'CH21': Msg(
      'The tax figures are for a past year. Check them before you rely on them.',
      'Les chiffres fiscaux sont ceux d’une année passée. Vérifiez-les avant de vous y fier.',
    ),
    'CH22': Msg(
      'Say what result would show your plan isn’t working.',
      'Dites quel résultat montrerait que votre plan ne fonctionne pas.',
    ),
    'CH23': Msg(
      'Your rehearsal is old, or the portfolio has moved a lot since. Rehearse again.',
      'Votre répétition est ancienne, ou le portefeuille a beaucoup bougé. Répétez-la.',
    ),
    'CH24': Msg(
      'The feed keeps 30 days of closing prices — a momentum window longer than that can never be checked. Shorten it to 30 days or less.',
      'Le flux garde 30 jours de cours de clôture — une fenêtre d’élan plus longue ne peut jamais être vérifiée. Ramenez-la à 30 jours ou moins.',
    ),
    'CH25': Msg(
      '“{ref}” isn’t a time zone the app can read, so your quiet hours and the monthly count keep Toronto time. Set the hours again to fix it.',
      '« {ref} » n’est pas un fuseau que l’application sait lire — vos heures calmes et le compte du mois gardent donc l’heure de Toronto. Réglez les heures de nouveau pour corriger.',
    ),
    'mDrawdown': Msg('Drop from the portfolio’s high', 'Baisse depuis le sommet du portefeuille'),
    'mDrawdownLine': Msg(
      'The portfolio is {now} below its high. Your first trigger is {limit}.',
      'Le portefeuille est {now} sous son sommet. Votre premier seuil est {limit}.',
    ),
    'mSleeve': Msg('{ref} share', 'Volet {ref}'),
    'mSleeveLine': Msg(
      '{ref} is {now} of what you’ve invested. Your Charter says {limit} to {limit2}.',
      '{ref} représente {now} de ce qui est placé. Votre charte dit de {limit} à {limit2}.',
    ),
    'mTheme': Msg('{ref} theme', 'Thème {ref}'),
    'mThemeLine': Msg(
      'The {ref} theme is {now} of your portfolio. Its cap is {limit}.',
      'Le thème {ref} représente {now} de votre portefeuille. Son plafond est {limit}.',
    ),
    'mPosition': Msg('{ref} position', 'Position {ref}'),
    'mPositionLine': Msg(
      '{ref} is {now} of your portfolio. Its limit is {limit}.',
      '{ref} représente {now} de votre portefeuille. Sa limite est {limit}.',
    ),
    'mOwnLine': Msg('“{ref}” — today {now}.', '« {ref} » — aujourd’hui {now}.'),
    'mRunway': Msg('Emergency fund', 'Fonds d’urgence'),
    'mRunwayLine': Msg(
      'Your emergency fund covers {now} months. Your floor is {limit}.',
      'Votre fonds d’urgence couvre {now} mois. Votre minimum est {limit}.',
    ),
    'mRoom': Msg('{ref} room used', 'Droits {ref} utilisés'),
    'mRoomLine': Msg(
      '{now} of this year’s {ref} room is used.',
      '{now} des droits {ref} de cette année sont utilisés.',
    ),
    'mOverrides': Msg('Overrides in the last 12 months', 'Dérogations des 12 derniers mois'),
    'mOverridesLine': Msg(
      '{now} overrides in the last 12 months. 3 start a review.',
      '{now} dérogations en 12 mois. 3 lancent une révision.',
    ),
    'mReview': Msg('Days since the last review', 'Jours depuis la dernière révision'),
    'mReviewLine': Msg(
      'Your last review was {now} days ago. Review at least once a year.',
      'Votre dernière révision date de {now} jours. Révisez au moins une fois par an.',
    ),
    'mUnchecked': Msg(
      'Conviction and speculation holdings without a checked reason',
      'Placements ciblés et spéculatifs sans raison vérifiée',
    ),
    'mUncheckedLine': Msg(
      '{now} conviction or speculation holdings have a check-up that isn’t on track.',
      '{now} placements ciblés ou spéculatifs ont un suivi qui n’est pas en bonne voie.',
    ),
    'mUncheckedNone': Msg(
      'Every conviction and speculation holding has a check-up on track.',
      'Chaque placement ciblé ou spéculatif a un suivi en bonne voie.',
    ),
    'mUnknown': Msg('Not measured yet.', 'Pas encore mesuré.'),
    'above': Msg('above', 'au-dessus de'),
    'below': Msg('below', 'sous'),
  };
}

/// The builder's own words (the web's Charter page, `m`).
abstract final class InvestCharterBuilder {
  static const disclaimer = Msg(
    'The Charter records your own decisions. It is an informational and educational tool — not investment advice — and Tally does not recommend securities.',
    'La charte consigne vos propres décisions. C’est un outil informatif et éducatif — pas un conseil en placement — et Tally ne recommande aucun titre.',
  );
  static const sumNone = Msg(
    'You don’t have a Charter yet. Write one in about 20 minutes.',
    'Vous n’avez pas encore de charte. Rédigez-la en 20 minutes environ.',
  );
  static const sumDraft = Msg(
    'Your Charter is a draft. {n} items left before you can sign it.',
    'Votre charte est un brouillon. Il reste {n} points avant de la signer.',
  );
  static const sumDraftOne = Msg(
    'Your Charter is a draft. 1 item left before you can sign it.',
    'Votre charte est un brouillon. Il reste 1 point avant de la signer.',
  );
  static const sumDraftReady = Msg(
    'Your Charter is ready to sign.',
    'Votre charte est prête à signer.',
  );
  static const writeCharter = Msg('Write your Charter', 'Rédiger votre charte');
  static const continueDraft = Msg('Continue your draft', 'Continuer le brouillon');
  static const editCharter = Msg('Change your Charter', 'Modifier votre charte');
  static const signHint = Msg(
    'Signing records that these are your decisions. You can change them later — each change is kept.',
    'Signer indique que ce sont vos décisions. Vous pourrez les changer — chaque changement est conservé.',
  );
  static const signName = Msg('Your name', 'Votre nom');
  static const signReason = Msg('What changed, and why?', 'Qu’est-ce qui a changé, et pourquoi?');
  static const signReasonHint = Msg(
    'A few words. It stays with this version.',
    'Quelques mots. Ils restent avec cette version.',
  );
  static const signBlocked = Msg(
    'Finish the items marked To finish, then sign.',
    'Terminez les points marqués À terminer, puis signez.',
  );
  static const signedStress = Msg(
    'Signed. Markets are down, so this risk change waits until {day}. Then confirm it.',
    'Signée. Les marchés sont en baisse : ce changement de risque attend jusqu’au {day}. Confirmez-le ensuite.',
  );
  static const discardDraft = Msg('Discard the draft', 'Supprimer le brouillon');
  static const discardTitle = Msg('Discard this draft?', 'Supprimer ce brouillon?');
  static const discardBody = Msg(
    'Your changes since the last signed version are lost. Signed versions stay.',
    'Vos changements depuis la dernière version signée seront perdus. Les versions signées restent.',
  );
  // Conflict resolution is native-only; its French is [FR self-authored].
  static const conflictTitle = Msg(
    'This draft changed somewhere else.',
    'Ce brouillon a changé ailleurs.',
  );
  static const conflictBody = Msg(
    'Your unsent changes are still on this device. Keep them while you decide, or use the server version and discard those changes.',
    'Vos modifications non envoyées sont encore sur cet appareil. Gardez-les le temps de décider, ou utilisez la version du serveur et supprimez-les.',
  );
  static const useServer = Msg('Use the server version', 'Utiliser la version du serveur');
  static const useServerTitle = Msg('Use the server version?', 'Utiliser la version du serveur?');
  static const useServerBody = Msg(
    'The unsent changes on this device will be discarded. The current server version replaces them.',
    'Les modifications non envoyées sur cet appareil seront supprimées. La version actuelle du serveur les remplacera.',
  );
  static const serverVersionUsed = Msg('Server version used.', 'Version du serveur utilisée.');
  static const saved = Msg('Draft saved', 'Brouillon enregistré');
  static const discarded = Msg('Draft discarded.', 'Brouillon supprimé.');
  static const saving = Msg('Saving…', 'Enregistrement…');
  static const builderTitle = Msg('Write your Charter', 'Rédiger votre charte');
  static const interviewAsk = Msg(
    'Interview me on article {article} — one or two questions at a time, in plain words.',
    'Faites-moi l’entrevue de l’article {article} — une ou deux questions à la fois, en mots simples.',
  );
  static const finishBuilder = Msg('Review and sign', 'Revoir et signer');
  static const compiledTitle = Msg('What this part becomes', 'Ce que devient cette partie');
  static const compiledHint = Msg(
    'Every answer turns into a number the app measures, a rule it checks, or a reason it shows you back.',
    'Chaque réponse devient un chiffre mesuré, une règle vérifiée ou une raison qu’on vous rappelle.',
  );
  static const compiledNone = Msg(
    'Nothing yet — answer on the left.',
    'Rien pour l’instant — répondez à gauche.',
  );
  static const kindNumber = Msg('Number', 'Chiffre');
  static const kindRule = Msg('Rule', 'Règle');
  static const kindReason = Msg('Reason', 'Raison');
  static const reviewStart = Msg('Start the annual review', 'Commencer la révision annuelle');
  static const reviewDueLine = Msg(
    'Your annual review is due. It walks through your tests, your goals and the rehearsal, then you sign again.',
    'Votre révision annuelle est due. Elle reprend vos tests, vos objectifs et la répétition, puis vous signez de nouveau.',
  );
  static const reviewTitle = Msg('Annual review', 'Révision annuelle');
  static const reviewFalsify = Msg('Did your tests hold?', 'Vos tests ont-ils tenu?');
  static const reviewFalsifyHint = Msg(
    'The ones you wrote to prove this plan wrong. Answer these first, before looking at anything else.',
    'Ceux que vous avez écrits pour prouver que ce plan a tort. Répondez-y d’abord, avant de regarder quoi que ce soit d’autre.',
  );
  static const reviewNoTests = Msg(
    'You didn’t write any tests. Add some in part 10 after this review.',
    'Vous n’avez écrit aucun test. Ajoutez-en à la partie 10 après cette revue.',
  );
  static const resultHeld = Msg('Held', 'A tenu');
  static const resultFailed = Msg('Failed', 'Échec');
  static const resultUnclear = Msg('Unclear', 'Incertain');
  static const reviewGoals = Msg('Where do your goals stand?', 'Où en sont vos objectifs?');
  static const reviewGoalsHint = Msg(
    'As the daily check last read them.',
    'Selon la dernière lecture du suivi quotidien.',
  );
  static const reviewRehearse = Msg('Rehearse the drop again', 'Répétez la baisse de nouveau');
  static const reviewRehearseHint = Msg(
    'A year on, would you still hold through it?',
    'Un an plus tard, tiendriez-vous encore le coup?',
  );
  static const reviewDiff = Msg('What changes?', 'Qu’est-ce qui change?');
  static const reviewDiffNone = Msg(
    'Nothing changes — you’re signing the same plan for another year.',
    'Rien ne change — vous signez le même plan pour une autre année.',
  );
  static const reviewDiffParts = Msg('Changed: {parts}', 'Modifié : {parts}');
  static const reviewSign = Msg('Sign it again', 'Signez de nouveau');
  static const reviewSigned = Msg(
    'Review done — version {v} is signed.',
    'Revue terminée — la version {v} est signée.',
  );
  // The web's common `askTally`.
  static const askTally = Msg('Ask Tally about this', 'Demander à Tally');

  /// What each answer becomes, by the core's key; `{0}`, `{1}`, … are its
  /// values in order (the web's `compiled.ts`).
  static const compiled = <String, Msg>{
    'runway': Msg('Emergency runway: {0} months', 'Fonds d’urgence : {0} mois'),
    'floor': Msg(
      'Emergency fund stays at or above {0} months',
      'Le fonds d’urgence reste à {0} mois ou plus',
    ),
    'high_debt': Msg(
      'High-interest debts come before speculation ({0})',
      'Les dettes à taux élevé passent avant la spéculation ({0})',
    ),
    'refresh': Msg(
      'Starting numbers refresh every 180 days',
      'Les chiffres de départ sont revus tous les 180 jours',
    ),
    'goal': Msg('{0}: {1}{2}', '{0} : {1}{2}'),
    'goal_monthly': Msg('{0}: {1} a month', '{0} : {1} par mois'),
    'base_case': Msg('Base case: stocks {0} a year', 'Scénario de base : actions {0} par an'),
    'tolerance': Msg('Tolerance: −{0}', 'Tolérance : −{0}'),
    'capacity': Msg('Capacity: −{0}', 'Capacité : −{0}'),
    'binding': Msg('Binding level: {0}, −{1}', 'Niveau retenu : {0}, −{1}'),
    'account_job': Msg('{0}: {1}', '{0} : {1}'),
    'account_room': Msg('{0}: never more in than {1}', '{0} : jamais plus que {1}'),
    'sleeve': Msg('{0}: {1}', '{0} : {1}'),
    'sleeve_band': Msg('{0} stays between {1} and {2}', '{0} reste entre {1} et {2}'),
    'theme_cap': Msg('{0} theme at most {1}', 'Thème {0} au plus {1}'),
    'tier': Msg('{0}: {1} at cost · {2} at market', '{0} : {1} au coût · {2} au marché'),
    'let_run': Msg('{0} may run past its limit', '{0} peut dépasser sa limite'),
    'trim': Msg('{0} above {1}: trim to {2}', '{0} au-delà de {1} : revenir à {2}'),
    'monthly_in': Msg('{0} a month in', '{0} par mois'),
    'underweight_first': Msg(
      'New money goes to what’s underweight first',
      'L’argent neuf va d’abord à ce qui est sous la cible',
    ),
    'windfall': Msg(
      'Windfalls go in over {0} months',
      'Les montants imprévus sont placés sur {0} mois',
    ),
    'precommit': Msg(
      'At −{0}: show my words before any sell',
      'À −{0} : montrer mes mots avant toute vente',
    ),
    'cooling_off': Msg(
      'Out-of-plan trades wait {0} hours',
      'Les opérations hors plan attendent {0} heures',
    ),
    'max_out': Msg(
      'At most {0} out-of-plan trades a month',
      'Au plus {0} opérations hors plan par mois',
    ),
    'momentum': Msg(
      'No new position within {0} days of a {1} rise',
      'Aucune nouvelle position dans les {0} jours suivant une hausse de {1}',
    ),
    'headline': Msg(
      'No trade within {0} hours of news about a holding',
      'Aucune opération dans les {0} heures suivant une nouvelle sur un titre',
    ),
    'quiet': Msg(
      'No trading from the app {0}–{1} ({2})',
      'Aucune opération dans l’application de {0} à {1} ({2})',
    ),
    'no_margin': Msg(
      'No margin, options or leverage — the app always holds to this',
      'Pas de marge, d’options ni d’effet de levier — l’application s’y tient toujours',
    ),
    'overrides_review': Msg(
      '3 overrides in 12 months start a review',
      '3 dérogations en 12 mois lancent une révision',
    ),
    'fee_budget': Msg('Fees at most {0} a year', 'Frais d’au plus {0} par an'),
    'annual_review': Msg('Yearly review on {0}', 'Révision annuelle le {0}'),
  };
}
