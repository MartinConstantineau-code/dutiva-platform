-- Library lifecycle-sweep scheduler migration validation against plain
-- PostgreSQL. The disposable server normally lacks pg_cron/pg_net/Vault, so
-- this proves migration safety and privilege boundaries, not production
-- scheduling. Production scheduling still requires hosted smoke evidence.
\set ON_ERROR_STOP on
\ir supabase_standin.sql
\ir ../migrations/20261217000000_library_schema.sql
\ir ../migrations/20261217010000_library_storage.sql
\ir ../migrations/20261217020000_library_sync.sql
\ir ../migrations/20261217030000_library_sync_base64.sql
\ir ../migrations/20261217040000_library_devices.sql
\ir ../migrations/20261217050000_library_export_erasure.sql
\ir ../migrations/20261217060000_library_erasure_reprovision.sql
\ir ../migrations/20261217070000_library_lifecycle.sql
\ir ../migrations/20261217080000_library_recovery_key.sql
\ir ../migrations/20261217090000_library_sweep_schedule.sql
\ir ../migrations/20261217100000_library_recompaction.sql
\ir ../migrations/20261217110000_library_item_chunk_generations.sql
\ir ../migrations/20261217120000_library_committed_upload_lifecycle.sql
\ir ../migrations/20261217130000_library_item_object_cleanup.sql
\ir ../migrations/20261217140000_library_replacement_object_cleanup.sql
\ir ../migrations/20261218000000_library_device_rename.sql
\ir ../migrations/20261218010000_library_auth_erasure.sql
\ir ../migrations/20261219000000_library_device_revocation.sql
\ir ../migrations/20261219010000_library_generation_deletion.sql
\ir ../migrations/20261219020000_library_upload_quota_reservation.sql
\ir ../migrations/20261221000000_library_metadata_usage.sql
-- Reapplication is part of the migration-runner rollback contract.
\ir ../migrations/20261217090000_library_sweep_schedule.sql

create function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;
create function pg_temp.refused(q text, state text) returns text language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    if sqlstate = state then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;

select pg_temp.eq(to_regprocedure('shelf_private.shelf_run_sweep()') is not null, true, 'scheduler function exists');
select pg_temp.eq((
  select prosecdef from pg_proc where oid = 'shelf_private.shelf_run_sweep()'::regprocedure
), true, 'scheduler function is security definer');
select pg_temp.eq((
  select array_agg(config order by config)
  from pg_proc, unnest(proconfig) as config
  where oid = 'shelf_private.shelf_run_sweep()'::regprocedure
), array['search_path=""']::text[], 'scheduler function search path is empty');

set role anon;
select pg_temp.eq(pg_temp.refused('select shelf_private.shelf_run_sweep()', '42501'), 'refused', 'anon cannot invoke sweep scheduler');
reset role;
set role authenticated;
select pg_temp.eq(pg_temp.refused('select shelf_private.shelf_run_sweep()', '42501'), 'refused', 'member cannot invoke sweep scheduler');
reset role;
set role service_role;
select pg_temp.eq(pg_temp.refused('select shelf_private.shelf_run_sweep()', '42501'), 'refused', 'service role cannot invoke sweep scheduler directly');
reset role;

-- Plain disposable PostgreSQL has no pg_cron/pg_net. The migration must still
-- install its private mechanism and must not create public helper surfaces.
select pg_temp.eq(exists(select 1 from pg_extension where extname in ('pg_cron', 'pg_net')), false,
  'disposable validation did not require scheduler extensions');
select pg_temp.eq(exists(
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like '%sweep%'
), false, 'no public sweep scheduler helper exists');

select 'LIBRARY SWEEP SCHEDULE PASSED' as result;
