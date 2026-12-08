-- Library reads: the curated psychoeducation corpus becomes member-
-- browsable. It is product content (no member data), so a plain
-- authenticated select is correct — same shape as portal_exercises.
-- FR rows ride the existing lang column as <slug>-fr variants; Mira's
-- context filters by member locale so each language cites its own.

drop policy if exists portal_knowledge_select_member on public.portal_knowledge;
create policy portal_knowledge_select_member on public.portal_knowledge
  for select to authenticated using (true);

insert into public.portal_knowledge (slug, title, body, source_label, source_url, lang) values
('sleep-hygiene-fr',
 'Sommeil et rituel de fin de journée',
 'Pour mieux dormir, les conseils d’entraide courants suggèrent des heures de coucher et de lever régulières, une lumière tamisée la dernière heure, moins d’écrans stimulants avant le lit, et d’écrire les tâches de demain pour apaiser un esprit occupé. Ce sont des habitudes générales, pas un avis médical ; un trouble du sommeil qui persiste mérite d’être abordé avec un professionnel.',
 'Sleep hygiene guidance (public)', 'https://www.camh.ca', 'fr'),
('behavioral-activation-fr',
 'Un petit geste quand la motivation manque',
 'L’activation comportementale est une stratégie d’entraide reconnue : l’action précède souvent la motivation, et non l’inverse. Choisir un petit geste porteur de sens — même quelques minutes — et le faire est associé à une meilleure humeur avec le temps. C’est un outil d’entraide, pas un plan de traitement.',
 'Behavioral activation literature', null, 'fr'),
('anxiety-general-fr',
 'Se sentir anxieux, en termes généraux',
 'L’anxiété fait partie de l’expérience humaine. Les approches d’entraide générales incluent ralentir sa respiration, s’ancrer par les sens (nommer ce qu’on voit, touche, entend), garder un sommeil et des mouvements réguliers, et en parler avec quelqu’un. Une anxiété persistante ou intense mérite d’en discuter avec un professionnel ; ceci est de l’information générale, pas un diagnostic.',
 'CAMH public information', 'https://www.camh.ca', 'fr'),
('thought-records-fr',
 'Le tableau de pensée, en termes généraux',
 'Le tableau de pensée est un exercice structuré de la tradition cognitivo-comportementale : nommer la situation, la pensée qu’elle a déclenchée, l’émotion et son intensité, puis chercher une façon plus juste de la voir. Il aide certaines personnes à repérer des schémas dans leur pensée. C’est un outil d’entraide, pas une thérapie.',
 'CBT self-help tradition', null, 'fr'),
('energy-and-rest-fr',
 'Les journées de basse énergie, en termes généraux',
 'La basse énergie a beaucoup de causes ordinaires — sommeil, charge de stress, alimentation, saison, récupération. Les suggestions d’entraide générales incluent réduire la journée à une chose, garder une routine douce, un mouvement léger comme une courte marche, et protéger le temps de descente. Un épuisement qui dure mérite d’être mentionné à un professionnel.',
 'General wellness guidance', null, 'fr'),
('nonlinear-days-fr',
 'Composer avec les journées non linéaires',
 'Certaines journées ne sont tout simplement pas linéaires — l’énergie et la concentration arrivent par à-coups. Les stratégies d’entraide incluent des routines flexibles (un parcours, pas un horaire), externaliser la mémoire (listes, une prochaine étape visible), des minuteurs doux, et la bienveillance envers soi quand la journée déraille. Ceci est de l’information générale, pas un avis clinique.',
 'General wellness guidance', null, 'fr');

comment on table public.portal_knowledge is 'Curated psychoeducation corpus — member-readable (Library reads) and cited by Mira, scoped to the member''s language.';
