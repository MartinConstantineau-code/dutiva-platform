-- Library ciphertext-object lifecycle validation against plain PostgreSQL
-- with Supabase stand-ins.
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

create function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;
create function pg_temp.as_user(u text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', u, false);
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, false);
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
create function pg_temp.refused_error(q text, message text) returns text language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    if sqlerrm = message then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;
create function pg_temp.item_cipher() returns bytea language sql as $$
  select decode(repeat('51', 40), 'hex')
$$;
create function pg_temp.key_for(u uuid, c text) returns text language sql immutable as $$
  select 'owner/' || u::text || '/chunks/' || c
$$;

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'lifecycle-one@example.test'),
  ('00000000-0000-0000-0000-000000000002', 'lifecycle-two@example.test'),
  ('00000000-0000-0000-0000-000000000003', 'lifecycle-three@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000002'),
  ('00000000-0000-0000-0000-000000000003');

-- Reproduced defect: final deletion of a tombstoned item used to queue a
-- deduplicated chunk even while an open upload still expected that chunk.
-- The upload's completion could then lose the object underneath it. Final
-- deletion must remove the item reference but protect the object until the
-- open upload commits or is swept.
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, tombstoned_at, operation_id)
values ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101',
  2, pg_temp.item_cipher(), now() - interval '31 days', '00000000-0000-0000-0000-000000000201');
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('a', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000001', repeat('a', 64)), 100);
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101', repeat('a', 64));
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id,
  expected_chunks, total_sealed_bytes, expires_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301',
  '00000000-0000-0000-0000-000000000102', 2, '00000000-0000-0000-0000-000000000202',
  1, 100, now() + interval '1 hour'
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301', repeat('a', 64), 100);

select pg_temp.eq(public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101'
), 0, 'final deletion protects a chunk expected by an open upload');
select pg_temp.eq((select count(*) from public.shelf_item_chunks
  where user_id = '00000000-0000-0000-0000-000000000001'
    and item_id = '00000000-0000-0000-0000-000000000101'), 0::bigint,
  'final deletion still removes the tombstoned item references');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000001'), 0::bigint,
  'protected open-upload chunk is not queued for deletion');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101'
), 1, 'protected open-upload chunk remains exact pending item cleanup');
select pg_temp.eq(public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101'
), 0, 'protected item cleanup retry does not fabricate deletion work');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101'
), 1, 'protected item cleanup retry preserves pending evidence');

-- Signing evidence is recorded atomically in the database before a URL is
-- issued. This is what lets lifecycle cleanup know which object-removal rows
-- must wait out a non-revocable presigned PUT.
select pg_temp.eq(public.shelf_mark_chunk_sign(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301', repeat('a', 64)
), 100::bigint, 'sign preparation returns the declared ciphertext size');
select pg_temp.eq((select last_signed_at is not null from public.shelf_manifest_chunks
  where user_id = '00000000-0000-0000-0000-000000000001'
    and manifest_id = '00000000-0000-0000-0000-000000000301'
    and chunk_id = repeat('a', 64)), true,
  'sign preparation records database-side issuance evidence');

-- Once that same upload expires, it is aborted promptly. A signed PUT issued
-- just before expiry remains valid for up to 15 minutes, though, so deletion
-- of its object is delayed by database-side signing evidence rather than
-- assuming no edge request is still in flight.
update public.shelf_manifests
set created_at = now() - interval '2 days',
  expires_at = now() - interval '1 minute'
where user_id = '00000000-0000-0000-0000-000000000001'
  and manifest_id = '00000000-0000-0000-0000-000000000301';
select public.shelf_prepare_lifecycle(10, 10) as lifecycle_grace \gset
select pg_temp.eq((:'lifecycle_grace')::jsonb ->> 'expiredUploads', '1',
  'lifecycle aborts the expired upload promptly');
select pg_temp.eq((:'lifecycle_grace')::jsonb ->> 'queuedChunks', '1',
  'lifecycle queues the expired upload object with drain-aware timing');
select pg_temp.eq((select not_before > now() + interval '14 minutes'
  from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000001'
    and chunk_id = repeat('a', 64)), true,
  'signed-PUT evidence delays the queued object deletion');
select pg_temp.eq((select count(*) from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000899', 64, 300
)), 0::bigint, 'the signed-PUT object cannot be claimed before its drain window');

