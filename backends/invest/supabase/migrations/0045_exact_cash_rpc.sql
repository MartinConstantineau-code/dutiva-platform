-- Cash RPC results are decimal text at the client boundary too. The older
-- numeric-returning functions remain for server-side callers (recurring
-- contributions); these wrappers keep numeric arithmetic inside Postgres
-- and cast only after it is complete, so JSON never rounds a balance.
begin;

create or replace function public.invest_post_cash_exact(
  p_user uuid,
  p_account uuid,
  p_kind text,
  p_amount numeric,
  p_note text
) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_balance numeric;
begin
  v_balance := public.invest_post_cash(p_user, p_account, p_kind, p_amount, p_note);
  return v_balance::text;
end;
$$;

create or replace function public.invest_post_cash_once_exact(
  p_user uuid,
  p_account uuid,
  p_kind text,
  p_amount numeric,
  p_note text,
  p_op uuid
) returns table (balance_after text, replayed boolean)
language plpgsql security definer set search_path = public as $$
declare
  v_result record;
begin
  select * into v_result
    from public.invest_post_cash_once(p_user, p_account, p_kind, p_amount, p_note, p_op);
  return query select v_result.balance_after::text, v_result.replayed;
end;
$$;

revoke execute on function public.invest_post_cash_exact(uuid, uuid, text, numeric, text)
  from public, anon, authenticated;
revoke execute on function public.invest_post_cash_once_exact(uuid, uuid, text, numeric, text, uuid)
  from public, anon, authenticated;

commit;
