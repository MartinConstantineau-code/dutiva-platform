-- 0069 — recurring contributions and cash postings repeat the member cash
-- boundary inside PostgreSQL. The core accepts a single cash entry only when
-- it is positive, at most 1,000,000,000 and carries at most two fractional
-- digits. Before this migration PostgreSQL's broader numeric domain accepted
-- larger, over-precision and zero recurring rows directly, and the service
-- cash RPCs accepted larger or over-precision amounts even though no current
-- client core may send them.

create or replace function public.invest_member_cash_amount_valid(p_amount numeric)
returns boolean
language sql immutable set search_path = public as $$
  select case
    when p_amount is null then false
    when not (p_amount < 'Infinity'::numeric) then false
    when p_amount <= 0 or p_amount > 1000000000 then false
    else scale(p_amount) <= 2
  end;
$$;

create or replace function public.invest_post_cash(
  p_user uuid,
  p_account uuid,
  p_kind text,
  p_amount numeric,
  p_note text
) returns numeric
language plpgsql security definer set search_path = public as $$
declare
  v_balance numeric;
  v_currency text;
begin
  if p_kind not in ('deposit', 'withdrawal', 'dividend') then
    raise exception 'invalid_kind';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'amount_nonpositive';
  end if;
  if not public.invest_member_cash_amount_valid(p_amount) then
    raise exception 'invalid_amount';
  end if;
  update invest_accounts
    set cash_balance = cash_balance
      + case when p_kind = 'withdrawal' then -p_amount else p_amount end
    where id = p_account and user_id = p_user
    returning cash_balance, base_currency into v_balance, v_currency;
  if not found then
    raise exception 'account_not_found';
  end if;
  if v_balance < 0 then
    raise exception 'overdraft'; -- rolls the balance change back
  end if;
  insert into invest_cash_events
    (user_id, account_id, kind, amount, currency, note, balance_after)
    values (p_user, p_account, p_kind, p_amount, v_currency, p_note, v_balance);
  return v_balance;
end;
$$;

create or replace function public.invest_post_cash_once(
  p_user uuid,
  p_account uuid,
  p_kind text,
  p_amount numeric,
  p_note text,
  p_op uuid
) returns table (balance_after numeric, replayed boolean)
language plpgsql security definer set search_path = public as $$
declare
  v_balance numeric;
  v_currency text;
  v_prior record;
begin
  if p_op is null then
    raise exception 'invalid_op_id';
  end if;
  if p_kind not in ('deposit', 'withdrawal', 'dividend') then
    raise exception 'invalid_kind';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'amount_nonpositive';
  end if;
  if not public.invest_member_cash_amount_valid(p_amount) then
    raise exception 'invalid_amount';
  end if;

  -- Lock the account first: concurrent retries of one op serialize here,
  -- so the replay check below sees the first attempt's row.
  perform 1 from invest_accounts
    where id = p_account and user_id = p_user
    for update;
  if not found then
    raise exception 'account_not_found';
  end if;

  select e.account_id, e.kind, e.amount, e.note, e.balance_after into v_prior
    from invest_cash_events e
    where e.user_id = p_user and e.op_id = p_op;
  if found then
    if v_prior.account_id is distinct from p_account
       or v_prior.kind is distinct from p_kind
       or v_prior.amount is distinct from p_amount
       or v_prior.note is distinct from p_note then
      raise exception 'op_id_conflict';
    end if;
    return query select v_prior.balance_after, true;
    return;
  end if;

  update invest_accounts
    set cash_balance = cash_balance
      + case when p_kind = 'withdrawal' then -p_amount else p_amount end
    where id = p_account and user_id = p_user
    returning cash_balance, base_currency into v_balance, v_currency;
  if v_balance < 0 then
    raise exception 'overdraft'; -- rolls the balance change back
  end if;
  insert into invest_cash_events
    (user_id, account_id, kind, amount, currency, note, balance_after, op_id)
    values (p_user, p_account, p_kind, p_amount, v_currency, p_note, v_balance, p_op);
  return query select v_balance, false;
end;
$$;

-- Trailing zeros beyond cents are representation-only in rows that already
-- equal their cent-truncated value. Canonicalize only those rows. A truly
-- nonpositive, over-boundary or nonzero-sub-cent row is not corrected here:
-- validating the constraint fails the migration closed rather than inventing
-- a monetary repair.
update public.invest_recurring_contributions
   set amount = trunc(amount, 2)
 where amount > 0
   and amount <= 1000000000
   and scale(amount) > 2
   and amount = trunc(amount, 2);

alter table public.invest_recurring_contributions
  drop constraint if exists invest_recurring_amount_member_bounds;
alter table public.invest_recurring_contributions
  add constraint invest_recurring_amount_member_bounds
  check (public.invest_member_cash_amount_valid(amount));

-- The helper remains executable by client roles because PostgreSQL evaluates
-- the table constraint as the writing role. It returns only a boolean and
-- reads no tables.
revoke execute on function public.invest_post_cash(uuid, uuid, text, numeric, text)
  from public, anon, authenticated;
revoke execute on function public.invest_post_cash_once(uuid, uuid, text, numeric, text, uuid)
  from public, anon, authenticated;