-- Exact retry is a no-op rather than a second effect.
select pg_temp.eq(public.shelf_prepare_expired_upload(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301'
), 0, 'expired upload sweep is exactly retryable');
select pg_temp.eq((select state from public.shelf_manifests
  where user_id = '00000000-0000-0000-0000-000000000001'
    and manifest_id = '00000000-0000-0000-0000-000000000301'), 'aborted',
  'expired upload becomes aborted');
select pg_temp.eq((select aborted_at is not null from public.shelf_manifests
  where user_id = '00000000-0000-0000-0000-000000000001'
    and manifest_id = '00000000-0000-0000-0000-000000000301'), true,
  'expired upload records when it was aborted');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_mark_chunk_sign(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301', repeat('a', 64)
  )
$q$, 'manifest_not_open'), 'refused', 'an aborted upload cannot issue another signed PUT');

-- A chunk already entering deletion cannot later be added as an upload
-- dependency. This is the other half of the serialized race boundary.
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id,
  expected_chunks, total_sealed_bytes, expires_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000302',
  '00000000-0000-0000-0000-000000000103', 2, '00000000-0000-0000-0000-000000000203',
  1, 100, now() + interval '1 hour'
);
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_add_manifest_chunks(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000302',
    jsonb_build_array(jsonb_build_object('chunkId', repeat('a', 64), 'sealedBytes', 100))
  )
$q$, 'chunk_deleting'), 'refused', 'an upload cannot add a chunk already entering deletion');
-- Even if inconsistent service-side data already contains that expectation,
-- sign preparation must not issue another non-revocable PUT URL for it.
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000302', repeat('a', 64), 100);
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_mark_chunk_sign(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000302', repeat('a', 64)
  )
$q$, 'chunk_deleting'), 'refused', 'sign preparation refuses a chunk already entering deletion');

-- Recently deleted retention: only the 30-day tombstone is swept, and a
-- deduplicated chunk still referenced by another item is preserved.
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000002', repeat('b', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000002', repeat('b', 64)), 100),
  ('00000000-0000-0000-0000-000000000002', repeat('c', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000002', repeat('c', 64)), 200),
  ('00000000-0000-0000-0000-000000000002', repeat('d', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000002', repeat('d', 64)), 100);
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, tombstoned_at, operation_id)
values
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000111',
   2, pg_temp.item_cipher(), now() - interval '31 days', '00000000-0000-0000-0000-000000000211'),
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000112',
   2, pg_temp.item_cipher(), null, '00000000-0000-0000-0000-000000000212'),
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000113',
   2, pg_temp.item_cipher(), now() - interval '29 days', '00000000-0000-0000-0000-000000000213');
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000111', repeat('b', 64)),
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000111', repeat('c', 64)),
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000112', repeat('c', 64)),
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000113', repeat('d', 64));

select public.shelf_prepare_lifecycle(10, 10) as lifecycle_summary \gset
select pg_temp.eq((:'lifecycle_summary')::jsonb ->> 'expiredUploads', '0',
  'lifecycle preparation sees no expired open upload at first');
select pg_temp.eq((:'lifecycle_summary')::jsonb ->> 'retentionItems', '1',
  'lifecycle preparation sweeps only the 30-day tombstoned item');
select pg_temp.eq((:'lifecycle_summary')::jsonb ->> 'queuedChunks', '1',
  'retention queues only chunks no other item or open upload uses');
select pg_temp.eq((:'lifecycle_summary')::jsonb ->> 'hasMore', 'false',
  'lifecycle preparation truthfully reports bounded completion');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000002'
    and chunk_id = repeat('b', 64)), 1::bigint,
  'retention queues the unshared old chunk');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000002'
    and chunk_id = repeat('c', 64)), 0::bigint,
  'retention preserves a deduplicated chunk still referenced by another item');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000002'
    and chunk_id = repeat('d', 64)), 0::bigint,
  'retention leaves a 29-day tombstone untouched');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_prepare_item_retention(
    '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000113'
  )
$q$, 'invalid_lifecycle'), 'refused', 'retention refuses a tombstone younger than 30 days');


