set role authenticated;
select set_config('request.jwt.claim.sub', '99999999-9999-4999-8999-999999999999', false);
select set_config('request.jwt.claim.role', 'authenticated', false);
begin;
select public.portal_memory_v2_apply(
  '99999999-0000-4000-8000-00000000000a',
  'grant', '19191919-1919-4919-8919-191919191919', 0, 0, null)->>'result';
select pg_sleep(1.2);
commit;
