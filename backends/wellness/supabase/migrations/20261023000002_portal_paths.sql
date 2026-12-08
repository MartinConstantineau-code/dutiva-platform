-- Growth paths: curated multi-step programs the member moves through at
-- their own pace. Catalog is member-readable (same posture as
-- portal_exercises); enrollments are strictly owner-RLS. Steps may link
-- a portal_exercises slug so a step can run the drawer-guided exercise.

create table if not exists public.portal_paths (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  title jsonb not null,            -- {"en": "...", "fr": "..."}
  summary jsonb not null,          -- {"en": "...", "fr": "..."}
  theme text not null,
  created_at timestamptz not null default now()
);
alter table public.portal_paths enable row level security;
create policy portal_paths_select_member
  on public.portal_paths for select to authenticated using (true);

create table if not exists public.portal_path_steps (
  id uuid primary key default gen_random_uuid(),
  path_id uuid not null references public.portal_paths (id) on delete cascade,
  position int not null,
  title jsonb not null,            -- {"en": "...", "fr": "..."}
  body jsonb not null,             -- {"en": "...", "fr": "..."} — one or two lines of guidance
  exercise_slug text,              -- optional link into portal_exercises
  unique (path_id, position)
);
alter table public.portal_path_steps enable row level security;
create policy portal_path_steps_select_member
  on public.portal_path_steps for select to authenticated using (true);

create table if not exists public.portal_path_enrollments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  path_id uuid not null references public.portal_paths (id),
  status text not null default 'active' check (status in ('active', 'finished', 'dropped')),
  done_positions int[] not null default '{}',
  started_at timestamptz not null default now(),
  finished_at timestamptz
);
alter table public.portal_path_enrollments enable row level security;
create policy portal_path_enrollments_select_own on public.portal_path_enrollments for select to authenticated using (user_id = auth.uid());
create policy portal_path_enrollments_insert_own on public.portal_path_enrollments for insert to authenticated with check (user_id = auth.uid());
create policy portal_path_enrollments_update_own on public.portal_path_enrollments for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_path_enrollments_delete_own on public.portal_path_enrollments for delete to authenticated using (user_id = auth.uid());
-- one active enrollment per path per member
create unique index if not exists portal_path_enrollments_one_active
  on public.portal_path_enrollments (user_id, path_id) where status = 'active';

/* ── Seed: starter paths (self-authored, hedged, non-clinical) ────── */

insert into public.portal_paths (slug, title, summary, theme) values
('gentle-evenings',
 '{"en":"Gentle evenings","fr":"Des soirées douces"}',
 '{"en":"Four small steps toward easier nights — a wind-down, a noticing practice, and a place to put tomorrow.","fr":"Quatre petits pas vers des nuits plus faciles — un rituel de descente, une pratique d’observation et un endroit où déposer demain."}',
 'sleep'),
('working-with-worry',
 '{"en":"Working with worry","fr":"Composer avec le souci"}',
 '{"en":"Four steps for the days your mind loops — name it, ground it, look at it fairly.","fr":"Quatre pas pour les jours où l’esprit tourne en boucle — le nommer, s’enraciner, le regarder justement."}',
 'worry'),
('one-small-thing',
 '{"en":"One small thing","fr":"Une petite chose"}',
 '{"en":"Four steps built on a simple idea: action often comes before motivation, not after.","fr":"Quatre pas bâtis sur une idée simple : l’action vient souvent avant la motivation, pas après."}',
 'energy');

