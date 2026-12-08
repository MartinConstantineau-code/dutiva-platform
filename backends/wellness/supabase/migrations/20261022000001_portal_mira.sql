-- Portal P3: the agent layer — chat, memories, feedback, consent-scoped
-- retrieval, curated knowledge, self-screeners, self-help exercises.
-- Design notes:
-- * All member tables are owner-only (user_id = auth.uid()).
-- * portal_embeddings.scope='mira' rows exist ONLY for content the member
--   allowed Mira to read; revoking a share deletes the rows (handled in
--   code + the share-clearing path), not just a flag.
-- * match_portal_embeddings is callable by the service role only —
--   retrieval runs server-side; the anon key never bulk-reads embeddings.
-- * portal_knowledge / portal_exercises are product content: members
--   read, staff write (no client write policies at all).

create extension if not exists vector;

create table if not exists public.portal_chat_threads (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null default 'conversation',
  created_at timestamptz not null default now()
);
alter table public.portal_chat_threads enable row level security;
create policy portal_chat_threads_select_own on public.portal_chat_threads for select to authenticated using (user_id = auth.uid());
create policy portal_chat_threads_insert_own on public.portal_chat_threads for insert to authenticated with check (user_id = auth.uid());
create policy portal_chat_threads_update_own on public.portal_chat_threads for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_chat_threads_delete_own on public.portal_chat_threads for delete to authenticated using (user_id = auth.uid());

create table if not exists public.portal_chat_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.portal_chat_threads (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null check (role in ('member', 'mira')),
  content text not null,
  meta jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
alter table public.portal_chat_messages enable row level security;
create index if not exists portal_chat_messages_thread_idx on public.portal_chat_messages (thread_id, created_at);
create policy portal_chat_messages_select_own on public.portal_chat_messages for select to authenticated using (user_id = auth.uid());
create policy portal_chat_messages_insert_own on public.portal_chat_messages for insert to authenticated with check (user_id = auth.uid());
create policy portal_chat_messages_update_own on public.portal_chat_messages for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_chat_messages_delete_own on public.portal_chat_messages for delete to authenticated using (user_id = auth.uid());

create table if not exists public.portal_mira_memories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null default 'note',
  content text not null check (btrim(content) <> ''),
  source text not null check (source in ('member', 'mira_proposed')),
  created_at timestamptz not null default now(),
  forgotten_at timestamptz
);
alter table public.portal_mira_memories enable row level security;
create policy portal_mira_memories_select_own on public.portal_mira_memories for select to authenticated using (user_id = auth.uid());
create policy portal_mira_memories_insert_own on public.portal_mira_memories for insert to authenticated with check (user_id = auth.uid());
create policy portal_mira_memories_update_own on public.portal_mira_memories for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_mira_memories_delete_own on public.portal_mira_memories for delete to authenticated using (user_id = auth.uid());

create table if not exists public.portal_mira_feedback (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  message_id uuid not null references public.portal_chat_messages (id) on delete cascade,
  signal text not null check (signal in ('helpful', 'unhelpful')),
  created_at timestamptz not null default now()
);
alter table public.portal_mira_feedback enable row level security;
create policy portal_mira_feedback_select_own on public.portal_mira_feedback for select to authenticated using (user_id = auth.uid());
create policy portal_mira_feedback_insert_own on public.portal_mira_feedback for insert to authenticated with check (user_id = auth.uid());
create policy portal_mira_feedback_delete_own on public.portal_mira_feedback for delete to authenticated using (user_id = auth.uid());

create table if not exists public.portal_embeddings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  scope text not null check (scope in ('mira', 'member')),
  source_table text not null,
  source_id uuid not null,
  chunk_index int not null default 0,
  content text not null,
  embedding vector(1536),
  embedding_model text,
  created_at timestamptz not null default now(),
  unique (user_id, source_table, source_id, chunk_index, scope)
);
alter table public.portal_embeddings enable row level security;
create index if not exists portal_embeddings_user_idx on public.portal_embeddings (user_id, scope);
create policy portal_embeddings_select_own on public.portal_embeddings for select to authenticated using (user_id = auth.uid());
create policy portal_embeddings_insert_own on public.portal_embeddings for insert to authenticated with check (user_id = auth.uid());
create policy portal_embeddings_update_own on public.portal_embeddings for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_embeddings_delete_own on public.portal_embeddings for delete to authenticated using (user_id = auth.uid());

-- Server-side retrieval only: granted to service_role below, NOT to
-- anon/authenticated, so members can't bulk-pull the index.
create or replace function public.match_portal_embeddings(
  query_embedding vector(1536),
  match_user uuid,
  match_scope text,
  match_count int default 6
)
returns table (source_table text, source_id uuid, content text, similarity float)
language sql stable security definer set search_path = public
as $$
  select e.source_table, e.source_id, e.content,
         1 - (e.embedding <=> query_embedding) as similarity
  from public.portal_embeddings e
  where e.user_id = match_user
    and e.scope = match_scope
    and e.embedding is not null
  order by e.embedding <=> query_embedding
  limit match_count;