-- Direct final deletion can happen while the original signed PUT for a now
-- committed chunk is still usable. The object may be deleted once, but the
-- non-revocable PUT could recreate it; deletion evidence therefore waits for
-- the drain window even outside erasure and expired-upload cleanup.
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, tombstoned_at, operation_id)
values ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000114',
  2, pg_temp.item_cipher(), now(), '00000000-0000-0000-0000-000000000214');
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000002', repeat('9', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000002', repeat('9', 64)), 100);
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000114', repeat('9', 64));
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id,
  expected_chunks, total_sealed_bytes, state, expires_at, committed_at, item_admitted_at
) values (
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000313',
  '00000000-0000-0000-0000-000000000114', 2, '00000000-0000-0000-0000-000000000223',
  1, 100, 'committed', now() + interval '1 hour', now(), now()
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes, last_signed_at) values
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000313', repeat('9', 64), 100, now());
select pg_temp.eq(public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000114'
), 1, 'final deletion queues the committed chunk object');
select pg_temp.eq((select not_before > now() + interval '15 minutes'
  from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000002'
    and chunk_id = repeat('9', 64)), true,
  'final deletion waits for signed-PUT evidence to drain');
select pg_temp.eq((select count(*) from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000902', 64, 300
)), 1::bigint, 'only the already-due retention object is claimable during the drain window');
select pg_temp.eq((select bool_and(chunk_id <> repeat('9', 64)) from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000902', 64, 300
)), true, 'the final-deletion object is not claimable during its drain window');

-- Expired upload cleanup covers deterministic objects even when completion
-- never ledgered them, while another open upload protects a shared chunk.
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000003', repeat('e', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000003', repeat('e', 64)), 100),
  ('00000000-0000-0000-0000-000000000003', repeat('f', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000003', repeat('f', 64)), 200);
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id,
  expected_chunks, total_sealed_bytes, created_at, expires_at
) values
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000311',
   '00000000-0000-0000-0000-000000000121', 2, '00000000-0000-0000-0000-000000000221',
   3, 400, now() - interval '2 days', now() - interval '17 minutes'),
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000312',
   '00000000-0000-0000-0000-000000000122', 2, '00000000-0000-0000-0000-000000000222',
   1, 200, now() - interval '2 days', now() + interval '1 hour');
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000311', repeat('0', 64), 100),
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000311', repeat('e', 64), 100),
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000311', repeat('f', 64), 200),
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000312', repeat('f', 64), 200);

select pg_temp.eq(public.shelf_prepare_expired_upload(
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000311'
), 2, 'expired upload queues unprotected ledgered and never-ledgered objects');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000003'
    and chunk_id = repeat('0', 64)), 1::bigint,
  'expired upload queues even a chunk with no ledger row');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000003'
    and chunk_id = repeat('e', 64)), 1::bigint,
  'expired upload queues an unreferenced ledgered chunk');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000003'
    and chunk_id = repeat('f', 64)), 0::bigint,
  'another open upload protects a shared chunk');

-- When the protecting upload expires, lifecycle preparation queues the shared
-- chunk too. The same function bounds and summarizes the work.
update public.shelf_manifests
set created_at = now() - interval '2 days',
  expires_at = now() - interval '17 minutes'
where user_id = '00000000-0000-0000-0000-000000000003'
  and manifest_id = '00000000-0000-0000-0000-000000000312';
select public.shelf_prepare_lifecycle(10, 10) as lifecycle_second \gset
select pg_temp.eq((:'lifecycle_second')::jsonb ->> 'expiredUploads', '1',
  'lifecycle preparation aborts the protecting expired upload');
select pg_temp.eq((:'lifecycle_second')::jsonb ->> 'queuedChunks', '1',
  'lifecycle preparation queues the formerly protected shared chunk');

-- Deletion users are a bounded keyset page and include erasure-style users
-- independent of whether their account row still exists.
select pg_temp.eq((select user_id from public.shelf_object_deletion_users(null, 1)),
  '00000000-0000-0000-0000-000000000001'::uuid,
  'deletion-user paging starts at the first user with object work');
select pg_temp.eq((select has_more from public.shelf_object_deletion_users(null, 1)), true,
  'deletion-user paging truthfully marks another user');
select pg_temp.eq((select user_id from public.shelf_object_deletion_users(
  '00000000-0000-0000-0000-000000000001', 1
)), '00000000-0000-0000-0000-000000000002'::uuid,
  'deletion-user paging resumes after the cursor');
select pg_temp.eq((select user_id from public.shelf_object_deletion_users(
  '00000000-0000-0000-0000-000000000002', 1
)), '00000000-0000-0000-0000-000000000003'::uuid,
  'deletion-user paging reaches the last user');
select pg_temp.eq((select has_more from public.shelf_object_deletion_users(
  '00000000-0000-0000-0000-000000000002', 1
)), false,
  'deletion-user paging truthfully marks completion');