insert into public.portal_path_steps (path_id, position, title, body, exercise_slug)
select p.id, s.position, s.title::jsonb, s.body::jsonb, s.exercise_slug
from public.portal_paths p
join (values
  ('gentle-evenings', 1, '{"en":"Try a wind-down","fr":"Essayez une descente"}', '{"en":"Tonight, run the wind-down ritual once — lights low, one slow thing, tomorrow parked on paper.","fr":"Ce soir, faites le rituel de descente une fois — lumières basses, une chose lente, demain déposé sur papier."}', 'wind-down'),
  ('gentle-evenings', 2, '{"en":"Notice your evening","fr":"Observez votre soirée"}', '{"en":"Without changing anything, jot one line: when did the day actually start feeling finished?","fr":"Sans rien changer, notez une ligne : à quel moment la journée a-t-elle vraiment commencé à se terminer ?"}', null),
  ('gentle-evenings', 3, '{"en":"Park tomorrow","fr":"Garez demain"}', '{"en":"Before bed, write tomorrow’s one thing down somewhere outside your head.","fr":"Avant de dormir, écrivez la seule chose de demain quelque part hors de votre tête."}', null),
  ('gentle-evenings', 4, '{"en":"Look back gently","fr":"Regardez en arrière, doucement"}', '{"en":"In your journal, one honest line on the week’s evenings — what helped, even a little?","fr":"Dans votre journal, une ligne honnête sur les soirées de la semaine — qu’est-ce qui a aidé, même un peu ?"}', 'values-check'),
  ('working-with-worry', 1, '{"en":"Name one loop","fr":"Nommez une boucle"}', '{"en":"Pick the worry that visits most. Write it as one plain sentence, nothing more.","fr":"Choisissez le souci qui revient le plus. Écrivez-le en une phrase simple, rien de plus."}', null),
  ('working-with-worry', 2, '{"en":"Ground in the moment","fr":"S’ancrer dans l’instant"}', '{"en":"When the loop starts, run 5-4-3-2-1 grounding once — five things you see, down to one breath.","fr":"Quand la boucle démarre, faites l’ancrage 5-4-3-2-1 une fois — cinq choses vues, jusqu’à une respiration."}', 'grounding-54321'),
  ('working-with-worry', 3, '{"en":"Look at it fairly","fr":"Le regarder justement"}', '{"en":"Run the worry through a thought record — what points for it, what against, what’s a fairer line?","fr":"Passez le souci au tableau de pensée — qu’est-ce qui plaide pour, contre, et quelle ligne est plus juste ?"}', 'thought-record'),
  ('working-with-worry', 4, '{"en":"Keep what helped","fr":"Gardez ce qui a aidé"}', '{"en":"One journal line: which step actually moved the loop, even slightly? That’s yours to keep.","fr":"Une ligne de journal : quelle étape a vraiment déplacé la boucle, même un peu ? Elle est à vous."}', null),
  ('one-small-thing', 1, '{"en":"Shrink one thing","fr":"Réduisez une chose"}', '{"en":"Pick one small, meaningful action. Make it smaller until it takes under ten minutes. Do it today.","fr":"Choisissez un petit geste porteur de sens. Réduisez-le à moins de dix minutes. Faites-le aujourd’hui."}', 'behavioral-activation'),
  ('one-small-thing', 2, '{"en":"Repeat, smaller","fr":"Répétez, plus petit"}', '{"en":"Same thing or smaller — again today. Momentum first; motivation follows.","fr":"La même chose, ou plus petit — encore aujourd’hui. L’élan d’abord ; la motivation suit."}', null),
  ('one-small-thing', 3, '{"en":"Notice the after","fr":"Remarquez l’après"}', '{"en":"After today’s small thing, one line: how did you feel in the ten minutes after it?","fr":"Après le petit geste du jour, une ligne : comment vous sentiez-vous dans les dix minutes suivantes ?"}', null),
  ('one-small-thing', 4, '{"en":"Choose your next","fr":"Choisissez votre prochain"}', '{"en":"What small thing earned a place in tomorrow? Write it where tomorrow-you will see it.","fr":"Quel petit geste a mérité une place demain ? Écrivez-le là où le vous-de-demain le verra."}', 'values-check')
) as s(path_slug, position, title, body, exercise_slug)
  on p.slug = s.path_slug;
