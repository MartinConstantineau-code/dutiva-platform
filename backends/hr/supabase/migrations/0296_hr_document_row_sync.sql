-- Server-authoritative admission for generated HR documents. Server-owned
-- revisions and exact operation receipts replace silent overwrite while
-- signature state remains server-controlled.
begin;

do $$
declare
  t text;
  tables constant text[] := array['organizations', 'hr_generated_documents'];
begin
  foreach t in array tables loop
    execute format('alter table public.%I add column if not exists sync_revision bigint', t);
    execute format(
      'update public.%I set sync_revision = nextval(''public.hr_sync_revision_seq'') where sync_revision is null',
      t
    );
    execute format('alter table public.%I alter column sync_revision set not null', t);
    execute format('drop trigger if exists %I on public.%I', t || '_sync_guard', t);
    execute format(
      'create trigger %I before insert or update on public.%I for each row execute function public.hr_row_sync_guard()',
      t || '_sync_guard', t
    );
  end loop;
end $$;

drop policy if exists "Org admins can insert leaves" on public.hr_leaves;
drop policy if exists "Org admins can update leaves" on public.hr_leaves;
drop policy if exists "Org admins can delete leaves" on public.hr_leaves;
drop policy if exists "Org admins can insert onboarding tasks" on public.hr_onboarding_tasks;
drop policy if exists "Org admins can update onboarding tasks" on public.hr_onboarding_tasks;
drop policy if exists "Org admins can delete onboarding tasks" on public.hr_onboarding_tasks;
drop policy if exists "Org admins can insert performance reviews" on public.hr_performance_reviews;
drop policy if exists "Org admins can update performance reviews" on public.hr_performance_reviews;
drop policy if exists "Org admins can delete performance reviews" on public.hr_performance_reviews;
drop policy if exists "Org admins can insert expiry records" on public.hr_expiry_records;
drop policy if exists "Org admins can update expiry records" on public.hr_expiry_records;
drop policy if exists "Org admins can delete expiry records" on public.hr_expiry_records;
drop policy if exists "Org admins can insert compensation records" on public.hr_compensation_records;
drop policy if exists "Org admins can update compensation records" on public.hr_compensation_records;
drop policy if exists "Org admins can delete compensation records" on public.hr_compensation_records;
drop policy if exists "Org admins can insert job postings" on public.hr_job_postings;
drop policy if exists "Org admins can update job postings" on public.hr_job_postings;
drop policy if exists "Org admins can delete job postings" on public.hr_job_postings;
drop policy if exists "Org admins can insert candidates" on public.hr_candidates;
drop policy if exists "Org admins can update candidates" on public.hr_candidates;
drop policy if exists "Org admins can delete candidates" on public.hr_candidates;
drop policy if exists "Org admins can insert wellbeing initiatives" on public.hr_wellbeing_initiatives;
drop policy if exists "Org admins can update wellbeing initiatives" on public.hr_wellbeing_initiatives;
drop policy if exists "Org admins can delete wellbeing initiatives" on public.hr_wellbeing_initiatives;
drop policy if exists "Org admins can insert communications" on public.hr_communications;
drop policy if exists "Org admins can update communications" on public.hr_communications;
drop policy if exists "Org admins can delete communications" on public.hr_communications;
drop policy if exists "Authenticated users can create organizations" on public.organizations;
drop policy if exists "Org admins can update organizations" on public.organizations;
drop policy if exists "Org admins can insert generated documents" on public.hr_generated_documents;
drop policy if exists "Org admins can update generated documents" on public.hr_generated_documents;
drop policy if exists "Org admins can delete generated documents" on public.hr_generated_documents;
drop policy if exists "Org admins can insert memory facts" on public.hr_advisor_memory_facts;
drop policy if exists "Org admins can update memory facts" on public.hr_advisor_memory_facts;
drop policy if exists "Org admins can delete memory facts" on public.hr_advisor_memory_facts;
revoke insert, update, delete on public.hr_leaves from authenticated;
revoke insert, update, delete on public.hr_onboarding_tasks from authenticated;
revoke insert, update, delete on public.hr_performance_reviews from authenticated;
revoke insert, update, delete on public.hr_expiry_records from authenticated;
revoke insert, update, delete on public.hr_compensation_records from authenticated;
revoke insert, update, delete on public.hr_job_postings from authenticated;
revoke insert, update, delete on public.hr_candidates from authenticated;
revoke insert, update, delete on public.hr_wellbeing_initiatives from authenticated;
revoke insert, update, delete on public.hr_communications from authenticated;
revoke insert, update, delete on public.hr_advisor_memory_facts from authenticated;
revoke insert, update, delete on public.organizations from authenticated;
revoke insert, update, delete on public.hr_generated_documents from authenticated;

