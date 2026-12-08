-- 0016_phantom_rule_edits — 0013 backfilled rule ids with an UPDATE, and
-- the audit trigger logged each one as an 'edited' event. Holders saw
-- "Edited — break rules · drift rules" on every thesis for a change they
-- never made. This removes exactly those events: an 'edited' event that
-- touched only rule fields, and whose rules before and after differ by
-- nothing but the added ids. Any real rule edit changes a metric, op,
-- value or title and is kept.
--
-- For future backfills: wrap the UPDATE in
--   alter table public.invest_theses disable trigger invest_theses_audit;
--   … update …
--   alter table public.invest_theses enable trigger invest_theses_audit;
-- so data-shape repairs never land in the holder's history.

begin;

create or replace function public.invest_rules_without_ids(rules jsonb) returns jsonb
language sql immutable as $$
  select coalesce(
    jsonb_agg(case when jsonb_typeof(r) = 'object' then r - 'id' else r end order by ord),
    '[]'::jsonb
  )
  from jsonb_array_elements(coalesce(rules, '[]'::jsonb)) with ordinality as t(r, ord);
$$;

with candidates as (
  select e.id, e.thesis_id, e.created_at, e.detail
  from public.invest_thesis_events e
  where e.kind = 'edited'
    and (e.detail -> 'fields') <@ '["breakRules","driftRules"]'::jsonb
    and jsonb_array_length(e.detail -> 'fields') > 0
),
-- The rules as they stood right after each event: the "prev" of the next
-- edit that touched the same field, or the live row when none followed.
after_state as (
  select c.id,
    coalesce(
      (select n.detail -> 'prev' -> 'breakRules'
         from public.invest_thesis_events n
        where n.thesis_id = c.thesis_id and n.kind = 'edited'
          and n.created_at > c.created_at
          and n.detail -> 'prev' ? 'breakRules'
        order by n.created_at limit 1),
      t.break_rules) as break_after,
    coalesce(
      (select n.detail -> 'prev' -> 'driftRules'
         from public.invest_thesis_events n
        where n.thesis_id = c.thesis_id and n.kind = 'edited'
          and n.created_at > c.created_at
          and n.detail -> 'prev' ? 'driftRules'
        order by n.created_at limit 1),
      t.drift_rules) as drift_after
  from candidates c
  join public.invest_theses t on t.id = c.thesis_id
)
delete from public.invest_thesis_events e
using candidates c, after_state a
where e.id = c.id and a.id = c.id
  and (not (c.detail -> 'prev' ? 'breakRules')
       or public.invest_rules_without_ids(c.detail -> 'prev' -> 'breakRules')
          = public.invest_rules_without_ids(a.break_after))
  and (not (c.detail -> 'prev' ? 'driftRules')
       or public.invest_rules_without_ids(c.detail -> 'prev' -> 'driftRules')
          = public.invest_rules_without_ids(a.drift_after));

drop function public.invest_rules_without_ids(jsonb);

commit;
