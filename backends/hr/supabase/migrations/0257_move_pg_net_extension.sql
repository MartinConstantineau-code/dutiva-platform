-- 0257: move pg_net out of the public schema.
-- pg_net does not support ALTER EXTENSION ... SET SCHEMA, so the extension is
-- recreated in the extensions schema. Its only owned tables are the transient
-- HTTP request/response queues; cron calls reference net.http_post by name and
-- are recreated by the extension with the same signature.

create schema if not exists extensions;

do $move_pg_net$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    execute 'drop extension if exists pg_net cascade';
    execute 'create extension if not exists pg_net with schema extensions';
  end if;
end
$move_pg_net$;