$$;
revoke all on function public.match_portal_embeddings(vector, uuid, text, int) from public, anon, authenticated;
grant execute on function public.match_portal_embeddings(vector, uuid, text, int) to service_role;

create table if not exists public.portal_knowledge (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  title text not null,
  body text not null,
  source_label text,
  source_url text,
  lang text not null default 'en',
  embedding vector(1536),
  created_at timestamptz not null default now()
);
alter table public.portal_knowledge enable row level security;
-- no member policies: the corpus is read server-side inside mira-chat only.

create table if not exists public.portal_screenings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  instrument text not null,
  score smallint not null,
  answers jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.portal_screenings enable row level security;
create policy portal_screenings_select_own on public.portal_screenings for select to authenticated using (user_id = auth.uid());
create policy portal_screenings_insert_own on public.portal_screenings for insert to authenticated with check (user_id = auth.uid());
create policy portal_screenings_delete_own on public.portal_screenings for delete to authenticated using (user_id = auth.uid());

create table if not exists public.portal_exercises (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  title jsonb not null,           -- {"en": "...", "fr": "..."}
  summary jsonb not null,
  steps jsonb not null,           -- {"en": [...], "fr": [...]}
  category text not null,
  source_label text,
  created_at timestamptz not null default now()
);
alter table public.portal_exercises enable row level security;
create policy portal_exercises_select_member
  on public.portal_exercises for select to authenticated using (true);

create table if not exists public.portal_exercise_runs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  exercise_id uuid not null references public.portal_exercises (id),
  proposed_by text not null check (proposed_by in ('member', 'mira')),
  status text not null default 'suggested' check (status in ('suggested', 'accepted', 'done', 'skipped')),
  reflection text,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);
alter table public.portal_exercise_runs enable row level security;
create policy portal_exercise_runs_select_own on public.portal_exercise_runs for select to authenticated using (user_id = auth.uid());
create policy portal_exercise_runs_insert_own on public.portal_exercise_runs for insert to authenticated with check (user_id = auth.uid());
create policy portal_exercise_runs_update_own on public.portal_exercise_runs for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_exercise_runs_delete_own on public.portal_exercise_runs for delete to authenticated using (user_id = auth.uid());

/* ── Seed: curated self-help exercises (established protocols) ────── */

insert into public.portal_exercises (slug, title, summary, steps, category, source_label) values
('thought-record',
 '{"en":"Thought record","fr":"Tableau de pensée"}',
 '{"en":"Write down a thought, the feeling it carried, and a kinder way to see it — the classic CBT worksheet.","fr":"Notez une pensée, l’émotion qu’elle portait et une façon plus douce de la voir — le classique exercice de TCC."}',
 '{"en":["What happened, in one line?","What went through your mind?","What did you feel, and how strong was it (0–10)?","What points for and against that thought?","What''s a fairer way to say it to yourself?"],"fr":["Que s''est-il passé, en une ligne ?","Qu''est-ce qui vous a traversé l’esprit ?","Qu''avez-vous ressenti, et à quelle intensité (0–10) ?","Qu''est-ce qui plaide pour et contre cette pensée ?","Quelle façon plus juste de vous le dire ?"]}',
 'cognitive', 'CBT workbook tradition'),
('behavioral-activation',
 '{"en":"One small thing","fr":"Un petit geste"}',
 '{"en":"Behavioral activation in miniature: pick one small, meaningful action and do it — momentum before motivation.","fr":"L’activation comportementale en miniature : choisissez un petit geste porteur de sens et faites-le — l’élan avant la motivation."}',
 '{"en":["Name one small thing that usually feels meaningful or pleasant.","Make it smaller until it takes under 10 minutes.","Decide when today you''ll do it.","Afterward, jot one line about how it went."],"fr":["Nommez une petite chose qui vous fait du bien d''habitude.","Réduisez-la jusqu''à moins de 10 minutes.","Décidez à quel moment vous la ferez aujourd''hui.","Après, notez une ligne sur comment ça s''est passé."]}',
 'behavioral', 'Behavioral activation (Martell & Addis tradition)'),
('wind-down',
 '{"en":"Wind-down ritual","fr":"Rituel de descente"}',
 '{"en":"A short sequence to signal the day is ending — a sleep-hygiene staple.","fr":"Une courte séquence qui signale la fin de la journée — un classique de l’hygiène de sommeil."}',
 '{"en":["Dim the lights for the last hour.","Screens away or on night mode — pick one.","Do one slow thing (wash, stretch, read a page).","Write tomorrow''s one thing on paper, then put it away."],"fr":["Baissez les lumières pour la dernière heure.","Écrans de côté ou en mode nuit — choisissez-en un.","Faites une chose lente (toilette, étirement, une page).","Écrivez la seule chose de demain sur papier, puis rangez-le."]}',
 'sleep', 'Sleep hygiene guidance'),
