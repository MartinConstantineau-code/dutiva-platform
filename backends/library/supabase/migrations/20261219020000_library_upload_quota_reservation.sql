-- ADR-0028/0029 migration 20261219020000: first-upload admission reserves
-- unledgered open chunk bytes under the same fixed 5 GB allowance. Without
-- this, a member could sign and land ciphertext objects that the ledger would
-- only refuse after the object-store effect had already happened.

create or replace function public.shelf_open_upload_reserved_bytes(
  p_user_id uuid
) returns bigint
language plpgsql stable set search_path = pg_catalog, public as $$
declare
  reserved bigint;
begin
  -- One plaintext chunk id reserves once even when concurrent open uploads
  -- name it. Recompaction prevents different open byte lengths for one id;
  -- max is deliberate fail-closed behavior for any legacy inconsistent row.
  select coalesce(sum(pending.sealed_bytes), 0)::bigint into reserved
  from (
    select expected.chunk_id, max(expected.sealed_bytes) as sealed_bytes
    from public.shelf_manifest_chunks expected
    join public.shelf_manifests upload
      on upload.user_id = expected.user_id
     and upload.manifest_id = expected.manifest_id
    left join public.shelf_chunks ledger
      on ledger.user_id = expected.user_id
     and ledger.chunk_id = expected.chunk_id
    where expected.user_id = p_user_id
      and upload.state = 'open'
      and ledger.chunk_id is null
    group by expected.chunk_id
  ) pending;
  return reserved;
end $$;
revoke execute on function public.shelf_open_upload_reserved_bytes(uuid) from public, anon, authenticated;
grant execute on function public.shelf_open_upload_reserved_bytes(uuid) to service_role;

create or replace function public.shelf_assert_open_upload_allowance(
  p_user_id uuid
) returns void
language plpgsql set search_path = pg_catalog, public as $$
declare
  allowance bigint;
  stored bigint;
  reserved bigint;
begin
  -- Open-upload admission must serialize with declaration, signing,
  -- completion, deletion and rewrite accounting for this member.
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select account.allowance_bytes, coalesce(usage.stored_bytes, 0)
    into allowance, stored
  from public.shelf_accounts account
  left join public.shelf_usage usage on usage.user_id = account.user_id
  where account.user_id = p_user_id;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;
  reserved := public.shelf_open_upload_reserved_bytes(p_user_id);
  if stored + reserved > allowance then
    raise exception 'quota_exceeded' using errcode = 'P0001';
  end if;
end $$;
revoke execute on function public.shelf_assert_open_upload_allowance(uuid) from public, anon, authenticated;
grant execute on function public.shelf_assert_open_upload_allowance(uuid) to service_role;

