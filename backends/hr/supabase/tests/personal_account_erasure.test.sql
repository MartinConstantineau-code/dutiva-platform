-- Migration 0267: the public rows for one erased account move together,
-- while organization-owned support history remains with identity removed.
set client_min_messages to warning;

do $$
declare
  v_user uuid := '11111111-2222-4333-8444-555555555555';
  v_other uuid := '66666666-7777-4888-8999-000000000000';
  v_org uuid := 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
  v_ticket uuid;
begin
  insert into auth.users (id, email) values
    (v_user, 'erase-me@example.test'),
    (v_other, 'other-owner@example.test');

  insert into public.organizations (id, name, created_by)
  values (v_org, 'Erasure test organization', v_other);

  insert into public.organization_members (organization_id, user_id, role, status)
  values (v_org, v_user, 'member', 'active');

  -- The auth signup trigger has already made the billing/profile row.
  update public.profiles
     set account_email = 'erase-me@example.test'
   where id = v_user;

  insert into public.candidate_profiles (user_id, email, name)
  values (v_user, 'erase-me@example.test', 'Erase Me');

  insert into public.beta_signups (email)
  values ('erase-me@example.test');

  insert into public.support_tickets (
    public_reference, requester_user_id, category, subject, description,
    requester_email
  ) values (
    'ERASE-TEST-1', v_user, 'privacy', 'Erase me', 'Please erase this account.',
    'erase-me@example.test'
  ) returning id into v_ticket;

  insert into public.support_attachments (
    ticket_id, uploaded_by, storage_path, file_name, mime_type, size_bytes
  ) values (
    v_ticket, v_user, v_user::text || '/' || v_ticket::text || '/note.txt',
    'note.txt', 'text/plain', 8
  );

  insert into public.advisor_agent_proposals (
    organization_id, requested_by_user_id, tool_id, action_kind,
    payload, payload_digest, authorization_revision, status
  ) values (
    v_org, v_user, 'tasks.create', 'record', '{}'::jsonb,
    repeat('a', 64), repeat('b', 64), 'pending'
  );

  insert into public.advisor_agent_proposals (
    organization_id, requested_by_user_id, tool_id, action_kind,
    payload, payload_digest, authorization_revision, status,
    consumed_at, consumed_by_user_id
  ) values (
    v_org, v_other, 'tasks.complete', 'record', '{}'::jsonb,
    repeat('c', 64), repeat('d', 64), 'consumed', now(), v_user
  );

  perform public.delete_personal_account_rows(v_user, 'erase-me@example.test');

  assert not exists (select 1 from public.support_attachments where uploaded_by = v_user),
    'support attachment rows are deleted';
  assert not exists (select 1 from public.beta_signups where email = 'erase-me@example.test'),
    'beta signup is deleted';
  assert not exists (select 1 from public.candidate_profiles where user_id = v_user),
    'candidate profile is deleted';
  assert not exists (select 1 from public.organization_members where user_id = v_user),
    'membership is deleted';
  assert not exists (select 1 from public.profiles where id = v_user),
    'profile is deleted';
  assert exists (
    select 1 from public.support_tickets
    where id = v_ticket and requester_user_id = v_user and requester_email is null
  ), 'support ticket remains with requester email nulled';
  assert exists (select 1 from public.organizations where id = v_org),
    'organization remains';
  -- The auth-user delete is the external final step of the edge function.
  -- Running it here proves every remaining foreign key either cascades a
  -- personal row or nulls organization-owned actor attribution.
  delete from auth.users where id = v_user;

  assert (
    select count(*) = 2 from public.personal_erasure_cleanups
    where erased_user_id = v_user
      and storage_prefix = v_user::text
      and bucket in ('support-attachments', 'health-journal-images')
      and sweep_until > now() + interval '47 hours'
  ), 'both minimal storage cleanup receipts commit with auth erasure';
  assert not exists (
    select 1 from public.support_tickets
    where id = v_ticket and requester_user_id is not null
  ), 'support ticket requester user is nulled by auth deletion';
  assert exists (
    select 1 from public.advisor_agent_proposals
    where organization_id = v_org and requested_by_user_id is null
  ), 'requested proposal remains with requester attribution nulled';
  assert exists (
    select 1 from public.advisor_agent_proposals
    where organization_id = v_org and status = 'consumed'
      and consumed_by_user_id is null and consumed_at is not null
  ), 'consumed proposal remains with consumer attribution nulled';
end $$;


-- Migration 0271: the auth delete itself performs the same erasure when the
-- edge has not pre-run the RPC. beta_signups has no auth foreign key, so it
-- proves the trigger fired rather than ordinary cascading.
do $$
declare
  v_user uuid := '22222222-3333-4444-8555-666666666666';
begin
  insert into auth.users (id, email) values (v_user, 'erase-by-trigger@example.test');
  insert into public.beta_signups (email) values ('erase-by-trigger@example.test');
  insert into public.personal_erasure_operations (operation_id, erased_user_id, status)
  values ('33333333-4444-4555-8666-777777777777', v_user, 'started');
  delete from auth.users where id = v_user;
  assert not exists (
    select 1 from public.beta_signups where email = 'erase-by-trigger@example.test'
  ), 'auth deletion trigger erases rows outside the auth cascade';
  assert (
    select count(*) = 2 from public.personal_erasure_cleanups
    where erased_user_id = v_user
  ), 'auth deletion trigger commits both storage cleanup receipts';
  assert exists (
    select 1 from public.personal_erasure_operations
    where operation_id = '33333333-4444-4555-8666-777777777777'
      and erased_user_id = v_user
      and status = 'account_deleted'
  ), 'auth deletion trigger commits the operation receipt transition';
end $$;


-- Catalog invariant: no public-schema foreign key may restrict or simply
-- block auth-user erasure. Personal rows cascade; organization-owned actor
-- attribution is SET NULL. If a future table needs different treatment, its
-- erasure semantics belong here explicitly rather than as a production 500.
do $$
declare
  bad text;
begin
  select string_agg(c.conrelid::regclass::text || '.' || c.conname, ', ' order by c.conrelid::regclass::text)
    into bad
    from pg_constraint c
    join pg_class referenced on referenced.oid = c.confrelid
    join pg_namespace ns on ns.oid = referenced.relnamespace
    join pg_class referring on referring.oid = c.conrelid
    join pg_namespace referring_ns on referring_ns.oid = referring.relnamespace
   where c.contype = 'f'
     and ns.nspname = 'auth'
     and referenced.relname = 'users'
     and referring_ns.nspname = 'public'
     and c.confdeltype in ('a', 'r');

  if bad is not null then
    raise exception 'auth-user erasure is blocked by: %', bad;
  end if;
end $$;

select 'personal account erasure rows passed' as result;
