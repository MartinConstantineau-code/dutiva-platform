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
\ir ../migrations/20261227010000_compat_internal_sweep_endpoint.sql

do $$ begin
  create role authenticator noinherit;
exception when duplicate_object then
  alter role authenticator nologin noinherit;
end $$;
grant anon, authenticated, service_role to authenticator;

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'live@example.test');
insert into public.shelf_accounts(user_id)
values ('00000000-0000-0000-0000-000000000001');

-- A separate tombstoned item/reference pair exercises durable object deletion
-- without depending on the later sync writer.
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id, tombstoned_at) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201',
   2, decode(repeat('11', 40), 'hex'), '00000000-0000-0000-0000-000000000301', now());
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('d', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('d', 64), 100);
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201', repeat('d', 64));

insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id, tombstoned_at) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000204',
   2, decode(repeat('12', 40), 'hex'), '00000000-0000-0000-0000-000000000305', now());
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('c', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('c', 64), 100);
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000204', repeat('c', 64));
