-- 0013_rule_ids — every stored rule gets a stable id. Rules filed through
-- accept-suggestion carried none, so their dedupe keys fell back to the
-- title and re-fired (and re-drafted orders) on any rename or tune. New
-- writes mint ids server-side; this backfills the rows already stored.

begin;

create or replace function public.invest_rules_with_ids(rules jsonb) returns jsonb
language sql immutable as $$
  select coalesce(
    jsonb_agg(
      case
        when jsonb_typeof(r) = 'object' and coalesce(r ->> 'id', '') = ''
          then r || jsonb_build_object('id', gen_random_uuid()::text)
        else r
      end
      order by ord
    ),
    '[]'::jsonb
  )
  from jsonb_array_elements(coalesce(rules, '[]'::jsonb)) with ordinality as t(r, ord);
$$;

update public.invest_theses
  set break_rules = public.invest_rules_with_ids(break_rules),
      drift_rules = public.invest_rules_with_ids(drift_rules)
  where exists (select 1 from jsonb_array_elements(break_rules || drift_rules) r
                where coalesce(r ->> 'id', '') = '');

update public.invest_strategies
  set rules = public.invest_rules_with_ids(rules)
  where exists (select 1 from jsonb_array_elements(rules) r
                where coalesce(r ->> 'id', '') = '');

drop function public.invest_rules_with_ids(jsonb);

commit;
