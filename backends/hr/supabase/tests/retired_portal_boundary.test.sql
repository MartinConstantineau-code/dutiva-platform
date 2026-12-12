-- Migration 0275: retired Invest/Wellness/Press portal residue has no
-- signed-in product API surface in the HR project and its auth-signup
-- residue triggers are gone. Tables intentionally remain for a separately
-- approved inventory/archive/erasure decision.
\set ON_ERROR_STOP on

do $$
declare
  bad text;
begin
  select string_agg(tablename, ', ' order by tablename) into bad
  from pg_tables
  where schemaname = 'public'
    and (tablename like 'invest\_%' escape '\'
      or tablename like 'health\_%' escape '\'
      or tablename like 'pr\_%' escape '\')
    and (
      has_table_privilege('authenticated', 'public.' || tablename, 'SELECT')
      or has_table_privilege('authenticated', 'public.' || tablename, 'INSERT')
      or has_table_privilege('authenticated', 'public.' || tablename, 'UPDATE')
      or has_table_privilege('authenticated', 'public.' || tablename, 'DELETE')
      or has_table_privilege('anon', 'public.' || tablename, 'SELECT')
    );

  assert bad is null, format('retired portal tables still exposed: %s', bad);

  assert not exists (
    select 1 from pg_trigger
    where not tgisinternal
      and tgrelid = 'auth.users'::regclass
      and tgname in (
        'invest_access_owner_signup',
        'health_access_dutiva_staff',
        'pr_access_dutiva_staff'
      )
  ), 'retired portal auth trigger remains';
end $$;

select 'retired portal boundary passed' as result;