-- Reproduced defect: object bytes from a committed upload whose item metadata
-- was never admitted used to remain forever. Because sync admission also
-- accepted an expired committed manifest indefinitely, there was no point at
-- which the backend could safely classify that upload as orphaned.
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000003', repeat('7', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000003', repeat('7', 64)), 100);
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, created_at, expires_at, committed_at
) values (
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000321',
  '00000000-0000-0000-0000-000000000123', 2, '00000000-0000-0000-0000-000000000223',
  1, 100, 'committed', now() - interval '2 hours', now() - interval '1 minute',
  now() - interval '90 minutes'
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000321', repeat('7', 64), 100);
select public.shelf_prepare_lifecycle(10, 10) as lifecycle_committed_orphan \gset
select pg_temp.eq((:'lifecycle_committed_orphan')::jsonb ->> 'committedUploads', '1',
  'lifecycle counts the expired committed upload separately');
select pg_temp.eq((:'lifecycle_committed_orphan')::jsonb ->> 'queuedChunks', '1',
  'lifecycle queues a committed upload object whose item was never admitted');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000003'
    and chunk_id = repeat('7', 64)), 1::bigint,
  'committed orphan object deletion is durable');
select pg_temp.eq((select orphan_cleaned_at is not null from public.shelf_manifests
  where user_id = '00000000-0000-0000-0000-000000000003'
    and manifest_id = '00000000-0000-0000-0000-000000000321'), true,
  'committed orphan preparation is recorded before object deletion finishes');
select pg_temp.eq(public.shelf_prepare_committed_upload(
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000321'
), 0, 'committed orphan preparation is exactly retryable');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000323',
    'item', '00000000-0000-0000-0000-000000000123', 'upsert', null,
    encode(decode(repeat('61', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000321', repeat('23', 32)
  )
$q$, 'upload_incomplete'), 'refused', 'expired committed upload cannot be admitted after its object lifetime');

-- Mutually referencing expired committed uploads cannot either delete a chunk
-- still needed by the other or protect it forever. The first prepared upload
-- yields to the unprepared one; the last one performs the shared cleanup.
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000003', repeat('8', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000003', repeat('8', 64)), 100);
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, created_at, expires_at, committed_at
) values
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000331',
   '00000000-0000-0000-0000-000000000131', 2, '00000000-0000-0000-0000-000000000231',
   1, 100, 'committed', now() - interval '2 hours', now() - interval '1 minute', now() - interval '90 minutes'),
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000332',
   '00000000-0000-0000-0000-000000000132', 2, '00000000-0000-0000-0000-000000000232',
   1, 100, 'committed', now() - interval '2 hours', now() - interval '1 minute', now() - interval '90 minutes');
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000331', repeat('8', 64), 100),
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000332', repeat('8', 64), 100);
select pg_temp.eq(public.shelf_prepare_committed_upload(
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000331'
), 0, 'first shared committed orphan yields to the unprepared upload');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000003'
    and chunk_id = repeat('8', 64)), 0::bigint,
  'first shared committed orphan does not delete the still-protected chunk');
select pg_temp.eq(public.shelf_prepare_committed_upload(
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000332'
), 1, 'last shared committed orphan queues the shared object');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000003'
    and chunk_id = repeat('8', 64)), 1::bigint,
  'shared committed orphan cleanup produces one object-deletion row');

-- Expiry does not retroactively make an already admitted item orphaned. A
-- manifest admitted before expiry remains item content; lifecycle preparation
-- must leave both its object and its cleanup marker alone.
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000003', repeat('6', 64),
   pg_temp.key_for('00000000-0000-0000-0000-000000000003', repeat('6', 64)), 100);
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, created_at, expires_at, committed_at
) values (
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000333',
  '00000000-0000-0000-0000-000000000133', 2, '00000000-0000-0000-0000-000000000233',
  1, 100, 'committed', now() - interval '1 hour', now() + interval '10 minutes',
  now() - interval '50 minutes'
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000333', repeat('6', 64), 100);
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000343',
    'item', '00000000-0000-0000-0000-000000000133', 'upsert', null,
    encode(decode(repeat('62', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000333', repeat('24', 32)
  ) ->> 'outcome'
), 'applied', 'unexpired committed upload remains admissible');
select pg_temp.eq((select item_admitted_at is not null from public.shelf_manifests
  where user_id = '00000000-0000-0000-0000-000000000003'
    and manifest_id = '00000000-0000-0000-0000-000000000333'), true,
  'applied item admission marks its exact committed manifest');
update public.shelf_manifests
set created_at = now() - interval '2 hours',
  expires_at = now() - interval '1 minute',
  committed_at = now() - interval '90 minutes'
where user_id = '00000000-0000-0000-0000-000000000003'
  and manifest_id = '00000000-0000-0000-0000-000000000333';
select pg_temp.eq(public.shelf_prepare_committed_upload(
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000333'
), 0, 'admitted item upload is not treated as an orphan after expiry');
select pg_temp.eq((select orphan_cleaned_at is null from public.shelf_manifests
  where user_id = '00000000-0000-0000-0000-000000000003'
    and manifest_id = '00000000-0000-0000-0000-000000000333'), true,
  'admitted item upload receives no orphan-cleanup marker');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000003'
    and chunk_id = repeat('6', 64)), 0::bigint,
  'admitted item object is not queued as committed-orphan cleanup');

