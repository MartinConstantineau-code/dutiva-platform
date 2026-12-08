-- The Knowledge Centre's review desk: what a draft rests on, what needs a
-- person's eye, and a record of every decision.
--
--   evidence  passages from the source that back a draft, each checked word
--             for word against the extract by scripts/draftKnowledge.mjs.
--   flags     what the drafting checks want a person to look at.
--
-- Staff act only through review_knowledge_item(), which refuses anyone else.
-- A topic can't be published until every source it cites has an approved
-- appraisal and is still active. Sending an approved appraisal back takes it
-- out of Mira's context on her next turn, and a published topic off the
-- member's shelf at once.

alter table public.portal_knowledge_appraisals
  add column evidence jsonb not null default '[]'::jsonb,
  add column flags jsonb not null default '[]'::jsonb,
  add column review_note text;

alter table public.portal_knowledge_topics
  add column evidence jsonb not null default '[]'::jsonb,
  add column flags jsonb not null default '[]'::jsonb,
  add column review_note text;

create table public.portal_knowledge_reviews (
  id         bigint generated always as identity primary key,
  item_kind  text not null check (item_kind in ('appraisal','topic')),
  item_key   text not null,
  action     text not null check (action in ('approve','publish','send_back','retire')),
  note       text,
  reviewer   uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
alter table public.portal_knowledge_reviews enable row level security;
revoke all on public.portal_knowledge_reviews from anon, authenticated;

create or replace function public.list_knowledge_review()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_staff() then
    raise exception 'staff only' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'appraisals', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'source_key', a.source_key,
        'source_title', s.title,
        'source_url', s.source_url,
        'source_status', s.status,
        'license', s.license,
        'source_type', a.source_type,
        'published', a.published,
        'jurisdiction', a.jurisdiction,
        'strengths', a.strengths,
        'limits', a.limits,
        'not_for', a.not_for,
        'status', a.status,
        'evidence', a.evidence,
        'flags', a.flags,
        'review_note', a.review_note
      ) order by a.status desc, s.title), '[]'::jsonb)
      from public.portal_knowledge_appraisals a
      join public.portal_knowledge_sources s on s.key = a.source_key
    ),
    'topics', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'slug', t.slug,
        'area', t.area,
        'title', t.title,
        'summary', t.summary,
        'body', t.body,
        'sureness', t.sureness,
        'differences', t.differences,
        'status', t.status,
        'evidence', t.evidence,
        'flags', t.flags,
        'review_note', t.review_note,
        'sources', (
          select coalesce(jsonb_agg(jsonb_build_object(
            'key', s.key,
            'title', s.title,
            'license', s.license,
            'source_status', s.status,
            'appraisal_status', a.status
          ) order by ts.sort), '[]'::jsonb)
          from public.portal_knowledge_topic_sources ts
          join public.portal_knowledge_sources s on s.key = ts.source_key
          left join public.portal_knowledge_appraisals a on a.source_key = ts.source_key
          where ts.topic_slug = t.slug
        )
      ) order by t.status, t.sort), '[]'::jsonb)
      from public.portal_knowledge_topics t
      where t.status <> 'retired'
    )
  );
end;
$$;
revoke all on function public.list_knowledge_review() from public, anon;
grant execute on function public.list_knowledge_review() to authenticated;

create or replace function public.review_knowledge_item(
  p_kind text,
  p_key text,
  p_action text,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not public.is_staff() then
    raise exception 'staff only' using errcode = '42501';
  end if;
  if p_action = 'send_back' and v_note is null then
    raise exception 'note_required' using errcode = 'P0001';
  end if;

  if p_kind = 'appraisal' and p_action = 'approve' then
    update public.portal_knowledge_appraisals
      set status = 'approved', reviewed_at = now(), review_note = null, updated_at = now()
      where source_key = p_key;
  elsif p_kind = 'appraisal' and p_action = 'send_back' then
    update public.portal_knowledge_appraisals
      set status = 'draft', reviewed_at = null, review_note = v_note, updated_at = now()
      where source_key = p_key;
  elsif p_kind = 'topic' and p_action = 'publish' then
    if not exists (
      select 1 from public.portal_knowledge_topic_sources where topic_slug = p_key
    ) or exists (
      select 1 from public.portal_knowledge_topic_sources ts
      join public.portal_knowledge_sources s on s.key = ts.source_key
      left join public.portal_knowledge_appraisals a on a.source_key = ts.source_key
      where ts.topic_slug = p_key
        and (s.status <> 'active' or a.status is distinct from 'approved')
    ) then
      raise exception 'sources_not_approved' using errcode = 'P0001';
    end if;
    update public.portal_knowledge_topics
      set status = 'published', reviewed_at = now(), review_note = null, updated_at = now()
      where slug = p_key;
  elsif p_kind = 'topic' and p_action = 'send_back' then
    update public.portal_knowledge_topics
      set status = 'draft', reviewed_at = null, review_note = v_note, updated_at = now()
      where slug = p_key;
  elsif p_kind = 'topic' and p_action = 'retire' then
    update public.portal_knowledge_topics
      set status = 'retired', updated_at = now()
      where slug = p_key;
  else
    raise exception 'bad_action' using errcode = 'P0001';
  end if;

  if not found then
    raise exception 'not_found' using errcode = 'P0001';
  end if;

  insert into public.portal_knowledge_reviews (item_kind, item_key, action, note, reviewer)
    values (p_kind, p_key, p_action, v_note, auth.uid());
end;
$$;
revoke all on function public.review_knowledge_item(text, text, text, text) from public, anon;
grant execute on function public.review_knowledge_item(text, text, text, text) to authenticated;
