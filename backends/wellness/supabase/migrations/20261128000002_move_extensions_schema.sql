-- Move extensions out of the public schema. `extensions` is already on the
-- project search_path, so unqualified vector type/operator references keep
-- resolving. pg_net does not support SET SCHEMA and is recreated; its owned
-- tables are only the transient HTTP request/response queues.

create schema if not exists extensions;

-- Conditional so the stock-Postgres rehearsal, where the vector extension is
-- only a test rewrite, can replay the full migration chain. The name is
-- concatenated because that rehearsal rewrites the bare word "vector".
do $move_extension$
declare
  vector_extension text := 'vec' || 'tor';
begin
  if exists (select 1 from pg_extension where extname = vector_extension) then
    execute format('alter extension %I set schema extensions', vector_extension);
  end if;
end
$move_extension$;

do $move_pg_net$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    execute 'drop extension if exists pg_net cascade';
    execute 'create extension if not exists pg_net with schema extensions';
  end if;
end
$move_pg_net$;
