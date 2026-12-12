-- Predecessor rows without auth cascades do not keep the erased account key.
begin;

do $$
declare
  v_user uuid := 'eeeeeeee-0000-4000-8000-000000000401';
begin
  insert into auth.users(id, email) values (v_user, 'erase-interaction@example.test');
  insert into public.organization_admission_waitlist(user_id, email)
    values (v_user, 'erase-interaction@example.test');
  insert into public.organization_admission_log(event_type, user_id)
    values ('waitlist_joined', v_user);
  insert into public.documents(user_id, title)
    values (v_user, 'document');
end $$;

delete from auth.users where id = 'eeeeeeee-0000-4000-8000-000000000401';

do $$
declare
  v_user uuid := 'eeeeeeee-0000-4000-8000-000000000401';
  n integer;
begin
  select count(*) into n from public.organization_admission_waitlist
   where user_id = v_user or email = 'erase-interaction@example.test';
  if n <> 0 then raise exception 'admission waitlist kept the erased person'; end if;
  select count(*) into n from public.organization_admission_log where user_id = v_user;
  if n <> 0 then raise exception 'admission log kept the erased person key'; end if;
  select count(*) into n from public.documents where user_id = v_user;
  if n <> 0 then raise exception 'document kept the erased creator key'; end if;
  select count(*) into n from public.documents;
  if n <> 1 then raise exception 'organization document evidence was deleted'; end if;
end $$;

rollback;

select 'personal erasure predecessor rows passed' as result;