create or replace function public.shelf_add_manifest_chunks(
  p_user_id uuid,
  p_manifest_id uuid,
  p_chunks jsonb
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  chunk_count integer;
  distinct_count integer;
  bad_count integer;
  total_count integer;
  conflicting integer;
  uploading integer;
  deleting integer;
  inserted integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
  if manifest.state = 'committed' then raise exception 'manifest_not_open' using errcode = 'P0001'; end if;
  if manifest.state <> 'open' or manifest.expires_at <= now() then
    raise exception 'manifest_expired' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_chunks) <> 'array' then
    raise exception 'invalid_chunk_batch' using errcode = 'P0001';
  end if;
  select count(*), count(distinct value->>'chunkId'),
    count(*) filter (where
      coalesce(value->>'chunkId', '') !~ '^[0-9a-f]{64}$'
      or case
        when coalesce(value->>'sealedBytes', '') !~ '^[0-9]+$' then true
        when (value->>'sealedBytes')::bigint < 43 then true
        when (value->>'sealedBytes')::bigint > 262186 then true
        else false
      end
    )
    into chunk_count, distinct_count, bad_count
  from jsonb_array_elements(p_chunks);
  if chunk_count < 1 or chunk_count > 512 or distinct_count <> chunk_count or bad_count <> 0 then
    raise exception 'invalid_chunk_batch' using errcode = 'P0001';
  end if;
  select count(*) into conflicting
  from jsonb_array_elements(p_chunks) input
  join public.shelf_manifest_chunks existing on
    existing.user_id = p_user_id
    and existing.manifest_id = p_manifest_id
    and existing.chunk_id = input.value->>'chunkId'
    and existing.sealed_bytes <> (input.value->>'sealedBytes')::bigint;
  if conflicting <> 0 then raise exception 'operation_conflict' using errcode = 'P0001'; end if;
  -- Canonical first-upload objects can be concurrently overwritten only when
  -- every signer is writing the same sealed byte length. Compression bits may
  -- differ for the same plaintext chunk id, but a different-length generation
  -- would make ledger size accounting uncertain if it overwrote the object
  -- after another upload completed. Cross-generation dedupe becomes safe only
  -- after the first completion creates the ledger row.
  select count(*) into uploading
  from jsonb_array_elements(p_chunks) input
  join public.shelf_manifest_chunks other_expected
    on other_expected.user_id = p_user_id
   and other_expected.chunk_id = input.value->>'chunkId'
   and other_expected.manifest_id <> p_manifest_id
   and other_expected.sealed_bytes <> (input.value->>'sealedBytes')::bigint
  join public.shelf_manifests other_upload
    on other_upload.user_id = other_expected.user_id
   and other_upload.manifest_id = other_expected.manifest_id
   and other_upload.state = 'open';
  if uploading <> 0 then raise exception 'chunk_upload_in_progress' using errcode = 'P0001'; end if;
  select count(*) into deleting
  from jsonb_array_elements(p_chunks) input
  where public.shelf_chunk_deletion_pending(p_user_id, input.value->>'chunkId');
  if deleting <> 0 then raise exception 'chunk_deleting' using errcode = 'P0001'; end if;
  select count(*) into total_count from public.shelf_manifest_chunks
  where user_id = p_user_id and manifest_id = p_manifest_id;
  if total_count + chunk_count - (
    select count(*)
    from jsonb_array_elements(p_chunks) input
    join public.shelf_manifest_chunks existing on
      existing.user_id = p_user_id
      and existing.manifest_id = p_manifest_id
      and existing.chunk_id = input.value->>'chunkId'
  ) > manifest.expected_chunks then
    raise exception 'manifest_overflow' using errcode = 'P0001';
  end if;
  insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes)
  select p_user_id, p_manifest_id, value->>'chunkId', (value->>'sealedBytes')::bigint
  from jsonb_array_elements(p_chunks)
  on conflict (user_id, manifest_id, chunk_id) do nothing;
  get diagnostics inserted = row_count;
  -- Admission is precise for deduplication but conservative for unfinished
  -- first uploads: every unledgered declared chunk in an open upload reserves
  -- its sealed bytes until it commits or the upload leaves open state. Exact
  -- declaration retry inserts nothing and therefore never charges twice.
  if inserted <> 0 then
    perform public.shelf_assert_open_upload_allowance(p_user_id);
  end if;
  return inserted;
end $$;
revoke execute on function public.shelf_add_manifest_chunks(uuid, uuid, jsonb) from public, anon, authenticated;

create or replace function public.shelf_mark_chunk_sign(
  p_user_id uuid,
  p_manifest_id uuid,
  p_chunk_id text
) returns bigint
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  declared bigint;
begin
  if p_chunk_id is null or p_chunk_id !~ '^[0-9a-f]{64}$' then
    raise exception 'unexpected_chunk' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
  if manifest.state <> 'open' then raise exception 'manifest_not_open' using errcode = 'P0001'; end if;
  if manifest.expires_at <= now() then
    raise exception 'manifest_expired' using errcode = 'P0001';
  end if;
  select sealed_bytes into declared from public.shelf_manifest_chunks
  where user_id = p_user_id and manifest_id = p_manifest_id and chunk_id = p_chunk_id
  for update;
  if declared is null then raise exception 'unexpected_chunk' using errcode = 'P0001'; end if;
  if public.shelf_chunk_deletion_pending(p_user_id, p_chunk_id) then
    raise exception 'chunk_deleting' using errcode = 'P0001';
  end if;
  -- Re-check admission at the object-capability boundary too. A declaration
  -- may predate deletion/recompaction accounting, while this transaction is
  -- the last database point before a non-revocable signed PUT is issued.
  perform public.shelf_assert_open_upload_allowance(p_user_id);
  update public.shelf_manifest_chunks
  set last_signed_at = now()
  where user_id = p_user_id and manifest_id = p_manifest_id and chunk_id = p_chunk_id;
  return declared;
end $$;
revoke execute on function public.shelf_mark_chunk_sign(uuid, uuid, text) from public, anon, authenticated;

comment on function public.shelf_open_upload_reserved_bytes(uuid) is
  'Deduplicated unledgered sealed bytes declared in open first-upload manifests; conservative reservation evidence only.';
comment on function public.shelf_assert_open_upload_allowance(uuid) is
  'Fail closed when ledgered bytes plus deduplicated open first-upload reservations exceed the fixed launch allowance.';
