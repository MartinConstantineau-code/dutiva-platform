-- Knowledge Centre: reviewed topic pages inside the Library, and an
-- appraisal per source so Mira and members can weigh what it says.
--
--   portal_knowledge_appraisals    one per source: what it is, its date and
--                                  place, its strengths and limits, what it
--                                  shouldn't be used for.
--   portal_knowledge_topics        a page written in Dutiva's own words.
--   portal_knowledge_topic_sources which sources a page rests on.
--
-- Nothing reaches a member unreviewed: a topic is 'draft' until a person
-- publishes it, and the constraints refuse a published row with no review
-- date. Drafts are visible to staff only. A topic citing a source that was
-- later retracted or superseded leaves the member view until it's reviewed
-- again.
--
-- No table grants to members. The one read path is list_knowledge_topics(),
-- so the source registry stays operational (no license or status notes reach
-- the client) and corpus text never leaves the server.

create table public.portal_knowledge_appraisals (
  source_key   text primary key references public.portal_knowledge_sources(key),
  source_type  text not null check (source_type in ('textbook','statute','government','guide','authored')),
  published    jsonb not null,
  jurisdiction jsonb not null,
  strengths    jsonb not null,
  limits       jsonb not null,
  not_for      jsonb not null,
  status       text not null default 'draft' check (status in ('draft','approved')),
  reviewed_at  timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint appraisal_approved_is_reviewed check (status <> 'approved' or reviewed_at is not null)
);

create table public.portal_knowledge_topics (
  slug        text primary key,
  area        text not null,
  title       jsonb not null,
  summary     jsonb not null,
  body        jsonb not null,
  sureness    jsonb not null,
  differences jsonb,
  read_slug   text,
  sort        int not null default 0,
  status      text not null default 'draft' check (status in ('draft','published','retired')),
  reviewed_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint topic_published_is_reviewed check (status <> 'published' or reviewed_at is not null)
);

create table public.portal_knowledge_topic_sources (
  topic_slug text not null references public.portal_knowledge_topics(slug) on delete cascade,
  source_key text not null references public.portal_knowledge_sources(key),
  used_for   jsonb not null,
  sort       int not null default 0,
  primary key (topic_slug, source_key)
);

alter table public.portal_knowledge_appraisals enable row level security;
alter table public.portal_knowledge_topics enable row level security;
alter table public.portal_knowledge_topic_sources enable row level security;
revoke all on public.portal_knowledge_appraisals from anon, authenticated;
revoke all on public.portal_knowledge_topics from anon, authenticated;
revoke all on public.portal_knowledge_topic_sources from anon, authenticated;

create or replace function public.list_knowledge_topics()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'slug', t.slug,
    'area', t.area,
    'title', t.title,
    'summary', t.summary,
    'body', t.body,
    'sureness', t.sureness,
    'differences', t.differences,
    'read_slug', t.read_slug,
    'status', t.status,
    'sources', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'key', s.key,
        'title', s.title,
        'author', s.author,
        'publisher', s.publisher,
        'url', s.source_url,
        'lang', s.lang,
        'used_for', ts.used_for,
        'appraisal', case when a.status = 'approved' or public.is_staff() then jsonb_build_object(
          'published', a.published,
          'jurisdiction', a.jurisdiction,
          'limits', a.limits
        ) end
      ) order by ts.sort), '[]'::jsonb)
      from public.portal_knowledge_topic_sources ts
      join public.portal_knowledge_sources s on s.key = ts.source_key
      left join public.portal_knowledge_appraisals a on a.source_key = ts.source_key
      where ts.topic_slug = t.slug
    )
  ) order by t.sort), '[]'::jsonb)
  from public.portal_knowledge_topics t
  where public.is_staff() and t.status <> 'retired'
     or public.is_member() and t.status = 'published' and not exists (
       select 1 from public.portal_knowledge_topic_sources ts
       join public.portal_knowledge_sources s on s.key = ts.source_key
       where ts.topic_slug = t.slug and s.status <> 'active'
     )
