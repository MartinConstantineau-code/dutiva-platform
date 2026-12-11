-- 0042_invite_claim_atomic — the public invite rail is one database claim,
-- not a count followed by an insert.
--
-- invest-invite used to count the last hour/day and only then upsert. Two
-- concurrent requests could both read a count below the rail before either
-- row existed, so both were admitted. The edge function now delegates the
-- whole decision to this RPC. Its short transaction-scoped advisory lock is
-- the linearization point: concurrent claims are serialized, the loser sees
-- the winner's row, and the caps mean what they say.
--
-- The cap is over stored request rows, exactly as before. A duplicate email
-- does not create another row and therefore does not consume extra capacity.

begin;

create or replace function public.invest_claim_invite(
  p_email text,
  p_lang text,
  p_note text,
  p_ip_hash text,
  p_per_source integer,
  p_per_day integer
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_source_count integer;
  v_day_count integer;
begin
  if p_per_source is null or p_per_source < 1 or p_per_day is null or p_per_day < 1 then
    raise exception 'invalid_invite_limit';
  end if;

  -- One lock for both rails. Invite intake is low-volume; serializing the
  -- few milliseconds of count+insert is far better than admitting a burst.
  perform pg_advisory_xact_lock(hashtext('invest_claim_invite'));

  if p_ip_hash is not null then
    select count(*) into v_source_count
      from public.invest_invite_requests
     where ip_hash = p_ip_hash
       and created_at >= now() - interval '1 hour';
    if v_source_count >= p_per_source then
      return 'limited';
    end if;
  end if;

  select count(*) into v_day_count
    from public.invest_invite_requests
   where created_at >= now() - interval '1 day';
  if v_day_count >= p_per_day then
    return 'limited';
  end if;

  insert into public.invest_invite_requests(email, lang, note, ip_hash)
  values (p_email, p_lang, p_note, p_ip_hash)
  on conflict (email) do nothing;

  return 'ok';
end;
$$;

revoke all on function public.invest_claim_invite(text, text, text, text, integer, integer)
  from public, anon, authenticated;
grant execute on function public.invest_claim_invite(text, text, text, text, integer, integer)
  to service_role;

commit;