-- Move the disposable clock boundary forward, then confirm object deletion
-- through the durable outbox. This removes both rows with ledger entries and
-- never-ledgered orphan rows.
update public.shelf_object_deletions
set not_before = now() - interval '1 minute';
select pg_temp.eq((select count(*) from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000901', 64, 300
)), 1::bigint, 'first user deletion lease claims its object');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', chunk_id, object_key, '00000000-0000-0000-0000-000000000901'
) from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000001';
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101'
), 0, 'finishing object deletion completes captured item cleanup');
select pg_temp.eq((select count(*) from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000902', 64, 300
)), 2::bigint, 'second user deletion lease claims its objects');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000002', chunk_id, object_key, '00000000-0000-0000-0000-000000000902'
) from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000002';
select pg_temp.eq((select count(*) from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000903', 64, 300
)), 5::bigint, 'third user deletion lease claims every queued object');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000003', chunk_id, object_key, '00000000-0000-0000-0000-000000000903'
) from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000003';
select pg_temp.eq((select count(*) from public.shelf_object_deletions), 0::bigint,
  'confirmed lifecycle deletion empties the durable outbox');
select pg_temp.eq((select count(*) from public.shelf_chunks where chunk_id in (
  repeat('a', 64), repeat('b', 64), repeat('e', 64), repeat('f', 64), repeat('9', 64),
  repeat('7', 64), repeat('8', 64)
)), 0::bigint, 'confirmed lifecycle deletion hard-removes unreferenced ledger rows');
select pg_temp.eq((select count(*) from public.shelf_chunks where chunk_id in (
  repeat('c', 64), repeat('d', 64), repeat('6', 64)
)), 3::bigint, 'referenced and not-yet-due chunks remain in the ledger');

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
select pg_temp.eq(pg_temp.refused($q$
  select public.shelf_prepare_lifecycle(1, 1)
$q$, '42501'), 'refused', 'member cannot execute lifecycle preparation directly');
select pg_temp.eq(pg_temp.refused($q$
  select * from public.shelf_object_deletion_users(null, 1)
$q$, '42501'), 'refused', 'member cannot enumerate object-deletion users directly');
select pg_temp.eq(pg_temp.refused($q$
  select public.shelf_prepare_committed_upload(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301'
  )
$q$, '42501'), 'refused', 'member cannot execute committed-upload lifecycle preparation directly');
reset role;

select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname in (
      'shelf_prepare_expired_upload', 'shelf_prepare_item_retention',
      'shelf_prepare_lifecycle', 'shelf_object_deletion_users',
      'shelf_prepare_committed_upload'
    )
    and has_function_privilege('service_role', p.oid, 'execute')),
  5::bigint, 'service can execute exactly the lifecycle RPCs');
select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname in (
      'shelf_prepare_expired_upload', 'shelf_prepare_item_retention',
      'shelf_prepare_lifecycle', 'shelf_object_deletion_users',
      'shelf_prepare_committed_upload'
    )
    and has_function_privilege('authenticated', p.oid, 'execute')),
  0::bigint, 'members cannot execute lifecycle RPCs directly');

select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'shelf_mark_chunk_sign'
    and has_function_privilege('service_role', p.oid, 'execute')),
  1::bigint, 'service can execute signed-PUT evidence recording');
select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'shelf_mark_chunk_sign'
    and has_function_privilege('authenticated', p.oid, 'execute')),
  0::bigint, 'members cannot record signed-PUT evidence directly');

select pg_temp.eq(1, 1, 'LIBRARY LIFECYCLE PASSED');