$$;
revoke all on function public.list_knowledge_topics() from public, anon;
grant execute on function public.list_knowledge_topics() to authenticated;

-- ── Draft appraisals ── [FR self-authored]
insert into public.portal_knowledge_appraisals
  (source_key, source_type, published, jurisdiction, strengths, limits, not_for)
values
('libretexts-intro-psych', 'textbook',
 jsonb_build_object('en', $$2010 text, adapted later$$, 'fr', $$Texte de 2010, adapté par la suite$$),
 jsonb_build_object('en', $$Mostly US research and examples$$, 'fr', $$Recherches et exemples surtout américains$$),
 jsonb_build_object(
   'en', $$A broad, referenced overview of psychology that names the studies behind its claims.$$,
   'fr', $$Un vaste survol référencé de la psychologie, qui nomme les études derrière ses affirmations.$$),
 jsonb_build_object(
   'en', $$The book says its 2010 text wasn't significantly updated, so newer research may change the details. Its examples and poll figures are mostly American.$$,
   'fr', $$Le livre indique que son texte de 2010 n’a pas été mis à jour de façon importante : des recherches plus récentes pourraient en changer les détails. Ses exemples et ses sondages sont surtout américains.$$),
 jsonb_build_object(
   'en', $$Current statistics, anything about Canadian services or law, or deciding what applies to one person. Its case examples use diagnostic language that shouldn't be applied to a member.$$,
   'fr', $$Des statistiques actuelles, ce qui touche aux services ou aux lois au Canada, ou décider de ce qui s’applique à une personne. Ses exemples de cas emploient un langage diagnostique à ne jamais appliquer à un membre.$$)),
('rotel-biological-psych', 'textbook',
 jsonb_build_object('en', $$Revised edition, 2024$$, 'fr', $$Édition révisée, 2024$$),
 jsonb_build_object('en', $$US open textbook project$$, 'fr', $$Projet américain de manuel libre$$),
 jsonb_build_object(
   'en', $$A recent textbook on how the brain and body relate to behaviour, with its references listed.$$,
   'fr', $$Un manuel récent sur les liens entre le cerveau, le corps et le comportement, avec ses références.$$),
 jsonb_build_object(
   'en', $$It explains biology at a general level. Its account of low serotonin and norepinephrine in low mood leans on older work, and later reviews, such as Moncrieff and colleagues in 2022, question the simple low-serotonin explanation.$$,
   'fr', $$Il explique la biologie de façon générale. Son explication liant une faible sérotonine et noradrénaline à l’humeur basse s’appuie sur des travaux plus anciens, et des revues plus récentes, comme celle de Moncrieff et ses collègues en 2022, remettent en question l’explication simple par le manque de sérotonine.$$),
 jsonb_build_object(
   'en', $$Explaining why one person feels the way they do, or anything about starting, stopping or changing medication.$$,
   'fr', $$Expliquer pourquoi une personne se sent comme elle se sent, ou tout ce qui touche au fait de commencer, cesser ou changer un médicament.$$)),
('bccampus-research-methods', 'textbook',
 jsonb_build_object('en', $$2nd Canadian edition, 2015$$, 'fr', $$2e édition canadienne, 2015$$),
 jsonb_build_object('en', $$Canadian edition; the methods apply widely$$, 'fr', $$Édition canadienne; les méthodes s’appliquent largement$$),
 jsonb_build_object(
   'en', $$A clear teaching text on how psychology studies are designed and where they can mislead.$$,
   'fr', $$Un texte d’enseignement clair sur la conception des études en psychologie et sur ce qui peut induire en erreur.$$),
 jsonb_build_object(
   'en', $$It teaches how to read research, not what's true about any health topic. Open science practices have kept moving since 2015.$$,
   'fr', $$Il enseigne à lire la recherche, pas ce qui est vrai sur un sujet de santé. Les pratiques de science ouverte ont continué d’évoluer depuis 2015.$$),
 jsonb_build_object(
   'en', $$Claims about any condition, symptom or treatment.$$,
   'fr', $$Des affirmations sur une condition, un symptôme ou un traitement.$$));

