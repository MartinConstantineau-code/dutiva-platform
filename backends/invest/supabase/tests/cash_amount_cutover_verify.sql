do $$
declare
  amount_text text;
  validated boolean;
begin
  select amount::text into amount_text
    from public.invest_recurring_contributions
   where id = '12121212-6666-4666-8666-666666666666';
  if amount_text is distinct from '100.25' then
    raise exception 'cash amount cutover preserved %, expected 100.25', amount_text;
  end if;
  select convalidated into validated
    from pg_constraint
   where conrelid = 'public.invest_recurring_contributions'::regclass
     and conname = 'invest_recurring_amount_member_bounds';
  if validated is not true then
    raise exception 'cash amount constraint is not validated';
  end if;
  raise notice 'cash amount cutover verification passed';
end $$;
