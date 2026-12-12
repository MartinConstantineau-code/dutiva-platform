-- 0049_strategy_patch_atomic — rule and scope accepts patch one locked
-- strategy row. The edge used to read the JSONB document, mutate it, and
-- write it back; two accepts could lose one another, and a retried rule_add
-- appended the same rule again. The function owns the document-level merge;
-- a deterministic rule id makes the retry a replay.
begin;

create or replace function public.invest_patch_strategy(
  p_user uuid,
  p_strategy uuid,
  p_action text,
  p_rule jsonb,
  p_rule_ident text,
  p_symbols jsonb
) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_rules jsonb;
  v_scope jsonb;
  v_id text;
  v_exists boolean;
  v_merged jsonb;
begin
  if p_action not in ('rule_add', 'rule_tune', 'scope_add') then
    raise exception 'invalid_patch';
  end if;

  select s.rules, s.scope into v_rules, v_scope
    from public.invest_strategies s
   where s.id = p_strategy and s.user_id = p_user
   for update;
  if not found then
    raise exception 'strategy_not_found';
  end if;
  v_rules := coalesce(v_rules, '[]'::jsonb);
  v_scope := coalesce(v_scope, '{"watchlist":true,"symbols":[]}'::jsonb);
  if jsonb_typeof(v_rules) <> 'array' or jsonb_typeof(v_scope) <> 'object' then
    raise exception 'invalid_strategy_document';
  end if;

  if p_action = 'scope_add' then
    if p_symbols is null or jsonb_typeof(p_symbols) <> 'array' then
      raise exception 'incomplete_scope';
    end if;
    if jsonb_typeof(coalesce(v_scope->'symbols', '[]'::jsonb)) is distinct from 'array' then
      raise exception 'invalid_strategy_document';
    end if;
    select coalesce(jsonb_agg(x.sym), '[]'::jsonb) into v_merged
      from (
        select distinct sym
          from (
            select jsonb_array_elements_text(coalesce(v_scope->'symbols', '[]'::jsonb)) as sym
            union all
            select jsonb_array_elements_text(p_symbols) as sym
          ) merged_symbols
      ) x;
    v_scope := jsonb_set(v_scope, '{symbols}', v_merged, true);
  elsif p_action = 'rule_add' then
    if p_rule is null or jsonb_typeof(p_rule) <> 'object' then
      raise exception 'incomplete_rule';
    end if;
    v_id := nullif(p_rule->>'id', '');
    if v_id is null then
      raise exception 'incomplete_rule';
    end if;
    select exists (
      select 1 from jsonb_array_elements(v_rules) elem
       where elem->>'id' = v_id
    ) into v_exists;
    if v_exists then
      return 'replayed';
    end if;
    v_rules := v_rules || jsonb_build_array(p_rule);
  else
    if p_rule is null or jsonb_typeof(p_rule) <> 'object'
       or p_rule_ident is null or btrim(p_rule_ident) = '' then
      raise exception 'incomplete_rule';
    end if;
    select exists (
      select 1 from jsonb_array_elements(v_rules) elem
       where elem->>'id' = p_rule_ident
    ) into v_exists;
    if not v_exists then
      raise exception 'rule_not_found';
    end if;
    select coalesce(jsonb_agg(
      case when elems.elem->>'id' = p_rule_ident
        then p_rule || jsonb_build_object('id', p_rule_ident)
        else elems.elem
      end
      order by elems.ord
    ), '[]'::jsonb) into v_rules
      from jsonb_array_elements(v_rules) with ordinality as elems(elem, ord);
  end if;

  update public.invest_strategies
     set rules = v_rules,
         scope = v_scope
   where id = p_strategy and user_id = p_user;
  return 'ok';
end;
$$;

revoke execute on function public.invest_patch_strategy(uuid, uuid, text, jsonb, text, jsonb)
  from public, anon, authenticated;

commit;