-- ── Draft topics ── [FR self-authored]
insert into public.portal_knowledge_topics
  (slug, area, sort, read_slug, title, summary, body, sureness, differences)
values
('sleep-and-mood', 'body_sleep', 10, 'sleep-hygiene',
 jsonb_build_object(
   'en', $$Why sleep and mood travel together$$,
   'fr', $$Pourquoi le sommeil et l’humeur vont souvent ensemble$$),
 jsonb_build_object(
   'en', $$Poor sleep and a low or anxious mood often show up together. Which one starts it is much harder to say.$$,
   'fr', $$Le mauvais sommeil et une humeur basse ou anxieuse se présentent souvent ensemble. Il est bien plus difficile de dire lequel commence.$$),
 jsonb_build_object(
   'en', $$A long stretch of poor sleep is linked with more anxiety and a harder time getting through the day. Research also ties it to memory trouble and a weaker response to infection.

It can run the other way too. Stress, money worries and strain in a relationship can all make sleep harder. Some people start to fear not sleeping, and that fear keeps them awake.

Changes in mood and changes in sleep also tend to arrive at the same time, which is part of why they're hard to pull apart. Seeing them move together doesn't tell you what's behind it for any one person.

The usual first steps are ordinary: a steady time to sleep and wake, a dark and cool room, less caffeine late in the day. They're general suggestions and won't all suit everyone. Our main source says sleep specialists generally try routine changes before medication.

Pauses in breathing during sleep are a separate matter and worth raising with a health care provider. So is any question about your own sleep or medication.$$,
   'fr', $$Une longue période de mauvais sommeil est associée à plus d’anxiété et à des journées plus difficiles. La recherche la relie aussi à des troubles de mémoire et à une moins bonne réponse aux infections.

L’inverse existe aussi. Le stress, les soucis d’argent et les tensions dans une relation peuvent tous nuire au sommeil. Certaines personnes en viennent à craindre de ne pas dormir, et cette crainte les garde éveillées.

Les changements d’humeur et de sommeil tendent aussi à arriver en même temps, ce qui explique en partie pourquoi il est difficile de les démêler. Les voir évoluer ensemble ne dit pas ce qui se passe chez une personne en particulier.

Les premiers pas habituels sont simples : des heures de coucher et de lever régulières, une chambre sombre et fraîche, moins de caféine en fin de journée. Ce sont des suggestions générales, et elles ne conviennent pas toutes à tout le monde. Notre source principale indique que les spécialistes du sommeil essaient généralement de changer les habitudes avant de passer aux médicaments.

Les pauses respiratoires pendant le sommeil sont une autre question, à aborder avec un professionnel de la santé. C’est aussi le cas de toute question sur votre propre sommeil ou vos médicaments.$$),
 jsonb_build_object(
   'en', $$Fairly sure that sleep and mood are linked, and that long sleep loss affects how people feel and function. Much less sure which comes first for a given person. Much of this page rests on a 2010 text, so newer research may refine the details.$$,
   'fr', $$Assez sûr que le sommeil et l’humeur sont liés, et qu’un long manque de sommeil touche la façon dont les gens se sentent et fonctionnent. Bien moins sûr de ce qui vient en premier chez une personne donnée. Une bonne partie de cette page repose sur un texte de 2010 : des recherches plus récentes pourraient en préciser les détails.$$),
 jsonb_build_object(
   'en', $$The introductory textbook starts from what lost sleep does to people. The biological psychology textbook lists sleep among the functions disrupted when mood changes. These are different starting points more than a contradiction. The research methods textbook explains why it's hard to settle: two things can be linked because either one causes the other, or because something else drives both.$$,
   'fr', $$Le manuel d’introduction part de ce que le manque de sommeil fait aux gens. Le manuel de psychologie biologique place le sommeil parmi les fonctions perturbées quand l’humeur change. Ce sont des points de départ différents plus qu’une contradiction. Le manuel de méthodes de recherche explique pourquoi c’est difficile à trancher : deux choses peuvent être liées parce que l’une cause l’autre, dans un sens ou dans l’autre, ou parce qu’autre chose agit sur les deux.$$)),
