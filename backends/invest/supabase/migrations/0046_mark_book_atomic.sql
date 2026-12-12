-- 0046_mark_book_atomic — the daily whole-portfolio mark is one upsert.
-- PostgREST cannot target the partial unique index used for account_id NULL,
-- so the edge used to delete the day's row and insert it again. A failure in
-- between erased the day's history. Postgres can target that index directly.
begin;

create or replace function public.invest_mark_book(
  p_user uuid,
  p_value numeric,
  p_currency text,
  p_mark_date date
) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_value is null or p_currency is null or btrim(p_currency) = '' or p_mark_date is null then
    raise exception 'invalid_book_mark';
  end if;
  insert into public.invest_book_snapshots
    (user_id, account_id, value, currency, mark_date)
  values
    (p_user, null, p_value, p_currency, p_mark_date)
  on conflict (user_id, mark_date) where account_id is null
  do update set
    value = excluded.value,
    currency = excluded.currency;
end;
$$;

revoke execute on function public.invest_mark_book(uuid, numeric, text, date)
  from public, anon, authenticated;

commit;
