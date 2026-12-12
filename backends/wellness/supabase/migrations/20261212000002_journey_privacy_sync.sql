-- The journey switches are consent state, not device decoration.
--
-- The vault keeps the member's per-entry choices (a check-in's
-- mira_reads, a page's shared_with_mira_at, a record item's
-- mira_shared). The four journey switches sit above them. Until now
-- they lived only in the device's encrypted store and shaped only the
-- embedding calls, while Mira's server-side context read the raw rows
-- those switches were meant to close. A switch therefore appeared
-- closed in the app while the rows still reached the model.
--
-- The member row now carries the four master switches. The core syncs
-- them; Mira's context treats a missing/null switch as open, the
-- behaviour before they existed. These are member-controlled consent
-- fields, so the member may write them on their own row.

alter table public.portal_members
  add column if not exists journey_mood_chart boolean not null default true,
  add column if not exists journey_milestones boolean not null default true,
  add column if not exists journey_journal boolean not null default true,
  add column if not exists journey_patterns boolean not null default true;

comment on column public.portal_members.journey_mood_chart is
  'Master consent switch: Mira may use check-ins whose own mira_reads choice is on.';
comment on column public.portal_members.journey_milestones is
  'Master consent switch: Mira may use record events whose own mira_shared choice is on.';
comment on column public.portal_members.journey_journal is
  'Master consent switch: Mira may use journal pages whose own shared_with_mira_at choice is set.';
comment on column public.portal_members.journey_patterns is
  'Master consent switch: Mira may use pattern memories whose own consent is on.';

grant update (
  journey_mood_chart,
  journey_milestones,
  journey_journal,
  journey_patterns
) on public.portal_members to authenticated;

-- The atomic embedding swap is the consent authority too. A closed
-- journey switch means no new vectors even when the row's own choice
-- stays on; the core revokes what was already indexed, and a race or a
-- staff backfill cannot put it back.
create or replace function public.replace_embeddings(
  uid uuid,
  src_table text,
  src_id uuid,
  rows jsonb
)
returns int
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  consented boolean;
  n int := 0;
begin
  perform pg_advisory_xact_lock(hashtext(uid::text || ':' || src_table || ':' || src_id::text));

  if src_table = 'portal_journal_entries' then
    select e.shared_with_mira_at is not null
       and coalesce(m.journey_journal, true)
      into consented
      from public.portal_journal_entries e
      left join public.portal_members m on m.user_id = e.user_id
     where e.id = src_id and e.user_id = uid;
  elsif src_table = 'portal_checkins' then
    select c.mira_reads
       and coalesce(btrim(c.note), '') <> ''
       and coalesce(m.journey_mood_chart, true)
      into consented
      from public.portal_checkins c
      left join public.portal_members m on m.user_id = c.user_id
     where c.id = src_id and c.user_id = uid;
  else
    raise exception 'unsupported source table %', src_table;
  end if;

  delete from public.portal_embeddings
    where user_id = uid and scope = 'mira' and source_table = src_table and source_id = src_id;

  if coalesce(consented, false) then
    insert into public.portal_embeddings
      (user_id, scope, source_table, source_id, chunk_index, content, embedding, embedding_1024, embedding_model)
    select uid, 'mira', src_table, src_id,
           (r->>'chunk_index')::int,
           r->>'content',
           (r->>'embedding')::vector,
           (r->>'embedding_1024')::vector,
           r->>'embedding_model'
      from jsonb_array_elements(rows) r;
    get diagnostics n = row_count;
  end if;
  return n;
end;
$$;

revoke all on function public.replace_embeddings(uuid, text, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.replace_embeddings(uuid, text, uuid, jsonb) to service_role;