('when-worry-keeps-going', 'mind_mood', 20, 'suppressing-thoughts',
 jsonb_build_object(
   'en', $$When worry keeps going$$,
   'fr', $$Quand les soucis ne s’arrêtent pas$$),
 jsonb_build_object(
   'en', $$Worry is ordinary. Trying to force it out of your head tends not to work, and there are gentler things people try instead.$$,
   'fr', $$S’inquiéter est normal. Essayer de chasser un souci de force fonctionne rarement, et il existe des approches plus douces que les gens essaient.$$),
 jsonb_build_object(
   'en', $$Everyone worries. Often it's useful for a while, because it points at something that matters to you.

Pushing a thought away tends to backfire. In a well-known study, people asked not to think about a white bear for five minutes kept thinking about it. Many people notice the same thing with a worry at 2 a.m.

Some research suggests that putting worries into words, on paper or with someone you trust, is linked with feeling better. That's one reason journalling and talking things through are so common.

Worry can also show up in the body, as trouble sleeping, tense muscles or a hard time concentrating. Those have many possible causes.

If worry has stayed for months, feels out of proportion or gets in the way of work, sleep or people you care about, that's a good reason to talk with a health care provider. Only a professional can tell you what's going on for you.$$,
   'fr', $$Tout le monde s’inquiète. C’est souvent utile pendant un moment, parce que ça signale quelque chose qui compte pour vous.

Repousser une pensée tend à se retourner contre soi. Dans une étude bien connue, des personnes à qui on demandait de ne pas penser à un ours blanc pendant cinq minutes continuaient d’y penser. Bien des gens remarquent la même chose avec un souci à 2 h du matin.

Certaines recherches suggèrent que mettre ses soucis en mots, sur papier ou avec une personne de confiance, est associé à un mieux-être. C’est une des raisons pour lesquelles écrire un journal et en parler sont si courants.

Les soucis peuvent aussi se manifester dans le corps : difficulté à dormir, muscles tendus, mal à se concentrer. Ces signes ont bien des causes possibles.

Si les soucis durent depuis des mois, semblent démesurés ou nuisent au travail, au sommeil ou à vos relations, c’est une bonne raison d’en parler à un professionnel de la santé. Seul un professionnel peut vous dire ce qui se passe dans votre cas.$$),
 jsonb_build_object(
   'en', $$Fairly sure that forcing a thought away often fails in the short term. Less sure how far a five-minute lab task applies to real worries. This page rests on one textbook from 2010, so treat it as a starting point.$$,
   'fr', $$Assez sûr que chasser une pensée de force échoue souvent à court terme. Moins sûr de la portée d’un exercice de cinq minutes en laboratoire sur les vrais soucis. Cette page repose sur un seul manuel de 2010 : voyez-la comme un point de départ.$$),
 jsonb_build_object(
   'en', $$We only have one source here, so there's nothing to compare it with yet. The textbook presents expressing feelings as healthy, but much of the research behind that is correlational. People who open up may feel better for other reasons as well.$$,
   'fr', $$Nous n’avons qu’une source ici, donc rien à quoi la comparer pour l’instant. Le manuel présente l’expression des émotions comme bénéfique, mais une bonne part de la recherche sur ce point est corrélationnelle. Les personnes qui se confient vont peut-être mieux pour d’autres raisons aussi.$$)),
