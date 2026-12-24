-- 0020 — keep pgcrypto in Supabase's extensions schema. The row-sync RPC
-- resolves extensions.digest explicitly; installing or leaving pgcrypto in
-- another schema makes every sync admission fail at runtime.

create schema if not exists extensions;
do $$
declare
  v_ext_schema text;
begin
  select n.nspname into v_ext_schema
    from pg_extension e
    join pg_namespace n on n.oid = e.extnamespace
   where e.extname = 'pgcrypto';
  if v_ext_schema is null then
    execute 'create extension pgcrypto with schema extensions';
  elsif v_ext_schema <> 'extensions' then
    execute 'alter extension pgcrypto set schema extensions';
  end if;
end $$;