create or replace function hr_private.hr_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_organization_id uuid,
  p_base_revision bigint,
  p_body jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  tables constant text[] := array['compliance_tasks', 'compliance_findings', 'hr_policies', 'hr_obligations', 'employees', 'hr_cases', 'hr_leaves', 'hr_onboarding_tasks', 'hr_performance_reviews', 'hr_expiry_records', 'hr_compensation_records', 'hr_job_postings', 'hr_candidates', 'hr_wellbeing_initiatives', 'hr_communications', 'hr_advisor_memory_facts', 'organizations', 'hr_generated_documents'];
  v_user uuid;
  v_existing jsonb;
  v_receipt_fingerprint text;
  v_request_fingerprint text;
  v_revision bigint;
  v_row_org uuid;
  v_found boolean;
  v_body jsonb;
  v_table_sql text;
  v_key text;
  v_allowed text[];
  v_columns text;
  v_values text;
  v_assignments text;
  v_result jsonb;
  v_legal_hold boolean;
  v_agent_proposal uuid;
  v_execution_token uuid;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_row_id is null or p_organization_id is null
     or not (p_table = any(tables))
     or p_body is null or jsonb_typeof(p_body) <> 'object' then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;
  if (p_table in ('compliance_tasks', 'compliance_findings')
      and not public.is_org_workspace_writer(p_organization_id, v_user))
     or (p_table in ('hr_policies', 'hr_obligations', 'employees', 'hr_cases', 'hr_leaves', 'hr_onboarding_tasks', 'hr_performance_reviews', 'hr_expiry_records', 'hr_compensation_records', 'hr_job_postings', 'hr_candidates', 'hr_wellbeing_initiatives', 'hr_communications', 'hr_advisor_memory_facts', 'organizations', 'hr_generated_documents')
      and not public.is_org_admin(p_organization_id, v_user)) then
    raise exception 'access_denied' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := pg_catalog.encode(extensions.digest(
    jsonb_build_object(
      'table', p_table,
      'row_id', p_row_id,
      'organization_id', p_organization_id,
      'base_revision', p_base_revision,
      'body', p_body
    )::text,
    'sha256'
  ), 'hex');
  select result, request_fingerprint into v_existing, v_receipt_fingerprint
    from hr_private.hr_row_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    if v_receipt_fingerprint is distinct from v_request_fingerprint then
      raise exception 'key_conflict';
    end if;
    return v_existing;
  end if;

  perform pg_advisory_xact_lock(hashtext(p_table || ':' || p_row_id::text));
  v_table_sql := format('public.%I', p_table);
  if p_table = 'organizations' then
    if p_organization_id <> p_row_id then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
    execute format('select true, sync_revision, id from %s where id = $1 for update', v_table_sql)
      into v_found, v_revision, v_row_org
      using p_row_id;
  else
    execute format('select true, sync_revision, organization_id from %s where id = $1 for update', v_table_sql)
      into v_found, v_revision, v_row_org
      using p_row_id;
  end if;

  if p_table = 'hr_generated_documents' then
    v_allowed := array[
      'ref','title_en','title_fr','template_tid','template_key','template_version',
      'employee_id','case_id','jurisdiction','language','status','review_status','risk',
      'answers_json','current_version','archived_at'
    ];
  elsif p_table = 'organizations' then
    v_allowed := array[
      'name','legal_name','website','industry','default_jurisdiction','default_language',
      'jurisdictions','enabled_modules','policy_review_days','signing_reminder_days','agent_ceiling'
    ];
  elsif p_table = 'hr_advisor_memory_facts' then
    v_allowed := array[
      'statement_en','statement_fr','confidence','confirmed_at','status','sensitive',
      'forgotten_at','advisor_usable'
    ];
  elsif p_table = 'compliance_tasks' then
    v_allowed := array[
      'title','description','jurisdiction','category','priority','status','assigned_to',
      'document_id','due_at','completed_at','metadata','agent_proposal_id'
    ];
  elsif p_table = 'compliance_findings' then
    v_allowed := array[
      'title','description','recommendation','severity','category','status','document_id','resolved_at'
    ];
  elsif p_table = 'hr_policies' then
    v_allowed := array['name','status','last_reviewed'];
  elsif p_table = 'hr_obligations' then
    v_allowed := array[
      'title','area','jurisdiction','due_on','recurrence','owner_name','status','evidence'
    ];
  elsif p_table = 'employees' then
    v_allowed := array[
      'name','title','email','phone','department','employment_type','jurisdiction',
      'start_date','probation_end_date','termination_date','status','manager_id'
    ];
  elsif p_table = 'hr_cases' then
    v_allowed := array['title','case_type','employee_id','jurisdiction','status','due_date'];
  elsif p_table = 'hr_leaves' then
    v_allowed := array[
      'employee_id','leave_type','is_protected','start_date','expected_return_date','ended_on'
    ];
  elsif p_table = 'hr_onboarding_tasks' then
    v_allowed := array[
      'employee_id','title','due_date','completed','completed_at','assignee_employee_id','notes'
    ];
  elsif p_table = 'hr_performance_reviews' then
    v_allowed := array[
      'employee_id','review_date','rating','goals','notes','next_review_date'
    ];
  elsif p_table = 'hr_expiry_records' then
    v_allowed := array['employee_id','name','kind','expiry_date'];
  elsif p_table = 'hr_compensation_records' then
    v_allowed := array[
      'employee_id','base_salary','band','band_midpoint','effective_date','note'
    ];
  elsif p_table = 'hr_job_postings' then
    v_allowed := array[
      'title','department','location','type','status','description','responsibilities',
      'requirements','benefits','work_sample_scenario','salary_min','salary_max',
      'salary_period','closing_date'
    ];
  elsif p_table = 'hr_candidates' then
    v_allowed := array[
      'name','email','phone','location','position','current_role','years_experience',
      'work_authorization','status','resume','compensation_expectations','applied_date'
    ];
  elsif p_table = 'hr_wellbeing_initiatives' then
    v_allowed := array['name','kind','status','owner','review_date','note'];
  else
    v_allowed := array[
      'title','audience','channel','status','scheduled_for','sent_on','template_tid','note','agent_proposal_id'
    ];
  end if;

  /* A member cannot type assistant attribution into the generic sync RPC.
     The execution edge proves it owns the claimed proposal with a
     service-only token, and the proposal must still be executing for the
     matching tool family. The proof itself is never stored in the row. */
  if p_body ? 'agent_proposal_id' then
    if p_table not in ('compliance_tasks', 'hr_communications')
       or coalesce(p_body ->> 'agent_proposal_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or coalesce(p_body ->> '_execution_token', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
    v_agent_proposal := (p_body ->> 'agent_proposal_id')::uuid;
    v_execution_token := (p_body ->> '_execution_token')::uuid;
    if not exists (
      select 1
        from public.advisor_agent_execution_tokens et
        join public.advisor_agent_proposals ap on ap.id = et.proposal_id
       where et.proposal_id = v_agent_proposal
         and et.token = v_execution_token
         and et.organization_id = p_organization_id
         and et.user_id = v_user
         and ap.status = 'executing'
         and ((p_table = 'compliance_tasks' and ap.tool_id in ('tasks.create', 'tasks.complete'))
           or (p_table = 'hr_communications' and ap.tool_id in ('communications.log', 'communications.mark_sent')))
    ) then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
  end if;

  -- Server-owned and server-attribution fields never come from the client.
  v_body := p_body - 'id' - 'organization_id' - 'sync_revision' - 'created_at'
    - 'updated_at' - '_op_id' - '_execution_token';
  v_body := jsonb_set(v_body, '{id}', to_jsonb(p_row_id), true);
  if p_table <> 'organizations' then
    v_body := jsonb_set(v_body, '{organization_id}', to_jsonb(p_organization_id), true);
  end if;

  for v_key in select jsonb_object_keys(v_body) loop
    if not (v_key = any(v_allowed) or v_key in ('id', 'organization_id')) then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
    perform 1
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.table_name = p_table
       and c.column_name = v_key;
    if not found then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
  end loop;

  if coalesce(v_found, false) then
    if v_row_org is distinct from p_organization_id then
      raise exception 'access_denied' using errcode = '42501';
    end if;
    if p_base_revision is null or v_revision <> p_base_revision then
      raise exception 'sync_conflict';
    end if;
    if p_table = 'hr_advisor_memory_facts'
       and v_body ? 'forgotten_at'
       and v_body->'forgotten_at' <> 'null'::jsonb then
      execute format('select legal_hold_placed_at is not null from %s where id = $1', v_table_sql)
        into v_legal_hold
        using p_row_id;
      if coalesce(v_legal_hold, false) then
        raise exception 'legal_hold';
      end if;
    end if;
    select string_agg(quote_ident(k) || ' = x.' || quote_ident(k), ', ' order by k)
      into v_assignments
      from jsonb_object_keys(v_body) k
     where not (k = any(array['id', 'organization_id']));
    if v_assignments is null then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
    execute format(
      'update %s t set %s from jsonb_populate_record(null::%s, $1) x where t.id = $2 returning t.sync_revision',
      v_table_sql, v_assignments, v_table_sql
    ) into v_revision using v_body, p_row_id;
  else
    if p_table in ('hr_advisor_memory_facts', 'organizations') then
      raise exception 'bad_sync_write' using errcode = '22023';
    end if;
    if p_base_revision is not null then
      raise exception 'sync_conflict';
    end if;
    select string_agg(quote_ident(k), ', ' order by k),
           string_agg('x.' || quote_ident(k), ', ' order by k)
      into v_columns, v_values
      from jsonb_object_keys(v_body) k;
    execute format(
      'insert into %s (%s) select %s from jsonb_populate_record(null::%s, $1) x returning sync_revision',
      v_table_sql, v_columns, v_values, v_table_sql
    ) into v_revision using v_body;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'table', p_table,
    'row_id', p_row_id,
    'organization_id', p_organization_id
  );
  insert into hr_private.hr_row_sync_operations
    (user_id, operation_id, table_name, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, p_table, p_row_id, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

create or replace function public.hr_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_organization_id uuid,
  p_base_revision bigint,
  p_body jsonb
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return hr_private.hr_row_sync_write(
    p_operation_id, p_table, p_row_id, p_organization_id, p_base_revision, p_body);
end;
$$;

revoke execute on function public.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb)
  from public, anon;
grant execute on function public.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb)
  to authenticated;
revoke all on function hr_private.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb)
  from public, anon;
grant execute on function hr_private.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb)
  to authenticated;

comment on function public.hr_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb) is
  'Admits one collaborative HR row mutation by exact server revision and durable operation receipt.';

commit;
