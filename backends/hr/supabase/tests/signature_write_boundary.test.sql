-- Authenticated clients cannot write half a signature envelope directly, but
-- the server transaction can still send one.
begin;
set local request.jwt.claim.role = 'authenticated';

create or replace function pg_temp.expect_write_error(stmt text)
returns void language plpgsql as $$
begin
  execute stmt;
  raise exception 'write unexpectedly succeeded: %', stmt;
exception
  when insufficient_privilege or check_violation then return;
  when others then
    if sqlerrm ilike '%row-level security%' or sqlerrm ilike '%row violates%' then
      return;
    end if;
    raise;
end $$;

do $$
declare
  v_user uuid := 'dddddddd-0000-4000-8000-000000000301';
  v_org uuid := 'dddddddd-0000-4000-8000-000000000302';
  v_doc uuid := 'dddddddd-0000-4000-8000-000000000303';
begin
  insert into auth.users(id, email) values (v_user, 'boundary-owner@example.test');
  insert into public.organizations(id, name, legal_name, plan)
    values (v_org, 'Boundary Org', 'Boundary Org Inc.', 'free');
  insert into public.organization_members(organization_id, user_id, role, status)
    values (v_org, v_user, 'owner', 'active');
  perform set_config('request.jwt.claim.sub', v_user::text, true);
  insert into public.hr_generated_documents(
    id, organization_id, ref, title_en, title_fr, template_tid,
    template_key, template_version, jurisdiction, status
  ) values (
    v_doc, v_org, 'DOC-BOUNDARY', 'Boundary', 'Frontière', 't01',
    't01', '1', 'ON', 'approved'
  );
  insert into public.hr_document_versions(
    organization_id, document_id, version_number, content_json
  ) values (v_org, v_doc, 1, '{"title":"Boundary"}'::jsonb);
end $$;

set role authenticated;

do $$
declare
  v_org uuid := 'dddddddd-0000-4000-8000-000000000302';
  v_doc uuid := 'dddddddd-0000-4000-8000-000000000303';
  v_out jsonb;
  v_count integer;
begin
  perform pg_temp.expect_write_error(format(
    $q$insert into public.hr_document_signatures(
      organization_id, document_id, provider, external_envelope_id
    ) values ('%s', '%s', 'dutiva', 'direct')$q$, v_org, v_doc
  ));
  perform pg_temp.expect_write_error(format(
    $q$insert into public.hr_document_recipients(
      signature_id, organization_id, document_id, name, email
    ) values ('%s', '%s', '%s', 'Direct', 'direct@example.test')$q$,
    gen_random_uuid(), v_org, v_doc
  ));

  v_out := public.send_hr_document_for_signature(
    v_doc,
    jsonb_build_array(jsonb_build_object(
      'name', 'Signer', 'email', 'signer@example.test', 'recipient_type', 'external'
    )),
    'boundary-owner@example.test',
    null
  );
  select count(*) into v_count from public.hr_document_signatures
    where id = (v_out->>'signature_id')::uuid;
  if v_count <> 1 then raise exception 'transactional send could not write its envelope'; end if;
end $$;

rollback;

select 'signature write boundary passed' as result;