('reading-a-health-claim', 'reading_research', 30, null,
 jsonb_build_object(
   'en', $$How to read a health claim$$,
   'fr', $$Comment lire une affirmation sur la santé$$),
 jsonb_build_object(
   'en', $$A few questions that help when a headline says one thing causes another.$$,
   'fr', $$Quelques questions utiles quand un titre affirme qu’une chose en cause une autre.$$),
 jsonb_build_object(
   'en', $$Headlines often say one thing "leads to" another when the study only found that they go together. One study found that countries eating more chocolate won more Nobel prizes. Nobody should take that as advice to feed children more chocolate.

There are two usual reasons a link can mislead. The direction may be backwards: people who exercise are happier on average, but being happy might also get people moving. Or a third thing may drive both.

Experiments are the strongest way around this, because researchers randomly decide who gets what. Even then, one result isn't the last word. When large teams repeat earlier studies, some findings hold up and some don't.

Some questions to ask:

Was this an experiment, or did it just measure two things?
Who was studied, and are they anything like you?
Has anyone repeated it?
Who gains if you believe it?
Does it use the language of science without showing the research, or ignore research that goes against it?

A study describes people on average. It can't tell you what's going on for you, and a health care provider can help with that.$$,
   'fr', $$Les titres disent souvent qu’une chose « mène à » une autre alors que l’étude a seulement constaté qu’elles vont ensemble. Une étude a montré que les pays qui consomment plus de chocolat remportent plus de prix Nobel. Personne ne devrait y voir un conseil de donner plus de chocolat aux enfants.

Deux raisons expliquent souvent qu’un lien induise en erreur. Le sens peut être inversé : les personnes qui font de l’exercice sont en moyenne plus heureuses, mais être heureux peut aussi donner envie de bouger. Ou une troisième chose peut agir sur les deux.

Les expériences sont le meilleur moyen de contourner le problème, parce que les chercheurs décident au hasard qui reçoit quoi. Même là, un seul résultat n’est pas le dernier mot. Quand de grandes équipes refont d’anciennes études, certains résultats tiennent et d’autres non.

Quelques questions à poser :

S’agit-il d’une expérience, ou a-t-on seulement mesuré deux choses?
Qui a été étudié, et ces personnes vous ressemblent-elles?
Quelqu’un a-t-il refait l’étude?
Qui gagne si vous y croyez?
Emploie-t-on le langage de la science sans montrer la recherche, ou ignore-t-on celle qui dit le contraire?

Une étude décrit des personnes en moyenne. Elle ne peut pas vous dire ce qui se passe dans votre cas; un professionnel de la santé peut vous aider à ce sujet.$$),
 jsonb_build_object(
   'en', $$These are well-established ways of thinking about research, taught widely. They help you ask better questions, but they won't give you a verdict on any one claim.$$,
   'fr', $$Ce sont des façons bien établies de réfléchir à la recherche, largement enseignées. Elles aident à poser de meilleures questions, sans donner de verdict sur une affirmation en particulier.$$),
 null);

insert into public.portal_knowledge_topic_sources (topic_slug, source_key, sort, used_for)
values
('sleep-and-mood', 'libretexts-intro-psych', 10, jsonb_build_object(
  'en', $$What sleep loss does, what disturbs sleep, and common first steps$$,
  'fr', $$Les effets du manque de sommeil, ce qui le perturbe et les premiers pas habituels$$)),
('sleep-and-mood', 'rotel-biological-psych', 20, jsonb_build_object(
  'en', $$Sleep among the functions disrupted when mood changes$$,
  'fr', $$Le sommeil parmi les fonctions perturbées quand l’humeur change$$)),
('sleep-and-mood', 'bccampus-research-methods', 30, jsonb_build_object(
  'en', $$Why a link doesn't show which came first$$,
  'fr', $$Pourquoi un lien n’indique pas ce qui vient en premier$$)),
('when-worry-keeps-going', 'libretexts-intro-psych', 10, jsonb_build_object(
  'en', $$Trying to push thoughts away, and expressing feelings$$,
  'fr', $$Repousser ses pensées et exprimer ses émotions$$)),
('reading-a-health-claim', 'bccampus-research-methods', 10, jsonb_build_object(
  'en', $$Correlation and causation, experiments, replication, and pseudoscience$$,
  'fr', $$Corrélation et causalité, expériences, réplication et pseudoscience$$));