('grounding-54321',
 '{"en":"5-4-3-2-1 grounding","fr":"Ancrage 5-4-3-2-1"}',
 '{"en":"A sensory grounding exercise for busy moments — name what''s around you, one sense at a time.","fr":"Un exercice d’ancrage sensoriel pour les moments intenses — nommez ce qui vous entoure, un sens à la fois."}',
 '{"en":["5 things you can see.","4 things you can touch (touch them).","3 things you can hear.","2 things you can smell (or like the smell of).","1 slow breath before you continue."],"fr":["5 choses que vous voyez.","4 choses que vous pouvez toucher (touchez-les).","3 choses que vous entendez.","2 choses dont vous sentez l’odeur (ou aimez l’odeur).","1 respiration lente avant de continuer."]}',
 'grounding', 'Grounding technique tradition'),
('values-check',
 '{"en":"A line about what matters","fr":"Une ligne sur ce qui compte"}',
 '{"en":"A one-line values check — name what mattered today and one thing for tomorrow.","fr":"Un arrêt sur les valeurs en une ligne — nommez ce qui a compté aujourd’hui et une chose pour demain."}',
 '{"en":["What actually mattered to you today?","Did the day give it any room?","What''s one thing tomorrow could give it?"],"fr":["Qu''est-ce qui a vraiment compté pour vous aujourd''hui ?","La journée lui a-t-elle laissé de la place ?","Qu''est-ce que demain pourrait lui offrir ?"]}',
 'reflective', 'Values-work tradition (ACT-adjacent)');

/* ── Seed: curated psychoeducation corpus (Mira cites these) ──────── */

insert into public.portal_knowledge (slug, title, body, source_label, source_url) values
('sleep-hygiene',
 'Sleep and wind-down basics',
 'Common self-help guidance for better sleep includes keeping a regular sleep and wake time, dimming light in the last hour, reducing stimulating screen use before bed, and writing down tomorrow''s tasks to quiet a busy mind. These are general habits, not medical advice; persistent sleep trouble is worth raising with a professional.',
 'Sleep hygiene guidance (public)', 'https://www.camh.ca'),
('behavioral-activation',
 'Doing a small thing when motivation is low',
 'Behavioral activation is an established self-help strategy: action tends to come before motivation, not after. Picking one small, meaningful action — even a few minutes — and doing it is associated with improved mood over time. It is a self-help tool, not a treatment plan.',
 'Behavioral activation literature', null),
('anxiety-general',
 'Feeling anxious, in general terms',
 'Anxiety is a common human experience. General self-help approaches include slowing breathing, grounding through the senses (naming what you can see, touch, hear), keeping regular sleep and movement, and talking it through with someone. Persistent or intense anxiety is worth discussing with a professional; this is general information, not a diagnosis.',
 'CAMH public information', 'https://www.camh.ca'),
('thought-records',
 'Thought records, in general terms',
 'A thought record is a structured self-help worksheet from the cognitive-behavioural tradition: name the situation, the thought it triggered, the feeling and its strength, then look for a fairer way to see it. It helps some people notice patterns in their thinking. It is a self-help tool, not therapy.',
 'CBT self-help tradition', null),
('energy-and-rest',
 'Low energy days, in general terms',
 'Low energy has many ordinary causes — sleep, stress load, food, season, recovery. General self-help suggestions include shrinking the day''s expectations to one thing, keeping a gentle routine, light movement like a short walk, and protecting wind-down time. Ongoing exhaustion is worth mentioning to a professional.',
 'General wellness guidance', null),
('nonlinear-days',
 'Working with nonlinear days',
 'Some days simply do not go linearly — energy and focus arrive unevenly. Self-help strategies include flexible routines (a path, not a schedule), externalizing memory (lists, one visible next step), gentle timers, and self-kindness over self-criticism when the day derails. This is general information, not clinical advice.',
 'General wellness guidance', null);

comment on table public.portal_chat_threads is 'One conversation thread per member (v1 keeps a single ongoing thread).';
comment on table public.portal_chat_messages is 'Mira drawer messages. meta carries proposals, citations, tool-call records.';
comment on table public.portal_mira_memories is 'Deliberate memories only — member-stated or member-confirmed proposals. forgotten_at = "forget this".';
comment on table public.portal_embeddings is 'Consent-scoped retrieval index. scope=mira rows exist only for content shared with Mira; deleted when share revoked.';
comment on table public.portal_knowledge is 'Curated psychoeducation corpus Mira cites. Server-side read only.';
comment on table public.portal_screenings is 'Validated self-screeners (PHQ-9/GAD-7 style). Screening signals, never diagnoses.';
comment on table public.portal_exercises is 'Curated self-help catalog — established protocols only, low-risk families.';
comment on table public.portal_exercise_runs is 'Member engagement with an exercise. mira-suggested waits on member accept (propose-confirm).';
