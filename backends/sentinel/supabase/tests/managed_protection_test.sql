-- Final-state ADR-0037 inert managed-authority schema tests. Run in the same
-- disposable psql invocation after sentinel_test.sql has applied the complete
-- migration chain and created its Maple fixtures. No execution path is tested
-- or implied here.
\set ON_ERROR_STOP on
reset role;
select pg_temp.as_user('');

-- ── Final privilege boundary ────────────────────────────────────────────────

select pg_temp.eq((select count(*)::int from pg_class c join pg_namespace n
  on n.oid=c.relnamespace where n.nspname='public'
  and c.relname in ('sentinel_managed_enrollments','sentinel_managed_grants',
    'sentinel_managed_plans','sentinel_managed_approvals',
    'sentinel_managed_enrollment_revocations','sentinel_managed_grant_revocations',
    'sentinel_managed_approval_withdrawals','sentinel_managed_review_reservations',
    'sentinel_managed_invitations','sentinel_managed_commands',
    'sentinel_managed_command_receipts','sentinel_managed_signer_keys',
    'sentinel_managed_verifier_rate_windows','sentinel_managed_enrollment_renewals',
    'sentinel_managed_rotation_invitations','sentinel_managed_enrollment_key_rotations',
    'sentinel_managed_command_cancellations','sentinel_managed_dispatch_claims',
    'sentinel_managed_audit_events')
  and c.relrowsecurity), 19, 'every managed table enables row security');

select pg_temp.eq((select count(*)::int from pg_constraint constraint_row
  join pg_class table_row on table_row.oid=constraint_row.conrelid
  join pg_namespace schema_row on schema_row.oid=table_row.relnamespace
  where schema_row.nspname='public'
    and table_row.relname='sentinel_managed_audit_events'
    and constraint_row.contype='f'),
  0, 'managed audit evidence stays outside the estate foreign-key lock graph');

select pg_temp.eq((select count(*)::int from pg_class c join pg_namespace n
  on n.oid=c.relnamespace where n.nspname='public' and c.relkind='r'
  and c.relname like 'sentinel_managed%'
  and (has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
       or has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'))),
  0, 'managed records have no direct client privileges');

select pg_temp.eq((select string_agg(c.relname, ' ' order by c.relname)
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind='r' and c.relname like 'sentinel_managed%'
   and has_table_privilege('service_role',c.oid,'INSERT,UPDATE,DELETE')),
  null::text,
  'the broad service role cannot directly fabricate or rewrite managed authority');

select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_invitations','SELECT,INSERT'),
  false, 'even invitations are only written through the invitation RPC');

-- Internal API principals are terminal roles. Authenticator may become them
-- for a verified request, but they neither inherit nor belong to another role.
select pg_temp.eq((select string_agg(rolname, ' ' order by rolname)
  from pg_roles
  where rolname in ('sentinel_command_verifier','sentinel_enrollment_verifier',
    'sentinel_receipt_verifier','sentinel_dispatcher','sentinel_audit_exporter',
    'sentinel_execution_verifier')
    and rolinherit),
  null::text,
  'managed service principals do not inherit role privileges');
select pg_temp.eq((select string_agg(member.rolname || '>' || parent.rolname, ' ' order by member.rolname || '>' || parent.rolname)
  from pg_auth_members membership
  join pg_roles member on member.oid=membership.member
  join pg_roles parent on parent.oid=membership.roleid
  where member.rolname in ('sentinel_command_verifier','sentinel_enrollment_verifier',
    'sentinel_receipt_verifier','sentinel_dispatcher','sentinel_audit_exporter',
    'sentinel_execution_verifier')),
  null::text,
  'managed service principals are not members of any other role');
select pg_temp.eq((select string_agg(parent.rolname, ' ' order by parent.rolname)
  from pg_auth_members membership
  join pg_roles member on member.oid=membership.member
  join pg_roles parent on parent.oid=membership.roleid
  where member.rolname='authenticator'
    and parent.rolname in ('sentinel_command_verifier','sentinel_enrollment_verifier',
      'sentinel_receipt_verifier','sentinel_dispatcher','sentinel_audit_exporter',
      'sentinel_execution_verifier')),
  'sentinel_audit_exporter sentinel_command_verifier sentinel_dispatcher sentinel_enrollment_verifier sentinel_execution_verifier sentinel_receipt_verifier',
  'authenticator can assume exactly the managed service principals');

-- Security-definer functions share the migration owner, never an API or custom
-- service principal, and carry an empty fixed search path. The row-sync writer
-- is included even though it uses dynamic SQL because its object names are
-- schema-qualified before execution.
select pg_temp.eq((select string_agg(n.nspname || '.' || p.proname || ':' || pg_get_userbyid(p.proowner), ' ' order by n.nspname || '.' || p.proname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname in ('public','sentinel_private') and p.prosecdef
    and pg_get_userbyid(p.proowner) <> current_user),
  null::text,
  'security-definer functions share the migration owner');
select pg_temp.eq((select string_agg(n.nspname || '.' || p.proname, ' ' order by n.nspname || '.' || p.proname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname in ('public','sentinel_private') and p.prosecdef
    and p.proconfig is distinct from array['search_path=""']::text[]),
  null::text,
  'security-definer functions all use an empty fixed search path');

-- The PostgREST-visible public wrapper allowlists are exact for each internal
-- principal. A future endpoint must deliberately change this test and the
-- accompanying privilege review rather than appearing through default grants.
select pg_temp.eq((select string_agg(distinct p.proname, ' ' order by p.proname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and has_function_privilege('sentinel_command_verifier',p.oid,'execute')),
  'sentinel_command_rate_limit sentinel_managed_admit_command sentinel_managed_signer_key',
  'the command verifier public API allowlist is exact');
select pg_temp.eq((select string_agg(distinct p.proname, ' ' order by p.proname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and has_function_privilege('sentinel_enrollment_verifier',p.oid,'execute')),
  'sentinel_enrollment_rate_limit sentinel_managed_consume_invite sentinel_managed_enrollment_expiry sentinel_managed_enrollment_status_poll sentinel_managed_renew_enrollment sentinel_managed_rotate_enrollment_key',
  'the enrollment verifier public API allowlist is exact');
select pg_temp.eq((select string_agg(distinct p.proname, ' ' order by p.proname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and has_function_privilege('sentinel_receipt_verifier',p.oid,'execute')),
  'sentinel_managed_receipt_device_key sentinel_managed_receipt_exact_key sentinel_managed_record_receipt sentinel_receipt_rate_limit',
  'the receipt verifier public API allowlist is exact');
select pg_temp.eq((select string_agg(distinct p.proname, ' ' order by p.proname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and has_function_privilege('sentinel_dispatcher',p.oid,'execute')),
  'sentinel_dispatcher_rate_limit sentinel_managed_begin_dispatch sentinel_managed_dispatch_work sentinel_managed_recheck_execution',
  'the dispatcher public API allowlist is exact');
select pg_temp.eq((select string_agg(distinct p.proname, ' ' order by p.proname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and has_function_privilege('sentinel_execution_verifier',p.oid,'execute')),
  'sentinel_execution_rate_limit sentinel_managed_execution_recheck',
  'the execution verifier public API allowlist is exact');
select pg_temp.eq((select string_agg(distinct p.proname, ' ' order by p.proname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and has_function_privilege('sentinel_audit_exporter',p.oid,'execute')),
  'sentinel_audit_export_rate_limit sentinel_managed_audit_anchor_export sentinel_managed_audit_service_export',
  'the audit exporter public API allowlist is exact');
select pg_temp.eq((select string_agg(role||'='||count::text, ' ' order by role)
  from (
    select 'audit_exporter' as role, count(*) as count
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and has_function_privilege('sentinel_audit_exporter',p.oid,'execute')
    union all
    select 'command_verifier', count(*)
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and has_function_privilege('sentinel_command_verifier',p.oid,'execute')
    union all
    select 'dispatcher', count(*)
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and has_function_privilege('sentinel_dispatcher',p.oid,'execute')
    union all
    select 'enrollment_verifier', count(*)
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and has_function_privilege('sentinel_enrollment_verifier',p.oid,'execute')
    union all
    select 'execution_verifier', count(*)
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and has_function_privilege('sentinel_execution_verifier',p.oid,'execute')
    union all
    select 'receipt_verifier', count(*)
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and has_function_privilege('sentinel_receipt_verifier',p.oid,'execute')
  ) counts),
  'audit_exporter=3 command_verifier=3 dispatcher=4 enrollment_verifier=6 execution_verifier=2 receipt_verifier=4',
  'the internal public API allowlists count exact function signatures, including overloads');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_invite(uuid,uuid)','execute'), true, 'an authenticated admin may request an invitation');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_enrollment_status(uuid,uuid)','execute'), true,
  'an authenticated administrator may read managed enrollment status');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_execution_status(uuid)','execute'), true,
  'an authenticated administrator may read managed execution pause status');
select pg_temp.eq(has_function_privilege('anon',
  'public.sentinel_managed_execution_status(uuid)','execute'), false,
  'an anonymous caller cannot read managed execution pause status');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_execution_status(uuid)','execute'), false,
  'the broad service role cannot read managed execution pause status');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_execution_status(uuid)','execute'), false,
  'the dispatcher cannot read administrator execution pause status');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_execution_status(uuid)','execute'), false,
  'the command verifier cannot read administrator execution pause status');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_execution_status(uuid)','execute'), false,
  'the receipt verifier cannot read administrator execution pause status');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_execution_status(uuid)','execute'), false,
  'the enrollment verifier cannot read administrator execution pause status');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'public.sentinel_managed_execution_status(uuid)','execute'), false,
  'the audit exporter cannot read administrator execution pause status');
select pg_temp.eq((select string_agg(n.nspname || '.' || p.proname || ':' || p.provolatile::text, ' ' order by n.nspname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname in ('public','sentinel_private')
    and p.proname='sentinel_managed_execution_status'),
  'public.sentinel_managed_execution_status:s sentinel_private.sentinel_managed_execution_status:s',
  'managed execution pause status is explicitly stable in both wrapper and implementation');
select pg_temp.eq(has_function_privilege('anon',
  'public.sentinel_managed_enrollment_status(uuid,uuid)','execute'), false,
  'an anonymous caller cannot read managed enrollment status');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_enrollment_status(uuid,uuid)','execute'), false,
  'the broad service role cannot read managed enrollment status');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_enrollment_status(uuid,uuid)','execute'), false,
  'the enrollment verifier cannot read administrator enrollment status');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_enrollment_status(uuid,uuid)','execute'), false,
  'the dispatcher cannot read administrator enrollment status');
select pg_temp.eq((select string_agg(n.nspname || '.' || p.proname || ':' || p.provolatile::text, ' ' order by n.nspname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname in ('public','sentinel_private')
    and p.proname='sentinel_managed_enrollment_status'),
  'public.sentinel_managed_enrollment_status:s sentinel_private.sentinel_managed_enrollment_status:s',
  'managed enrollment status is explicitly stable in both wrapper and implementation');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer)','execute'), true,
  'an authenticated administrator may read managed plan review evidence');
select pg_temp.eq(has_function_privilege('anon',
  'public.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer)','execute'), false,
  'an anonymous caller cannot read managed plan review evidence');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer)','execute'), false,
  'the broad service role cannot read managed plan review evidence');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer)','execute'), false,
  'the dispatcher cannot read administrator plan review evidence');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'public.sentinel_managed_plan_page(uuid,uuid,bigint,uuid,integer)','execute'), false,
  'the audit exporter cannot read administrator plan review evidence');
select pg_temp.eq((select string_agg(n.nspname || '.' || p.proname || ':' || p.provolatile::text, ' ' order by n.nspname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname in ('public','sentinel_private')
    and p.proname='sentinel_managed_plan_page'),
  'public.sentinel_managed_plan_page:s sentinel_private.sentinel_managed_plan_page:s',
  'managed plan review reads are explicitly stable in both wrapper and implementation');
select pg_temp.eq((select count(*)::int from pg_catalog.pg_indexes
  where schemaname='public' and tablename='sentinel_managed_plans'
    and indexname='sentinel_managed_plans_review_page'), 1,
  'managed plan review paging has its tenant asset cursor index');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)','execute'), false,
  'a client cannot consume its own invitation proof');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)','execute'), false,
  'the broad service role cannot consume proof-bearing invitations');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)','execute'), true,
  'the dedicated enrollment verifier can consume proof-bearing invitations');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)','execute'), false,
  'the command verifier cannot consume proof-bearing invitations');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)','execute'), true,
  'the dedicated enrollment verifier can read proof-bound enrollment expiry');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)','execute'), false,
  'a client cannot directly read verifier enrollment expiry');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)','execute'), false,
  'the broad service role cannot read verifier enrollment expiry');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)','execute'), false,
  'the command verifier cannot read enrollment expiry');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)','execute'), false,
  'the receipt verifier cannot read enrollment expiry');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)','execute'), false,
  'the dispatcher cannot read enrollment expiry');
select pg_temp.eq((select string_agg(n.nspname || '.' || p.proname || ':' || p.provolatile::text, ' ' order by n.nspname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname in ('public','sentinel_private')
    and p.proname='sentinel_managed_enrollment_expiry'),
  'public.sentinel_managed_enrollment_expiry:s sentinel_private.sentinel_managed_enrollment_expiry:s',
  'enrollment expiry reads are explicitly stable in both wrapper and implementation');
select pg_temp.eq(has_table_privilege('sentinel_enrollment_verifier','public.sentinel_managed_enrollment_status_challenges','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the enrollment verifier has no status replay-cache table privileges');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_enrollment_status_challenges','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the broad service role has no status replay-cache table privileges');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_enrollment_status_poll(uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)','execute'), true,
  'the enrollment verifier can use the guarded status polling boundary');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'sentinel_private.sentinel_managed_enrollment_status_poll(uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)','execute'), true,
  'the enrollment verifier can reach the wrapped status polling implementation');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_enrollment_status_poll(uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)','execute'), false,
  'the command verifier cannot poll enrollment status');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_enrollment_status_poll(uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)','execute'), false,
  'the receipt verifier cannot poll enrollment status');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_enrollment_status_poll(uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)','execute'), false,
  'the dispatcher cannot poll enrollment status');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_enrollment_status_poll(uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)','execute'), false,
  'a member cannot call the proof-trusting status polling boundary');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_enrollment_status_poll(uuid,uuid,uuid,uuid,text,text,timestamptz,timestamptz)','execute'), false,
  'the broad service role cannot call the proof-trusting status polling boundary');
select pg_temp.eq((select string_agg(n.nspname || '.' || p.proname || ':' || p.provolatile::text, ' ' order by n.nspname)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname in ('public','sentinel_private')
    and p.proname='sentinel_managed_enrollment_status_poll'),
  'public.sentinel_managed_enrollment_status_poll:v sentinel_private.sentinel_managed_enrollment_status_poll:v',
  'enrollment status polling is explicitly volatile because it consumes replay identity');
select pg_temp.eq(has_table_privilege('sentinel_enrollment_verifier','public.sentinel_managed_invitations','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the enrollment verifier has no invitation table privileges');
select pg_temp.eq(has_table_privilege('sentinel_enrollment_verifier','public.sentinel_managed_enrollments','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the enrollment verifier has no enrollment table privileges');
select pg_temp.eq(has_schema_privilege('sentinel_enrollment_verifier','sentinel_private','USAGE'),
  true, 'the enrollment verifier can reach its wrapped private implementation');
select pg_temp.eq(has_table_privilege('sentinel_enrollment_verifier','public.sentinel_managed_enrollment_renewals','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the enrollment verifier has no renewal-evidence table privileges');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_enrollment_renewals','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the broad service role has no renewal-evidence table privileges');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz)','execute'), true,
  'the enrollment verifier can use the guarded renewal boundary');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'sentinel_private.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz)','execute'), true,
  'the enrollment verifier can reach the wrapped renewal implementation');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz)','execute'), false,
  'the command verifier cannot renew enrollments');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz)','execute'), false,
  'the receipt verifier cannot renew enrollments');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz)','execute'), false,
  'a member cannot call the proof-trusting renewal boundary');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_renew_enrollment(uuid,uuid,uuid,uuid,text,text,text,timestamptz,timestamptz)','execute'), false,
  'the broad service role cannot call the proof-trusting renewal boundary');
select pg_temp.eq(has_table_privilege('sentinel_enrollment_verifier','public.sentinel_managed_rotation_invitations','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the enrollment verifier has no rotation-invitation table privileges');
select pg_temp.eq(has_table_privilege('sentinel_enrollment_verifier','public.sentinel_managed_enrollment_key_rotations','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the enrollment verifier has no rotation-evidence table privileges');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_invite_rotation(uuid,uuid,uuid)','execute'), true,
  'an authenticated admin may request a rotation invitation');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_invite_rotation(uuid,uuid,uuid)','execute'), false,
  'the broad service role cannot request rotation invitations');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), true,
  'the enrollment verifier can use the guarded rotation boundary');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), false,
  'the command verifier cannot rotate enrollment keys');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), false,
  'the receipt verifier cannot rotate enrollment keys');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), false,
  'a member cannot call the proof-trusting rotation boundary');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_rotate_enrollment_key(uuid,uuid,uuid,uuid,uuid,text,text,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), false,
  'the broad service role cannot call the proof-trusting rotation boundary');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_withdraw_invitation(uuid,uuid,uuid)','execute'), true,
  'an authenticated admin may cancel an enrollment invitation');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_withdraw_rotation_invitation(uuid,uuid,uuid,uuid)','execute'), true,
  'an authenticated admin may cancel a rotation invitation');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_withdraw_invitation(uuid,uuid,uuid)','execute'), false,
  'the broad service role cannot cancel enrollment invitations');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_withdraw_rotation_invitation(uuid,uuid,uuid,uuid)','execute'), false,
  'the broad service role cannot cancel rotation invitations');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_withdraw_invitation(uuid,uuid,uuid)','execute'), false,
  'the enrollment verifier cannot cancel enrollment invitations');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_withdraw_rotation_invitation(uuid,uuid,uuid,uuid)','execute'), false,
  'the enrollment verifier cannot cancel rotation invitations');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,text,timestamptz)','execute'), true,
  'an authenticated grantee may create a parameter-bearing plan');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,text,timestamptz)','execute'), false,
  'the broad service role cannot create a parameter-bearing plan');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,text,timestamptz)','execute'), false,
  'the command verifier cannot create managed plans');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_set_execution_paused(uuid,boolean)','execute'), true,
  'an authenticated admin may use the managed execution emergency stop');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), false,
  'a client cannot admit a managed command');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), false,
  'the broad service role cannot admit a managed command');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), true,
  'the future verifier principal has the narrow admission grant');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz)','execute'), false,
  'the command verifier cannot record receipt evidence');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_signer_key(uuid,text)','execute'), true,
  'the command verifier can look up one active signer');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_cancel_command(uuid,uuid)','execute'), true,
  'an authenticated admin may cancel an admitted command');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_cancel_command(uuid,uuid)','execute'), false,
  'the broad service role cannot cancel admitted commands');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_cancel_command(uuid,uuid)','execute'), false,
  'the command verifier cannot cancel admitted commands');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_cancel_command(uuid,uuid)','execute'), false,
  'the receipt verifier cannot cancel admitted commands');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_cancel_command(uuid,uuid)','execute'), false,
  'the enrollment verifier cannot cancel admitted commands');
select pg_temp.eq(has_table_privilege('authenticated','public.sentinel_managed_command_cancellations','SELECT,INSERT,UPDATE,DELETE'),
  false, 'members have no command-cancellation table privileges');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_command_cancellations','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the broad service role has no command-cancellation table privileges');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_begin_dispatch(uuid,uuid)','execute'), true,
  'the dedicated dispatcher can use the guarded dispatch-claim boundary');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'sentinel_private.sentinel_managed_begin_dispatch(uuid,uuid)','execute'), true,
  'the dispatcher can reach the wrapped dispatch-claim implementation');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_begin_dispatch(uuid,uuid)','execute'), false,
  'a member cannot claim managed dispatch');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_begin_dispatch(uuid,uuid)','execute'), false,
  'the broad service role cannot claim managed dispatch');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_begin_dispatch(uuid,uuid)','execute'), false,
  'the command verifier cannot claim managed dispatch');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_begin_dispatch(uuid,uuid)','execute'), false,
  'the receipt verifier cannot claim managed dispatch');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_begin_dispatch(uuid,uuid)','execute'), false,
  'the enrollment verifier cannot claim managed dispatch');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_recheck_execution(uuid,uuid)','execute'), true,
  'the dedicated dispatcher can use the pre-execution recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'sentinel_private.sentinel_managed_recheck_execution(uuid,uuid)','execute'), true,
  'the dispatcher can reach the wrapped pre-execution recheck implementation');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'sentinel_private.sentinel_managed_dispatch_authority_state(uuid,uuid,boolean)','execute'), false,
  'the dispatcher cannot call the shared dispatch validation helper directly');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_recheck_execution(uuid,uuid)','execute'), false,
  'a member cannot use the pre-execution recheck boundary');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_recheck_execution(uuid,uuid)','execute'), false,
  'the broad service role cannot use the pre-execution recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_recheck_execution(uuid,uuid)','execute'), false,
  'the command verifier cannot use the pre-execution recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_recheck_execution(uuid,uuid)','execute'), false,
  'the receipt verifier cannot use the pre-execution recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_recheck_execution(uuid,uuid)','execute'), false,
  'the enrollment verifier cannot use the pre-execution recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'public.sentinel_managed_execution_recheck(uuid,uuid)','execute'), true,
  'the execution verifier can use the separate execution-recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'sentinel_private.sentinel_managed_execution_recheck(uuid,uuid)','execute'), true,
  'the execution verifier can reach the wrapped execution-recheck implementation');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'sentinel_private.sentinel_managed_dispatch_authority_state(uuid,uuid,boolean)','execute'), false,
  'the execution verifier cannot call the shared dispatch validation helper directly');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'public.sentinel_managed_begin_dispatch(uuid,uuid)','execute'), false,
  'the execution verifier cannot claim dispatch');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'public.sentinel_managed_dispatch_work(uuid,uuid)','execute'), false,
  'the execution verifier cannot read command work');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'public.sentinel_managed_recheck_execution(uuid,uuid)','execute'), false,
  'the execution verifier cannot use the dispatcher preflight recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_execution_recheck(uuid,uuid)','execute'), false,
  'the dispatcher cannot use the separate execution-recheck boundary');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_execution_recheck(uuid,uuid)','execute'), false,
  'a member cannot use the separate execution-recheck boundary');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_execution_recheck(uuid,uuid)','execute'), false,
  'the broad service role cannot use the separate execution-recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_execution_recheck(uuid,uuid)','execute'), false,
  'the command verifier cannot use the separate execution-recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_execution_recheck(uuid,uuid)','execute'), false,
  'the receipt verifier cannot use the separate execution-recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_execution_recheck(uuid,uuid)','execute'), false,
  'the enrollment verifier cannot use the separate execution-recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'public.sentinel_managed_execution_recheck(uuid,uuid)','execute'), false,
  'the audit exporter cannot use the separate execution-recheck boundary');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_dispatch_work(uuid,uuid)','execute'), true,
  'the dedicated dispatcher can use the claimed-work lookup boundary');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'sentinel_private.sentinel_managed_dispatch_work(uuid,uuid)','execute'), true,
  'the dispatcher can reach the wrapped claimed-work lookup implementation');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_dispatch_work(uuid,uuid)','execute'), false,
  'a member cannot use the claimed-work lookup boundary');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_dispatch_work(uuid,uuid)','execute'), false,
  'the broad service role cannot use the claimed-work lookup boundary');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_dispatch_work(uuid,uuid)','execute'), false,
  'the command verifier cannot use the claimed-work lookup boundary');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_dispatch_work(uuid,uuid)','execute'), false,
  'the receipt verifier cannot use the claimed-work lookup boundary');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_dispatch_work(uuid,uuid)','execute'), false,
  'the enrollment verifier cannot use the claimed-work lookup boundary');
select pg_temp.eq(has_schema_privilege('sentinel_dispatcher','sentinel_private','USAGE'),
  true, 'the dispatcher can reach its wrapped private implementation');
select pg_temp.eq(has_schema_privilege('sentinel_execution_verifier','sentinel_private','USAGE'),
  true, 'the execution verifier can reach its wrapped private implementation');
select pg_temp.eq((select string_agg(c.relname, ' ' order by c.relname)
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind='r' and c.relname like 'sentinel_managed%'
   and has_table_privilege('sentinel_execution_verifier',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')),
  null::text, 'the execution verifier has no managed authority table privileges');
select pg_temp.eq(has_sequence_privilege('sentinel_execution_verifier','public.sentinel_managed_audit_events_sequence_seq','USAGE,SELECT,UPDATE'),
  false, 'the execution verifier cannot advance or inspect the audit sequence');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'sentinel_private.sentinel_managed_audit_append(uuid,uuid,text,text,text,jsonb)','execute'), false,
  'the execution verifier cannot call the audit writer directly');
select pg_temp.eq(has_table_privilege('sentinel_dispatcher','public.sentinel_managed_audit_events','SELECT,INSERT,UPDATE,DELETE,TRUNCATE'),
  false, 'the dispatcher has no managed audit table privileges');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_audit_events','SELECT,INSERT,UPDATE,DELETE,TRUNCATE'),
  false, 'the broad service role has no managed audit table privileges');
select pg_temp.eq(has_table_privilege('authenticated','public.sentinel_managed_audit_events','SELECT,INSERT,UPDATE,DELETE,TRUNCATE'),
  false, 'members have no managed audit table privileges');
select pg_temp.eq(has_sequence_privilege('sentinel_dispatcher','public.sentinel_managed_audit_events_sequence_seq','USAGE,SELECT,UPDATE'),
  false, 'the dispatcher cannot advance or inspect the audit sequence');
select pg_temp.eq(has_sequence_privilege('service_role','public.sentinel_managed_audit_events_sequence_seq','USAGE,SELECT,UPDATE'),
  false, 'the broad service role cannot advance or inspect the audit sequence');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'sentinel_private.sentinel_managed_audit_append(uuid,uuid,text,text,text,jsonb)','execute'), false,
  'the dispatcher cannot call the audit writer directly');
select pg_temp.eq(has_function_privilege('service_role',
  'sentinel_private.sentinel_managed_audit_append(uuid,uuid,text,text,text,jsonb)','execute'), false,
  'the broad service role cannot call the audit writer directly');
select pg_temp.eq(has_function_privilege('authenticated',
  'sentinel_private.sentinel_managed_grant_audit(uuid,text,text,text,uuid,uuid,uuid,uuid,uuid,text,bigint,uuid)','execute'), false,
  'members cannot call the grant audit helper directly');
select pg_temp.eq(has_function_privilege('service_role',
  'sentinel_private.sentinel_managed_grant_audit(uuid,text,text,text,uuid,uuid,uuid,uuid,uuid,text,bigint,uuid)','execute'), false,
  'the broad service role cannot call the grant audit helper directly');
select pg_temp.eq(has_function_privilege('authenticated',
  'sentinel_private.sentinel_managed_plan_audit(uuid,text,text,text,jsonb)','execute'), false,
  'members cannot call the plan audit helper directly');
select pg_temp.eq(has_function_privilege('service_role',
  'sentinel_private.sentinel_managed_plan_audit(uuid,text,text,text,jsonb)','execute'), false,
  'the broad service role cannot call the plan audit helper directly');
select pg_temp.eq(has_table_privilege('sentinel_audit_exporter','public.sentinel_managed_audit_events','SELECT,INSERT,UPDATE,DELETE,TRUNCATE'),
  false, 'the audit exporter has no managed audit table privileges');
select pg_temp.eq(has_sequence_privilege('sentinel_audit_exporter','public.sentinel_managed_audit_events_sequence_seq','USAGE,SELECT,UPDATE'),
  false, 'the audit exporter cannot advance or inspect the audit sequence');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'sentinel_private.sentinel_managed_audit_append(uuid,uuid,text,text,text,jsonb)','execute'), false,
  'the audit exporter cannot call the audit writer');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_audit_export(uuid,bigint,integer)','execute'), true,
  'authenticated callers can reach the guarded audit export boundary');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'public.sentinel_managed_audit_export(uuid,bigint,integer)','execute'), false,
  'the audit exporter cannot use the tenant audit export boundary');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'public.sentinel_managed_audit_service_export(uuid,bigint,integer)','execute'), true,
  'the audit exporter can reach its narrow audit export boundary');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'public.sentinel_managed_audit_anchor_export(uuid)','execute'), true,
  'the audit exporter can reach its completeness-anchor boundary');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'sentinel_private.sentinel_managed_audit_anchor_export(uuid)','execute'), true,
  'the audit exporter can reach the wrapped completeness-anchor implementation');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_audit_anchor_export(uuid)','execute'), false,
  'members cannot write audit completeness anchors');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_audit_anchor_export(uuid)','execute'), false,
  'the broad service role cannot write audit completeness anchors');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_audit_anchor_export(uuid)','execute'), false,
  'the dispatcher cannot write audit completeness anchors');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_audit_anchor_export(uuid)','execute'), false,
  'the command verifier cannot write audit completeness anchors');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_audit_anchor_export(uuid)','execute'), false,
  'the receipt verifier cannot write audit completeness anchors');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_managed_audit_anchor_export(uuid)','execute'), false,
  'the enrollment verifier cannot write audit completeness anchors');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_audit_service_export(uuid,bigint,integer)','execute'), false,
  'authenticated callers cannot use the machine audit export boundary');
select pg_temp.eq(has_function_privilege('authenticated',
  'sentinel_private.sentinel_managed_audit_export_rows(uuid,bigint,integer)','execute'), false,
  'authenticated callers cannot bypass audit export authorization through the row helper');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'sentinel_private.sentinel_managed_audit_export_rows(uuid,bigint,integer)','execute'), false,
  'the audit exporter cannot bypass its boundary through the row helper');
select pg_temp.eq(has_function_privilege('service_role',
  'sentinel_private.sentinel_managed_audit_export_rows(uuid,bigint,integer)','execute'), false,
  'the broad service role cannot bypass audit export authorization through the row helper');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_audit_export(uuid,bigint,integer)','execute'), false,
  'the broad service role cannot export managed audit evidence');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_audit_export(uuid,bigint,integer)','execute'), false,
  'the dispatcher cannot export managed audit evidence');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_audit_service_export(uuid,bigint,integer)','execute'), false,
  'the broad service role cannot use the machine audit export boundary');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_audit_service_export(uuid,bigint,integer)','execute'), false,
  'the dispatcher cannot use the machine audit export boundary');
select pg_temp.eq((select count(*)::int from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.proname in ('sentinel_managed_audit_export','sentinel_managed_audit_service_export')
    and (has_function_privilege('sentinel_command_verifier',p.oid,'execute')
      or has_function_privilege('sentinel_receipt_verifier',p.oid,'execute')
      or has_function_privilege('sentinel_enrollment_verifier',p.oid,'execute'))), 0,
  'the verifier principals cannot export managed audit evidence');
select pg_temp.eq(has_table_privilege('sentinel_dispatcher','public.sentinel_managed_dispatch_claims','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the dispatcher has no dispatch-claim table privileges');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_dispatch_claims','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the broad service role has no dispatch-claim table privileges');
select pg_temp.eq(has_table_privilege('authenticated','public.sentinel_managed_dispatch_claims','SELECT,INSERT,UPDATE,DELETE'),
  false, 'members have no dispatch-claim table privileges');
select pg_temp.eq((select string_agg(c.relname, ' ' order by c.relname)
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind='r' and c.relname like 'sentinel_managed%'
   and has_table_privilege('sentinel_dispatcher',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')),
  null::text, 'the dispatcher has no managed authority table privileges');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), false,
  'the dispatcher cannot admit commands');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz)','execute'), false,
  'the dispatcher cannot record receipt evidence');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)','execute'), false,
  'the dispatcher cannot consume enrollment invitations');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_cancel_command(uuid,uuid)','execute'), false,
  'the dispatcher cannot cancel commands');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_managed_signer_key(uuid,text)','execute'), false,
  'the dispatcher cannot look up release signers');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_managed_receipt_device_key(uuid,uuid)','execute'), false,
  'the command verifier cannot look up enrolled receipt device keys');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_admit_command(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,bigint,text,text,text,text,text,text,timestamptz,timestamptz)','execute'), false,
  'the receipt verifier cannot admit commands');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_signer_key(uuid,text)','execute'), false,
  'the receipt verifier cannot look up command signers');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz)','execute'), true,
  'the receipt verifier has the narrow receipt grant');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_managed_receipt_device_key(uuid,uuid)','execute'), true,
  'the receipt verifier can look up one enrolled receipt device key');
select pg_temp.eq(has_schema_privilege('sentinel_receipt_verifier','sentinel_private','USAGE'),
  true, 'the receipt verifier can reach its wrapped private implementations');
select pg_temp.eq(has_table_privilege('sentinel_receipt_verifier','public.sentinel_managed_command_receipts','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the receipt verifier has no receipt-table privileges');
select pg_temp.eq(has_table_privilege('sentinel_command_verifier','public.sentinel_managed_command_receipts','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the command verifier has no receipt-table privileges');
select pg_temp.eq(has_table_privilege('sentinel_receipt_verifier','public.sentinel_managed_enrollments','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the receipt verifier has no enrollment-table privileges');
select pg_temp.eq(has_table_privilege('authenticated','public.sentinel_managed_policy_definitions','SELECT,INSERT,UPDATE,DELETE'),
  false, 'members have no policy-registry table privileges');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_policy_definitions','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the broad service role has no policy-registry table privileges');
select pg_temp.eq(has_function_privilege('authenticated',
  'sentinel_private.sentinel_managed_parameters_valid(text,bigint,bytea)','execute'), false,
  'the typed parameter validator remains an internal implementation detail');
select pg_temp.eq(pg_temp.refused($$update public.sentinel_managed_policy_definitions set parameter_format='CHANGED'$$,
  'managed policy definitions are immutable'), 'refused', 'policy definitions cannot be updated');
select pg_temp.eq(pg_temp.refused($$delete from public.sentinel_managed_policy_definitions$$,
  'managed policy definitions are immutable'), 'refused', 'policy definitions cannot be deleted');
select pg_temp.eq(pg_temp.refused($$truncate public.sentinel_managed_policy_definitions$$,
  'managed policy definitions are immutable'), 'refused', 'policy definitions cannot be truncated');
select pg_temp.eq(sentinel_private.sentinel_managed_parameters_valid('host_firewall',2,
  convert_to(E'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop_rollback\nservice_port=41001\nmanagement_port=41002\n','UTF8')),
  true, 'the immutable rollback policy definition validates its exact parameter bytes');
select pg_temp.eq(sentinel_private.sentinel_managed_parameters_valid('host_firewall',2,
  convert_to(E'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\nservice_port=41001\nmanagement_port=41002\n','UTF8')),
  false, 'the rollback policy definition refuses the forward-drop operation');
select pg_temp.eq(sentinel_private.sentinel_managed_parameters_valid('host_firewall',1,
  convert_to(E'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop_rollback\nservice_port=41001\nmanagement_port=41002\n','UTF8')),
  false, 'the forward-drop policy definition refuses the rollback operation');
select pg_temp.eq(has_table_privilege('sentinel_enrollment_verifier','public.sentinel_managed_verifier_rate_windows','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the enrollment verifier has no rate-window table privileges');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_verifier_rate_windows','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the broad service role has no rate-window table privileges');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_enrollment_rate_limit(integer)','execute'), true,
  'the enrollment verifier can use its distributed rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'sentinel_private.sentinel_enrollment_rate_limit_at(integer,timestamptz)','execute'), true,
  'the enrollment verifier can reach only its pinned rate-ceiling implementation');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'sentinel_private.sentinel_verifier_rate_limit_at(text,integer,timestamptz)','execute'), false,
  'the enrollment verifier cannot reach the cross-bucket rate implementation');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_enrollment_rate_limit(integer)','execute'), false,
  'the command verifier cannot use the enrollment rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_enrollment_rate_limit(integer)','execute'), false,
  'the receipt verifier cannot use the enrollment rate ceiling');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_enrollment_rate_limit(integer)','execute'), false,
  'a member cannot use the enrollment rate ceiling');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_enrollment_rate_limit(integer)','execute'), false,
  'the broad service role cannot use the enrollment rate ceiling');
select pg_temp.eq(sentinel_private.sentinel_enrollment_rate_limit_at(2,'2100-01-01 00:00:10+00'::timestamptz),
  true, 'the first distributed enrollment request in a minute is allowed');
select pg_temp.eq(sentinel_private.sentinel_enrollment_rate_limit_at(2,'2100-01-01 00:00:20+00'::timestamptz),
  true, 'the second distributed enrollment request in a minute is allowed');
select pg_temp.eq(sentinel_private.sentinel_enrollment_rate_limit_at(2,'2100-01-01 00:00:30+00'::timestamptz),
  false, 'the third distributed enrollment request in a minute is refused');
select pg_temp.eq((select request_count from public.sentinel_managed_verifier_rate_windows
  where bucket='enrollment' and window_start='2100-01-01 00:00:00+00'::timestamptz), 2::bigint,
  'a refused over-limit request does not rewrite the shared window count');
select pg_temp.eq(sentinel_private.sentinel_enrollment_rate_limit_at(2,'2100-01-01 00:01:00+00'::timestamptz),
  true, 'the next fixed minute has its own distributed enrollment window');
select pg_temp.eq(sentinel_private.sentinel_enrollment_rate_limit_at(0,'2100-01-01 00:02:00+00'::timestamptz),
  false, 'a zero enrollment rate limit fails closed');
select pg_temp.eq(sentinel_private.sentinel_enrollment_rate_limit_at(null,null),
  false, 'a null enrollment rate limit or clock fails closed');
select pg_temp.eq(sentinel_private.sentinel_command_rate_limit_at(1,'2100-01-01 00:00:40+00'::timestamptz),
  true, 'the command rate ceiling has an independent bucket');
select pg_temp.eq(sentinel_private.sentinel_receipt_rate_limit_at(1,'2100-01-01 00:00:50+00'::timestamptz),
  true, 'the receipt rate ceiling has an independent bucket');
select pg_temp.eq(sentinel_private.sentinel_verifier_rate_limit_at('other',1,'2100-01-01 00:00:55+00'::timestamptz),
  false, 'an unknown verifier rate bucket fails closed');
select pg_temp.eq(sentinel_private.sentinel_verifier_rate_limit_at(null,1,'2100-01-01 00:00:56+00'::timestamptz),
  false, 'a null verifier rate bucket fails closed');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_command_rate_limit(integer)','execute'), true,
  'the command verifier can use its own distributed rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_receipt_rate_limit(integer)','execute'), false,
  'the command verifier cannot use the receipt rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_receipt_rate_limit(integer)','execute'), true,
  'the receipt verifier can use its own distributed rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_command_rate_limit(integer)','execute'), false,
  'the receipt verifier cannot use the command rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_command_rate_limit(integer)','execute'), false,
  'the enrollment verifier cannot use the command rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'sentinel_private.sentinel_command_rate_limit_at(integer,timestamptz)','execute'), true,
  'the command verifier can reach its pinned rate-ceiling implementation');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'sentinel_private.sentinel_enrollment_rate_limit_at(integer,timestamptz)','execute'), false,
  'the command verifier cannot reach the enrollment rate implementation');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'sentinel_private.sentinel_receipt_rate_limit_at(integer,timestamptz)','execute'), true,
  'the receipt verifier can reach its pinned rate-ceiling implementation');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'sentinel_private.sentinel_enrollment_rate_limit_at(integer,timestamptz)','execute'), false,
  'the receipt verifier cannot reach the enrollment rate implementation');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'sentinel_private.sentinel_verifier_rate_limit_at(text,integer,timestamptz)','execute'), false,
  'the command verifier cannot reach the cross-bucket rate implementation');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'sentinel_private.sentinel_verifier_rate_limit_at(text,integer,timestamptz)','execute'), false,
  'the receipt verifier cannot reach the cross-bucket rate implementation');
select pg_temp.eq(sentinel_private.sentinel_dispatcher_rate_limit_at(1,'2100-01-01 00:00:52+00'::timestamptz),
  true, 'the dispatcher rate ceiling has an independent bucket');
select pg_temp.eq(sentinel_private.sentinel_dispatcher_rate_limit_at(1,'2100-01-01 00:00:53+00'::timestamptz),
  false, 'the dispatcher rate ceiling refuses over its independent bucket');
select pg_temp.eq(has_table_privilege('sentinel_dispatcher','public.sentinel_managed_verifier_rate_windows','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the dispatcher has no rate-window table privileges');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_dispatcher_rate_limit(integer)','execute'), true,
  'the dispatcher can use its own distributed rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'sentinel_private.sentinel_dispatcher_rate_limit_at(integer,timestamptz)','execute'), true,
  'the dispatcher can reach its pinned rate-ceiling implementation');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'sentinel_private.sentinel_verifier_rate_limit_at(text,integer,timestamptz)','execute'), false,
  'the dispatcher cannot reach the cross-bucket rate implementation');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_command_rate_limit(integer)','execute'), false,
  'the dispatcher cannot use the command verifier rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_enrollment_rate_limit(integer)','execute'), false,
  'the dispatcher cannot use the enrollment verifier rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_receipt_rate_limit(integer)','execute'), false,
  'the dispatcher cannot use the receipt verifier rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_dispatcher_rate_limit(integer)','execute'), false,
  'the command verifier cannot use the dispatcher rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_dispatcher_rate_limit(integer)','execute'), false,
  'the receipt verifier cannot use the dispatcher rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_dispatcher_rate_limit(integer)','execute'), false,
  'the enrollment verifier cannot use the dispatcher rate ceiling');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_dispatcher_rate_limit(integer)','execute'), false,
  'a member cannot use the dispatcher rate ceiling');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_dispatcher_rate_limit(integer)','execute'), false,
  'the broad service role cannot use the dispatcher rate ceiling');
select pg_temp.eq(sentinel_private.sentinel_audit_export_rate_limit_at(1,'2100-01-01 00:00:54+00'::timestamptz),
  true, 'the audit-export rate ceiling has an independent bucket');
select pg_temp.eq(sentinel_private.sentinel_audit_export_rate_limit_at(1,'2100-01-01 00:00:55+00'::timestamptz),
  false, 'the audit-export rate ceiling refuses over its independent bucket');
select pg_temp.eq((select request_count from public.sentinel_managed_verifier_rate_windows
  where bucket='audit_export' and window_start='2100-01-01 00:00:00+00'::timestamptz), 1::bigint,
  'a refused audit-export request does not rewrite the shared window count');
select pg_temp.eq(sentinel_private.sentinel_audit_export_rate_limit_at(1,'2100-01-01 00:01:00+00'::timestamptz),
  true, 'the next fixed minute has its own audit-export window');
select pg_temp.eq(sentinel_private.sentinel_audit_export_rate_limit_at(0,'2100-01-01 00:02:00+00'::timestamptz),
  false, 'a zero audit-export rate limit fails closed');
select pg_temp.eq(sentinel_private.sentinel_audit_export_rate_limit_at(null,null),
  false, 'a null audit-export rate limit or clock fails closed');
select pg_temp.eq(has_table_privilege('sentinel_audit_exporter','public.sentinel_managed_verifier_rate_windows','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the audit exporter has no rate-window table privileges');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'public.sentinel_audit_export_rate_limit(integer)','execute'), true,
  'the audit exporter can use its own distributed rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'sentinel_private.sentinel_audit_export_rate_limit_at(integer,timestamptz)','execute'), true,
  'the audit exporter can reach its pinned rate-ceiling implementation');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'sentinel_private.sentinel_verifier_rate_limit_at(text,integer,timestamptz)','execute'), false,
  'the audit exporter cannot reach the cross-bucket rate implementation');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'public.sentinel_dispatcher_rate_limit(integer)','execute'), false,
  'the audit exporter cannot use the dispatcher rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_audit_export_rate_limit(integer)','execute'), false,
  'the dispatcher cannot use the audit-export rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_audit_export_rate_limit(integer)','execute'), false,
  'the command verifier cannot use the audit-export rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_audit_export_rate_limit(integer)','execute'), false,
  'the receipt verifier cannot use the audit-export rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_audit_export_rate_limit(integer)','execute'), false,
  'the enrollment verifier cannot use the audit-export rate ceiling');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_audit_export_rate_limit(integer)','execute'), false,
  'a member cannot use the audit-export rate ceiling');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_audit_export_rate_limit(integer)','execute'), false,
  'the broad service role cannot use the audit-export rate ceiling');
select pg_temp.eq(sentinel_private.sentinel_execution_rate_limit_at(1,'2100-01-01 00:00:57+00'::timestamptz),
  true, 'the execution-recheck rate ceiling has an independent bucket');
select pg_temp.eq(sentinel_private.sentinel_execution_rate_limit_at(1,'2100-01-01 00:00:58+00'::timestamptz),
  false, 'the execution-recheck rate ceiling refuses over its independent bucket');
select pg_temp.eq((select request_count from public.sentinel_managed_verifier_rate_windows
  where bucket='execution' and window_start='2100-01-01 00:00:00+00'::timestamptz), 1::bigint,
  'a refused execution-recheck request does not rewrite the shared window count');
select pg_temp.eq(sentinel_private.sentinel_execution_rate_limit_at(1,'2100-01-01 00:01:00+00'::timestamptz),
  true, 'the next fixed minute has its own execution-recheck window');
select pg_temp.eq(sentinel_private.sentinel_execution_rate_limit_at(0,'2100-01-01 00:02:00+00'::timestamptz),
  false, 'a zero execution-recheck rate limit fails closed');
select pg_temp.eq(sentinel_private.sentinel_execution_rate_limit_at(null,null),
  false, 'a null execution-recheck rate limit or clock fails closed');
select pg_temp.eq(has_table_privilege('sentinel_execution_verifier','public.sentinel_managed_verifier_rate_windows','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the execution verifier has no rate-window table privileges');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'public.sentinel_execution_rate_limit(integer)','execute'), true,
  'the execution verifier can use its own distributed rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'sentinel_private.sentinel_execution_rate_limit_at(integer,timestamptz)','execute'), true,
  'the execution verifier can reach its pinned rate-ceiling implementation');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'sentinel_private.sentinel_verifier_rate_limit_at(text,integer,timestamptz)','execute'), false,
  'the execution verifier cannot reach the cross-bucket rate implementation');
select pg_temp.eq(has_function_privilege('sentinel_execution_verifier',
  'public.sentinel_dispatcher_rate_limit(integer)','execute'), false,
  'the execution verifier cannot use the dispatcher rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_dispatcher',
  'public.sentinel_execution_rate_limit(integer)','execute'), false,
  'the dispatcher cannot use the execution-recheck rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_command_verifier',
  'public.sentinel_execution_rate_limit(integer)','execute'), false,
  'the command verifier cannot use the execution-recheck rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_receipt_verifier',
  'public.sentinel_execution_rate_limit(integer)','execute'), false,
  'the receipt verifier cannot use the execution-recheck rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_enrollment_verifier',
  'public.sentinel_execution_rate_limit(integer)','execute'), false,
  'the enrollment verifier cannot use the execution-recheck rate ceiling');
select pg_temp.eq(has_function_privilege('sentinel_audit_exporter',
  'public.sentinel_execution_rate_limit(integer)','execute'), false,
  'the audit exporter cannot use the execution-recheck rate ceiling');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_execution_rate_limit(integer)','execute'), false,
  'a member cannot use the execution-recheck rate ceiling');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_execution_rate_limit(integer)','execute'), false,
  'the broad service role cannot use the execution-recheck rate ceiling');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_receipt_device_key(uuid,uuid)','execute'), false,
  'the broad service role cannot use the receipt device-key lookup');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_signer_key(uuid,text)','execute'), false,
  'the broad service role cannot use the signer lookup');
select pg_temp.eq(has_table_privilege('sentinel_command_verifier','public.sentinel_managed_signer_keys','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the future verifier principal has no signer table privileges');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz)','execute'), false,
  'the broad service role cannot record managed receipts');
select pg_temp.eq(has_column_privilege('authenticated','public.organizations','managed_execution_paused_at','UPDATE'),
  false, 'the emergency stop column is not directly member writable');
select pg_temp.eq((select count(*)::int from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.proname like 'sentinel\_managed\_%' and p.prosecdef
    and has_function_privilege('authenticated',p.oid,'execute')), 0,
  'managed public RPCs are narrow invoker wrappers over private implementations');

-- ── Enrollment invitation and proof-consumption boundary ────────────────────

-- Adam was removed and Mia left while proving the team lifecycle above.
-- Restore their intended admin/member fixtures so exact grantee/approver and
-- ordinary-member authorization boundaries are tested with live memberships;
-- this is disposable fixture state, not production data.
set role service_role;
insert into public.organization_members (organization_id,user_id,role,invited_by)
values (:'maple',:'adam','admin',:'ada'),(:'maple',:'mia','member',:'ada')
on conflict (organization_id,user_id) do nothing;

set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_invite(:'maple',:'host'), null::jsonb,
  'a foreign person cannot invite a managed device');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_invite(:'maple',:'host'), null::jsonb,
  'an ordinary member cannot invite a managed device');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_invite(:'maple',:'dom'), null::jsonb,
  'a domain cannot enroll as a managed host');

-- Read-only managed status is administrator-only, exact about enrollment and
-- invitation lifecycle state, and never carries secrets or key material.
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_enrollment_status(:'maple',:'host'), null::jsonb,
  'a signed-out caller cannot read managed enrollment status');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_enrollment_status(:'maple',:'host'), null::jsonb,
  'a foreign person cannot read managed enrollment status');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_enrollment_status(:'maple',:'host'), null::jsonb,
  'an ordinary member cannot read managed enrollment status');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_enrollment_status(:'maple','00000000-0000-0000-0000-000000000099'),
  null::jsonb, 'managed enrollment status hides a missing asset');
select pg_temp.eq(public.sentinel_managed_enrollment_status(:'maple',:'host'),
  pg_catalog.jsonb_build_object(
    'enrollable',true,
    'offboarded',false,
    'enrollment_state','none',
    'enrollment_id',null::text,
    'enrollment_expires_at',null::timestamptz,
    'invitation_state','none',
    'invitation_id',null::text,
    'invitation_expires_at',null::timestamptz),
  'an unmanaged host starts with exact empty enrollment status');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'dom'))->>'enrollable',
  'false', 'a domain is not enrollable as a managed host');

reset role;
update public.organizations set deletion_requested_at=now() where id=:'maple';
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'enrollable',
  'false', 'an organization pending deletion is not enrollable');
reset role;
update public.organizations set deletion_requested_at=null where id=:'maple';
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq((select count(*)::int from jsonb_each(
    public.sentinel_managed_enrollment_status(:'maple',:'host'))), 8,
  'managed enrollment status has exactly its reviewed fields');
select pg_temp.eq((select count(*)::int from jsonb_each(
    public.sentinel_managed_enrollment_status(:'maple',:'host'))
    where key in ('token','token_digest','public_key_hex','key_fingerprint','parameters')), 0,
  'managed enrollment status carries no secret, digest, key material or parameters');

reset role;
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'maple','host','198.51.100.213',:'ada') returning id as status_expired_host \gset
insert into public.sentinel_managed_enrollments
  (organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at)
  values (:'maple',:'status_expired_host',
    encode(extensions.digest(decode(repeat('d',3968),'hex'),'sha256'),'hex'),repeat('d',3968),
    :'ada',now()-interval '40 days',now()-interval '10 days')
  returning id as status_expired_enrollment \gset
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'maple','host','198.51.100.214',:'ada') returning id as status_revoked_host \gset
insert into public.sentinel_managed_enrollments
  (organization_id,asset_id,id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at)
  values (:'maple',:'status_revoked_host','00000000-0000-0000-0000-00000000e001',
    encode(extensions.digest(decode(repeat('e',3968),'hex'),'sha256'),'hex'),repeat('e',3968),
    :'ada',now()-interval '2 days',now()+interval '28 days')
  returning id as status_revoked_enrollment \gset
insert into public.sentinel_managed_enrollment_revocations
  (organization_id,asset_id,enrollment_id,revoked_by)
  values (:'maple',:'status_revoked_host',:'status_revoked_enrollment',:'ada');
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'maple','host','198.51.100.215',:'ada') returning id as status_expired_invite_host \gset
insert into public.sentinel_managed_invitations
  (organization_id,asset_id,issued_by,token_digest,created_at,expires_at)
  values (:'maple',:'status_expired_invite_host',:'ada',repeat('2',64),
    now()-interval '20 minutes',now()-interval '10 minutes');
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'maple','host','198.51.100.216',:'ada') returning id as status_withdrawn_invite_host \gset
insert into public.sentinel_managed_invitations
  (organization_id,asset_id,issued_by,token_digest,created_at,expires_at,withdrawn_at)
  values (:'maple',:'status_withdrawn_invite_host',:'ada',repeat('3',64),
    now()-interval '20 minutes',now()+interval '9 minutes',now()-interval '5 minutes');

set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'status_expired_host'))->>'enrollment_state',
  'expired', 'managed status reports an expired enrollment');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'status_revoked_host'))->>'enrollment_state',
  'revoked', 'managed status reports a revoked enrollment');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'status_expired_invite_host'))->>'invitation_state',
  'expired', 'managed status reports an expired invitation');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'status_withdrawn_invite_host'))->>'invitation_state',
  'withdrawn', 'managed status reports a withdrawn invitation');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'status_expired_host'))->>'enrollment_id',
  null::text, 'an expired enrollment exposes no action identifier');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'status_expired_invite_host'))->>'invitation_id',
  null::text, 'an expired invitation exposes no cancellation identifier');

-- Explicit cancellation removes an outstanding enrollment invitation without
-- consuming it, preserves first-withdrawal evidence and remains retry-safe.
reset role;
set role service_role;
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'maple','host','198.51.100.182',:'ada') returning id as cancel_host \gset
set role authenticated;
select pg_temp.as_user(:'ada');
with i as (select public.sentinel_managed_invite(:'maple',:'cancel_host') j)
select j->>'invitation' as cancel_invitation,
  encode(extensions.digest(convert_to(j->>'token','UTF8'),'sha256'),'hex') as cancel_token_digest
  from i \gset
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_withdraw_invitation(:'maple',:'cancel_host',:'cancel_invitation'),
  false, 'an ordinary member cannot cancel an enrollment invitation');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_withdraw_invitation(:'maple',:'cancel_host',:'cancel_invitation'),
  false, 'a foreign caller cannot cancel an enrollment invitation');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_withdraw_invitation(:'maple',:'cancel_host',:'cancel_invitation'),
  true, 'an administrator cancels an outstanding enrollment invitation');
reset role;
select pg_temp.as_user('');
select withdrawn_at as cancel_first_withdrawn_at from public.sentinel_managed_invitations
  where id=:'cancel_invitation' \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_withdraw_invitation(:'maple',:'cancel_host',:'cancel_invitation'),
  true, 'enrollment-invitation cancellation is retry-safe');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select withdrawn_at=:'cancel_first_withdrawn_at'::timestamptz
    and withdrawn_by=:'ada' from public.sentinel_managed_invitations where id=:'cancel_invitation'),
  true, 'cancellation preserves the first withdrawal actor and timestamp');
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'cancel_host',:'cancel_invitation',
  :'cancel_token_digest',repeat('c',3968)), null::uuid,
  'a cancelled enrollment invitation cannot be consumed');
set role authenticated;
select pg_temp.as_user(:'ada');
with i as (select public.sentinel_managed_invite(:'maple',:'cancel_host') j)
select j->>'invitation' as replaced_invitation from i \gset
select pg_temp.as_user(:'adam');
select public.sentinel_managed_invite(:'maple',:'cancel_host') as replacement_invitation_result \gset
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select withdrawn_by=:'adam' and withdrawn_at is not null
    from public.sentinel_managed_invitations where id=:'replaced_invitation'),
  true, 'a replacement invitation records who withdrew the predecessor');
set role authenticated;
select pg_temp.as_user(:'ada');
select (i->>'invitation') as managed_invitation,
  encode(extensions.digest(convert_to(i->>'token','UTF8'),'sha256'),'hex') as managed_token_digest
  from (select public.sentinel_managed_invite(:'maple',:'host') i) s \gset
reset role;
select expires_at as managed_invitation_expiry from public.sentinel_managed_invitations
  where id=:'managed_invitation' \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'invitation_state',
  'outstanding', 'managed status reports an outstanding invitation');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'invitation_id',
  :'managed_invitation', 'managed status exposes the outstanding invitation cancellation identifier');
select pg_temp.eq(((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'invitation_expires_at')::timestamptz,
  :'managed_invitation_expiry'::timestamptz,
  'managed status carries the exact outstanding invitation expiry');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'invitation_expires_at'
    ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?([+-][0-9]{2}:[0-9]{2}|Z)$',
  true, 'managed status invitation expiry uses RFC 3339 JSON text');

-- The SQL boundary is exercised with the digest a trusted proof service would
-- derive after validating the V2 Ed25519 proof. SQL itself remains unable to
-- validate that signature.
reset role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  repeat('0',64),repeat('a',3968)), null::uuid, 'the wrong invitation secret is refused');
select public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  :'managed_token_digest',repeat('a',3968)) as managed_enrollment \gset
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  :'managed_token_digest',repeat('a',3968)), :'managed_enrollment'::uuid,
  'an exact enrollment retry reconciles after a lost response');
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  :'managed_token_digest',repeat('b',3968)), null::uuid,
  'the same invitation cannot enroll a conflicting key');
select pg_temp.eq((select invitation_id from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  :'managed_invitation'::uuid, 'the enrollment is bound to its consumed invitation');
select expires_at as managed_enrollment_expiry from public.sentinel_managed_enrollments
  where id=:'managed_enrollment' \gset
set role sentinel_enrollment_verifier;
select pg_temp.eq(public.sentinel_managed_enrollment_expiry(:'maple',:'host',:'managed_enrollment'),
  :'managed_enrollment_expiry'::timestamptz,
  'the verifier expiry lookup returns the exact enrolled scope expiry');
select pg_temp.eq(public.sentinel_managed_enrollment_expiry(:'maple','00000000-0000-0000-0000-000000000991'::uuid,:'managed_enrollment'),
  null::timestamptz, 'the verifier expiry lookup refuses a mismatched asset scope');
select pg_temp.eq(public.sentinel_managed_enrollment_expiry(:'maple',:'host','00000000-0000-0000-0000-000000000992'::uuid),
  null::timestamptz, 'the verifier expiry lookup refuses a mismatched enrollment');

-- The status-polling SQL boundary is exercised with digests a trusted proof
-- service would derive after validating the canonical Ed25519 proof. SQL
-- remains unable to validate that signature, but it binds the current enrolled
-- key fingerprint, freshness window, exact scope and one-use proof identity.
select pg_catalog.date_trunc('second',pg_catalog.now()) as status_proof_issued,
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes' as status_proof_expires \gset
select public.sentinel_managed_enrollment_status_poll(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000701',
  '2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',repeat('f0',32),
  :'status_proof_issued'::timestamptz,:'status_proof_expires'::timestamptz) as managed_status_poll \gset
select pg_temp.eq((:'managed_status_poll')::jsonb->>'status_id',
  '00000000-0000-0000-0000-000000000701',
  'device status polling echoes the exact signed status identity');
select pg_temp.eq((:'managed_status_poll')::jsonb->>'enrollment_state',
  'active', 'device status polling reports the active enrollment');
select pg_temp.eq((:'managed_status_poll')::jsonb->>'organization_state',
  'active', 'device status polling reports the active organization');
select pg_temp.eq((:'managed_status_poll')::jsonb->>'asset_state',
  'active', 'device status polling reports the active asset');
select pg_temp.eq(((:'managed_status_poll')::jsonb->>'enrolled_through')::timestamptz,
  :'managed_enrollment_expiry'::timestamptz,
  'device status polling carries the exact enrollment expiry');
select pg_temp.eq((select count(*)::int from jsonb_each((:'managed_status_poll')::jsonb)), 5,
  'device status polling has exactly its reviewed fields');
select pg_temp.eq(public.sentinel_managed_enrollment_status_poll(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000701',
  '2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',repeat('f0',32),
  :'status_proof_issued'::timestamptz,:'status_proof_expires'::timestamptz), null::jsonb,
  'device status polling refuses even an exact replay because no mutation needs reconciliation');
select pg_temp.eq(public.sentinel_managed_enrollment_status_poll(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000702',repeat('0',64),repeat('f1',32),
  pg_catalog.date_trunc('second',pg_catalog.now()),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes'), null::jsonb,
  'device status polling refuses a key fingerprint other than the enrolled key');
select pg_temp.eq(public.sentinel_managed_enrollment_status_poll(:'maple','00000000-0000-0000-0000-000000000991'::uuid,:'managed_enrollment',
  '00000000-0000-0000-0000-000000000703',
  '2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',repeat('f2',32),
  pg_catalog.date_trunc('second',pg_catalog.now()),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes'), null::jsonb,
  'device status polling refuses a mismatched asset scope');
select pg_temp.eq(public.sentinel_managed_enrollment_status_poll(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000704',
  '2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',repeat('f3',32),
  pg_catalog.date_trunc('second',pg_catalog.now())-interval '10 minutes',
  pg_catalog.date_trunc('second',pg_catalog.now())-interval '5 minutes'), null::jsonb,
  'device status polling refuses a stale proof');
select pg_temp.eq(public.sentinel_managed_enrollment_status_poll(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000705',
  '2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',repeat('f4',32),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '1 second',
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes'), null::jsonb,
  'device status polling refuses a future-issued proof');
select pg_temp.eq(public.sentinel_managed_enrollment_status_poll(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000706',
  '2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',repeat('f5',32),
  pg_catalog.date_trunc('second',pg_catalog.now()),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '5 minutes 1 second'), null::jsonb,
  'device status polling refuses an overlong proof window');
reset role;
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_status_challenges
  where organization_id=:'maple' and asset_id=:'host' and enrollment_id=:'managed_enrollment'), 1,
  'refused device status proofs do not consume additional replay identities');
reset role;
insert into public.sentinel_managed_enrollment_status_challenges
  (organization_id,asset_id,enrollment_id,id,status_digest,key_fingerprint,issued_at,proof_expires_at,consumed_at)
  values (:'maple',:'host',:'managed_enrollment','00000000-0000-0000-0000-000000000707',
    repeat('f6',32),'2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',
    now()-interval '30 minutes',now()-interval '20 minutes',now()-interval '20 minutes');
set role sentinel_enrollment_verifier;
select pg_temp.eq((public.sentinel_managed_enrollment_status_poll(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000708',
  '2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',repeat('f7',32),
  pg_catalog.date_trunc('second',pg_catalog.now()),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes'))->>'enrollment_state',
  'active', 'device status polling succeeds while pruning expired replay identities');
reset role;
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_status_challenges
  where status_digest=repeat('f6',32)), 0,
  'expired device status replay identities are pruned');
update public.organizations set deletion_requested_at=now() where id=:'maple';
set role sentinel_enrollment_verifier;
select pg_temp.eq((public.sentinel_managed_enrollment_status_poll(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000709',
  '2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',repeat('f8',32),
  pg_catalog.date_trunc('second',pg_catalog.now()),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes'))->>'organization_state',
  'deletion_requested', 'device status polling reports organization deletion truthfully');
reset role;
update public.organizations set deletion_requested_at=null where id=:'maple';
update public.sentinel_assets set archived_at=now() where organization_id=:'maple' and id=:'host';
set role sentinel_enrollment_verifier;
select pg_temp.eq((public.sentinel_managed_enrollment_status_poll(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-00000000070a',
  '2e4e883b6ce20ce1d53cabda32b6c805a37312e6a8960d1bd29b858484afa688',repeat('f9',32),
  pg_catalog.date_trunc('second',pg_catalog.now()),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes'))->>'asset_state',
  'archived', 'device status polling reports asset archival truthfully');
reset role;
update public.sentinel_assets set archived_at=null where organization_id=:'maple' and id=:'host';
set role sentinel_enrollment_verifier;
select pg_temp.eq((public.sentinel_managed_enrollment_status_poll(:'maple',:'status_revoked_host',:'status_revoked_enrollment',
  '00000000-0000-0000-0000-00000000070b',
  'd01a6b8fe3d9088761ed27623da7d5eeb56115c33159874c2e01ccac44e890f0',repeat('fa',32),
  pg_catalog.date_trunc('second',pg_catalog.now()),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes'))->>'enrollment_state',
  'revoked', 'device status polling reports revocation truthfully');
select pg_temp.eq((public.sentinel_managed_enrollment_status_poll(:'maple',:'status_expired_host',
  :'status_expired_enrollment'::uuid,
  '00000000-0000-0000-0000-00000000070c',
  '1b0b18ccdb1fb94cd60df30fac0235e24d458596e890251a41ad647f901878f4',repeat('fb',32),
  pg_catalog.date_trunc('second',pg_catalog.now()),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes'))->>'enrollment_state',
  'expired', 'device status polling reports expiry truthfully');
reset role;
insert into public.sentinel_managed_enrollments
  (organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at)
  values (:'maple',:'dom',
    'd4f1018a006b5fd6dfc4c69a2aeea0ad30d678f4a0d7912918969358ac2dc44d',repeat('7',3968),
    :'ada',now()-interval '1 day',now()+interval '29 days')
  returning id as status_domain_enrollment \gset
set role sentinel_enrollment_verifier;
select pg_temp.eq((public.sentinel_managed_enrollment_status_poll(:'maple',:'dom',:'status_domain_enrollment',
  '00000000-0000-0000-0000-00000000070d',
  'd4f1018a006b5fd6dfc4c69a2aeea0ad30d678f4a0d7912918969358ac2dc44d',repeat('fc',32),
  pg_catalog.date_trunc('second',pg_catalog.now()),
  pg_catalog.date_trunc('second',pg_catalog.now())+interval '4 minutes'))->>'asset_state',
  'unsupported', 'device status polling reports an unsupported asset kind truthfully');
reset role;
delete from public.sentinel_managed_enrollments where id=:'status_domain_enrollment';
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'enrollment_state',
  'active', 'managed status reports the active enrollment');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'enrollment_id',
  :'managed_enrollment', 'managed status exposes the active enrollment withdrawal identifier');
select pg_temp.eq(((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'enrollment_expires_at')::timestamptz,
  :'managed_enrollment_expiry'::timestamptz,
  'managed status carries the exact active enrollment expiry');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'enrollment_expires_at'
    ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?([+-][0-9]{2}:[0-9]{2}|Z)$',
  true, 'managed status enrollment expiry uses RFC 3339 JSON text');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'invitation_state',
  'consumed', 'managed status reports the consumed invitation');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'invitation_id',
  null::text, 'a consumed invitation exposes no cancellation identifier');
select pg_temp.eq(public.sentinel_managed_withdraw_invitation(:'maple',:'host',:'managed_invitation'),
  false, 'a consumed enrollment invitation cannot be cancelled');
reset role;
select pg_temp.as_user('');

-- Invitation administration is protected evidence. The secret itself and its
-- digest remain outside audit detail; issuer/caller attribution uses
-- membership-row identifiers rather than auth user identifiers.
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_invitation' and outcome='issued'), 4,
  'every accepted enrollment invitation is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_invitation' and outcome='refused'), 3,
  'every refused enrollment invitation is audited');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='withdrawn'), 2,
  'every first enrollment-invitation withdrawal is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='already_withdrawn'), 1,
  'the enrollment-invitation cancellation retry is audited as already withdrawn');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='refused'), 3,
  'every refused enrollment-invitation cancellation is audited');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation'
    and detail->>'target_invitation_id'=:'cancel_invitation'),
  'refused>refused>withdrawn>already_withdrawn',
  'enrollment-invitation cancellation audit outcomes preserve exact order');
select pg_temp.eq((select string_agg(action||':'||outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple'
    and detail->>'target_invitation_id'=:'replaced_invitation'),
  'issue_invitation:issued>withdraw_invitation:withdrawn',
  'a replacement invitation audit preserves issuance before superseding withdrawal');
select pg_temp.eq((select detail->>'superseded_by_invitation_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'replaced_invitation'),
  (:'replacement_invitation_result')::jsonb->>'invitation',
  'the replacement withdrawal audit names the invitation that superseded it');
select pg_temp.eq((select detail->>'actor_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'replaced_invitation'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'adam'),
  'the replacement withdrawal audit attributes the replacing administrator by membership evidence');
select pg_temp.eq((select detail->>'issuer_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'replaced_invitation'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the replacement withdrawal audit attributes the original issuer by membership evidence');
select pg_temp.eq((select detail->>'evidence_invitation_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_invitation' and outcome='issued'
    and detail->>'target_invitation_id'=:'managed_invitation'), :'managed_invitation',
  'the enrollment-invitation issuance audit references its durable invitation');
select pg_temp.eq((select detail->>'evidence_issued_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_invitation' and outcome='issued'
    and detail->>'target_invitation_id'=:'managed_invitation'),
  (select created_at::text from public.sentinel_managed_invitations where id=:'managed_invitation'),
  'the enrollment-invitation issuance audit carries the exact issuance timestamp');
select pg_temp.eq((select detail->>'evidence_expires_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_invitation' and outcome='issued'
    and detail->>'target_invitation_id'=:'managed_invitation'),
  (select expires_at::text from public.sentinel_managed_invitations where id=:'managed_invitation'),
  'the enrollment-invitation issuance audit carries the exact expiry timestamp');
select pg_temp.eq((select detail->>'evidence_withdrawn_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='already_withdrawn'
    and detail->>'target_invitation_id'=:'cancel_invitation'),
  (select withdrawn_at::text from public.sentinel_managed_invitations where id=:'cancel_invitation'),
  'the enrollment-invitation retry audit preserves the first withdrawal timestamp');
select pg_temp.eq((select detail->>'actor_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'cancel_invitation'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the enrollment-invitation withdrawal audit attributes the caller by membership evidence');
select pg_temp.eq((select detail->>'issuer_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'cancel_invitation'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the enrollment-invitation withdrawal audit attributes the issuer by membership evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_invitation','withdraw_invitation')
    and (detail ? 'token' or detail ? 'token_digest')), 0,
  'enrollment-invitation audit detail never carries the secret or its digest');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_invitation','withdraw_invitation')
    and actor_role='tenant_member'), 2,
  'ordinary-member enrollment-invitation refusals name the tenant-member actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_invitation','withdraw_invitation')
    and actor_role='authenticated_caller'), 2,
  'foreign enrollment-invitation refusals name only the authenticated-caller actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_invitation','withdraw_invitation')
    and (detail::text like '%'||:'ada'||'%' or detail::text like '%'||:'adam'||'%')), 0,
  'enrollment-invitation audit detail never embeds admin auth user ids');
select pg_temp.eq((select detail ? 'evidence_withdrawn_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='refused'
    and detail->>'target_invitation_id'=:'managed_invitation'), false,
  'a consumed enrollment-invitation cancellation refusal does not invent withdrawal evidence');
update public.sentinel_managed_invitations
  set created_at=now()-interval '20 minutes', expires_at=now()-interval '10 minutes'
  where id=:'managed_invitation';
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  :'managed_token_digest',repeat('a',3968)), :'managed_enrollment'::uuid,
  'an exact enrollment retry reconciles even after invitation expiry');
update public.sentinel_assets set archived_at=now() where organization_id=:'maple' and id=:'host';
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  :'managed_token_digest',repeat('a',3968)), :'managed_enrollment'::uuid,
  'an exact enrollment retry reconciles even after asset archival');
update public.sentinel_assets set archived_at=null where organization_id=:'maple' and id=:'host';
update public.organization_members set role='member'
  where organization_id=:'maple' and user_id=:'ada';
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  :'managed_token_digest',repeat('a',3968)), :'managed_enrollment'::uuid,
  'an exact enrollment retry reconciles even after issuer offboarding');
update public.organization_members set role='owner'
  where organization_id=:'maple' and user_id=:'ada';
update public.organizations set deletion_requested_at=now() where id=:'maple';
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  :'managed_token_digest',repeat('a',3968)), :'managed_enrollment'::uuid,
  'an exact enrollment retry reconciles even after organization deletion begins');
update public.organizations set deletion_requested_at=null where id=:'maple';
select pg_temp.eq((select public_key_hex from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  repeat('a',3968), 'the enrollment stores only the public key');
select pg_temp.eq((select key_fingerprint from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  encode(extensions.digest(decode(repeat('a',3968),'hex'),'sha256'),'hex'),
  'the key fingerprint is bound to that public key');

-- Invitation consumption is protected machine evidence. It records the
-- verifier boundary and device-key fingerprint, never the invitation secret,
-- its digest, the public key or an auth user identifier.
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='consumed'), 1,
  'the first invitation consumption is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='already_consumed'), 5,
  'every exact invitation-consumption retry is audited as already consumed');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='refused'), 3,
  'every refused invitation consumption is audited');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation'
    and actor_role='sentinel_enrollment_verifier'), 9,
  'invitation-consumption audit rows name only the narrow verifier boundary');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation'
    and detail->>'target_invitation_id'=:'managed_invitation'),
  'refused>consumed>already_consumed>refused>already_consumed>already_consumed>already_consumed>already_consumed',
  'invitation-consumption audit outcomes preserve exact retry and refusal order');
select pg_temp.eq((select detail->>'target_enrollment_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='consumed'
    and detail->>'target_invitation_id'=:'managed_invitation'), :'managed_enrollment',
  'the invitation-consumption audit names its target enrollment');
select pg_temp.eq((select detail->>'evidence_enrollment_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='consumed'
    and detail->>'target_invitation_id'=:'managed_invitation'), :'managed_enrollment',
  'the invitation-consumption audit references its durable enrollment');
select pg_temp.eq((select detail->>'evidence_enrolled_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='consumed'
    and detail->>'target_invitation_id'=:'managed_invitation'),
  (select created_at::text from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  'the invitation-consumption audit carries the exact enrollment timestamp');
select pg_temp.eq((select detail->>'evidence_consumed_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='already_consumed'
    and detail->>'target_invitation_id'=:'managed_invitation' order by sequence limit 1),
  (select consumed_at::text from public.sentinel_managed_invitations where id=:'managed_invitation'),
  'the exact consumption retry preserves the first consumption timestamp');
select pg_temp.eq((select detail->>'evidence_expires_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='consumed'
    and detail->>'target_invitation_id'=:'managed_invitation'),
  (select expires_at::text from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  'the invitation-consumption audit carries the exact enrollment expiry');
select pg_temp.eq((select detail->>'provided_device_key_fingerprint'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='consumed'
    and detail->>'target_invitation_id'=:'managed_invitation'),
  encode(extensions.digest(decode(repeat('a',3968),'hex'),'sha256'),'hex'),
  'the invitation-consumption audit carries the device-key fingerprint');
select pg_temp.eq((select detail->>'issuer_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='consumed'
    and detail->>'target_invitation_id'=:'managed_invitation'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the invitation-consumption audit attributes the invitation issuer by membership evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation'
    and (detail ? 'token' or detail ? 'token_digest' or detail ? 'public_key_hex')), 0,
  'invitation-consumption audit detail never carries invitation secrets or public-key material');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation'
    and (detail::text like '%'||:'managed_token_digest'||'%' or detail::text like '%'||repeat('a',3968)||'%'
      or detail::text like '%'||:'ada'||'%')), 0,
  'invitation-consumption audit detail never embeds the secret digest, public key or auth user id');
select pg_temp.eq((select detail ? 'evidence_enrollment_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='refused'
    and detail->>'target_invitation_id'=:'managed_invitation' order by sequence limit 1), false,
  'a refused invitation consumption does not invent enrollment evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation' and outcome='refused'
    and detail->>'target_invitation_id'=:'cancel_invitation'), 1,
  'the cancelled invitation consumption refusal is audited');

select encode(extensions.digest(decode(repeat('a',3968),'hex'),'sha256'),'hex') as renewal_device_key_fingerprint \gset

-- Renewal proof facts arrive here only after the verifier has validated the
-- canonical signature. SQL still compares every fact, consumes replay identity
-- and extends the enrollment atomically.
select date_trunc('second',clock_timestamp()) as renewal_issued_at,
  date_trunc('second',clock_timestamp()) + interval '240 seconds' as renewal_expires_at \gset
select pg_temp.eq(public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000301',repeat('0',64),repeat('1',64),repeat('2',6746),
  :'renewal_issued_at'::timestamptz,:'renewal_expires_at'::timestamptz), null::jsonb,
  'a renewal for the wrong device key is refused');
select pg_temp.eq(public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000301',
  :'renewal_device_key_fingerprint',
  repeat('1',64),repeat('2',6746),:'renewal_issued_at'::timestamptz,:'renewal_issued_at'::timestamptz), null::jsonb,
  'a renewal proof without a positive lifetime is refused');
select date_trunc('second',clock_timestamp())+interval '60 seconds' as future_renewal_issued_at,
  date_trunc('second',clock_timestamp())+interval '120 seconds' as future_renewal_expires_at \gset
select pg_temp.eq(public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000302',
  :'renewal_device_key_fingerprint',
  repeat('a',64),repeat('b',6746),
  :'future_renewal_issued_at'::timestamptz,:'future_renewal_expires_at'::timestamptz), null::jsonb,
  'a renewal proof issued in the future is refused');
select public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000301',
  :'renewal_device_key_fingerprint',
  repeat('1',64),repeat('2',6746),:'renewal_issued_at'::timestamptz,:'renewal_expires_at'::timestamptz)
  as managed_renewal_result \gset
select pg_temp.eq((:'managed_renewal_result')::jsonb->>'renewal','00000000-0000-0000-0000-000000000301',
  'a current device-key renewal is admitted');
select pg_temp.eq((select expires_at>now()+interval '29 days' from public.sentinel_managed_enrollments
  where id=:'managed_enrollment'), true, 'renewal extends the enrollment lifetime');
select pg_temp.eq(public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000301',
  :'renewal_device_key_fingerprint',
  repeat('1',64),repeat('2',6746),:'renewal_issued_at'::timestamptz,:'renewal_expires_at'::timestamptz),
  (:'managed_renewal_result')::jsonb, 'an exact renewal retry returns the original outcome without extending twice');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_renewals
  where organization_id=:'maple' and enrollment_id=:'managed_enrollment'), 1,
  'the exact renewal retry stores one immutable fact');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_renewals
  where organization_id=:'maple' and enrollment_id=:'managed_enrollment'
    and renewed_through=(select expires_at from public.sentinel_managed_enrollments where id=:'managed_enrollment')), 1,
  'the renewal evidence and enrollment lifetime agree');
select pg_temp.eq(public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000301',
  :'renewal_device_key_fingerprint',
  repeat('3',64),repeat('2',6746),:'renewal_issued_at'::timestamptz,:'renewal_expires_at'::timestamptz), null::jsonb,
  'the same renewal identity cannot be reused with conflicting facts');

select date_trunc('second',clock_timestamp())+interval '40 days' as protected_renewal_expiry \gset
update public.sentinel_managed_enrollments set expires_at=:'protected_renewal_expiry'::timestamptz
  where id=:'managed_enrollment';
select public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000304',
  :'renewal_device_key_fingerprint',
  repeat('6',64),repeat('7',6746),:'renewal_issued_at'::timestamptz,:'renewal_expires_at'::timestamptz)
  as protected_renewal_result \gset
select pg_temp.eq(((:'protected_renewal_result')::jsonb->>'renewed_through')::timestamptz,
  :'protected_renewal_expiry'::timestamptz,
  'renewal never shortens a longer existing enrollment lifetime');
select pg_temp.eq((select expires_at from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  :'protected_renewal_expiry'::timestamptz,
  'the longer existing enrollment lifetime remains stored');

select date_trunc('second',clock_timestamp())-interval '600 seconds' as expired_renewal_issued_at,
  date_trunc('second',clock_timestamp())-interval '300 seconds' as expired_renewal_expires_at \gset
insert into public.sentinel_managed_enrollment_renewals
  (organization_id,asset_id,enrollment_id,id,renewal_digest,key_fingerprint,
   signature_hex,issued_at,proof_expires_at,renewed_through,recorded_at)
  values (:'maple',:'host',:'managed_enrollment','00000000-0000-0000-0000-000000000305',
    repeat('8',64),:'renewal_device_key_fingerprint',repeat('9',6746),
    :'expired_renewal_issued_at'::timestamptz,:'expired_renewal_expires_at'::timestamptz,
    now()+interval '30 days',now()-interval '300 seconds');
select public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000305',
  :'renewal_device_key_fingerprint',
  repeat('8',64),repeat('9',6746),
  :'expired_renewal_issued_at'::timestamptz,:'expired_renewal_expires_at'::timestamptz)
  as expired_renewal_result \gset
select pg_temp.eq((:'expired_renewal_result')::jsonb->>'renewal','00000000-0000-0000-0000-000000000305',
  'an exact renewal retry reconciles after proof expiry');
select pg_temp.eq(public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000306',
  :'renewal_device_key_fingerprint',
  repeat('a',64),repeat('b',6746),
  :'expired_renewal_issued_at'::timestamptz,:'expired_renewal_expires_at'::timestamptz), null::jsonb,
  'a never-admitted expired renewal proof is refused');

-- ── Administrator-authorized enrollment-key rotation ───────────────────────
-- SQL exercises shaped proof facts after verifier validation. The endpoint,
-- not PostgreSQL, checks both Ed25519 signatures over the canonical envelope.
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_invite_rotation(:'maple',:'host',:'managed_enrollment'),
  null::jsonb, 'an ordinary member cannot request a rotation invitation');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_invite_rotation(:'maple',:'host',:'managed_enrollment'),
  null::jsonb, 'a foreign caller cannot request a rotation invitation');
select pg_temp.as_user(:'ada');
with i as (select public.sentinel_managed_invite_rotation(:'maple',:'host',:'managed_enrollment') j)
select j->>'invitation' as rotation_invitation,
  encode(extensions.digest(convert_to(j->>'token','UTF8'),'sha256'),'hex') as rotation_token_digest
  from i \gset
reset role;
select pg_temp.as_user('');
select encode(extensions.digest(decode(repeat('a',3968),'hex'),'sha256'),'hex') as rotation_old_key_fingerprint,
  encode(extensions.digest(decode(repeat('b',3968),'hex'),'sha256'),'hex') as rotation_new_key_fingerprint,
  date_trunc('second',clock_timestamp()) as rotation_issued_at,
  date_trunc('second',clock_timestamp())+interval '240 seconds' as rotation_expires_at \gset
select pg_temp.eq(public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'rotation_invitation','00000000-0000-0000-0000-000000000501',
  :'rotation_old_key_fingerprint',:'rotation_new_key_fingerprint',repeat('a',3968),repeat('b',3968),
  repeat('1',64),repeat('0',64),repeat('2',6746),repeat('3',6746),
  :'rotation_issued_at'::timestamptz,:'rotation_expires_at'::timestamptz), null::jsonb,
  'the wrong rotation invitation secret is refused');
select pg_temp.eq(public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'rotation_invitation','00000000-0000-0000-0000-000000000501',
  repeat('0',64),:'rotation_new_key_fingerprint',repeat('a',3968),repeat('b',3968),
  repeat('1',64),:'rotation_token_digest',repeat('2',6746),repeat('3',6746),
  :'rotation_issued_at'::timestamptz,:'rotation_expires_at'::timestamptz), null::jsonb,
  'a rotation whose old key is not current is refused');
select pg_temp.eq(public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'rotation_invitation','00000000-0000-0000-0000-000000000501',
  :'rotation_old_key_fingerprint',:'rotation_new_key_fingerprint',repeat('a',3968),repeat('b',3968),
  repeat('1',64),:'rotation_token_digest',repeat('2',6746),repeat('3',6746),
  date_trunc('second',clock_timestamp())+interval '60 seconds',date_trunc('second',clock_timestamp())+interval '120 seconds'), null::jsonb,
  'a rotation proof issued in the future is refused');
select public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'rotation_invitation','00000000-0000-0000-0000-000000000501',
  :'rotation_old_key_fingerprint',:'rotation_new_key_fingerprint',repeat('a',3968),repeat('b',3968),
  repeat('1',64),:'rotation_token_digest',repeat('2',6746),repeat('3',6746),
  :'rotation_issued_at'::timestamptz,:'rotation_expires_at'::timestamptz)
  as managed_rotation_result \gset
select pg_temp.eq((:'managed_rotation_result')::jsonb->>'rotation','00000000-0000-0000-0000-000000000501',
  'an administrator-authorized current-key rotation is admitted');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_withdraw_rotation_invitation(:'maple',:'host',:'managed_enrollment',:'rotation_invitation'),
  false, 'a consumed rotation invitation cannot be cancelled');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select public_key_hex from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  repeat('b',3968), 'rotation atomically installs the new public key');
select pg_temp.eq(public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'rotation_invitation','00000000-0000-0000-0000-000000000501',
  :'rotation_old_key_fingerprint',:'rotation_new_key_fingerprint',repeat('a',3968),repeat('b',3968),
  repeat('1',64),:'rotation_token_digest',repeat('2',6746),repeat('3',6746),
  :'rotation_issued_at'::timestamptz,:'rotation_expires_at'::timestamptz),
  (:'managed_rotation_result')::jsonb,
  'an exact rotation retry reconciles without rotating twice');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_key_rotations
  where organization_id=:'maple' and enrollment_id=:'managed_enrollment'), 1,
  'the exact rotation retry stores one immutable fact');
select pg_temp.eq(public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'rotation_invitation','00000000-0000-0000-0000-000000000501',
  :'rotation_old_key_fingerprint',:'rotation_new_key_fingerprint',repeat('a',3968),repeat('b',3968),
  repeat('4',64),:'rotation_token_digest',repeat('2',6746),repeat('3',6746),
  :'rotation_issued_at'::timestamptz,:'rotation_expires_at'::timestamptz), null::jsonb,
  'the same rotation identity cannot be reused with conflicting facts');

set role authenticated;
select pg_temp.as_user(:'ada');
with i as (select public.sentinel_managed_invite_rotation(:'maple',:'host',:'managed_enrollment') j)
select j->>'invitation' as rotation_back_invitation,
  encode(extensions.digest(convert_to(j->>'token','UTF8'),'sha256'),'hex') as rotation_back_token_digest
  from i \gset
reset role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'rotation_back_invitation','00000000-0000-0000-0000-000000000502',
  :'rotation_new_key_fingerprint',:'rotation_old_key_fingerprint',repeat('b',3968),repeat('a',3968),
  repeat('5',64),:'rotation_back_token_digest',repeat('6',6746),repeat('7',6746),
  :'rotation_issued_at'::timestamptz,:'rotation_expires_at'::timestamptz), null::jsonb,
  'a retired enrollment key cannot be reintroduced');
select pg_temp.eq((select key_fingerprint from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  :'rotation_new_key_fingerprint', 'a refused rotation leaves the current key unchanged');

-- Explicit rotation-invitation cancellation is symmetric with enrollment
-- invitation cancellation: retry-safe, first-evidence preserving and authority
-- removing before any proof reaches SQL admission.
set role authenticated;
select pg_temp.as_user(:'ada');
with i as (select public.sentinel_managed_invite_rotation(:'maple',:'host',:'managed_enrollment') j)
select j->>'invitation' as cancel_rotation_invitation,
  encode(extensions.digest(convert_to(j->>'token','UTF8'),'sha256'),'hex') as cancel_rotation_token_digest
  from i \gset
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_withdraw_rotation_invitation(:'maple',:'host',:'managed_enrollment',:'cancel_rotation_invitation'),
  false, 'an ordinary member cannot cancel a rotation invitation');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_withdraw_rotation_invitation(:'maple',:'host',:'managed_enrollment',:'cancel_rotation_invitation'),
  false, 'a foreign caller cannot cancel a rotation invitation');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_withdraw_rotation_invitation(:'maple',:'host',:'managed_enrollment',:'cancel_rotation_invitation'),
  true, 'an administrator cancels an outstanding rotation invitation');
reset role;
select pg_temp.as_user('');
select withdrawn_at as cancel_rotation_first_withdrawn_at
  from public.sentinel_managed_rotation_invitations where id=:'cancel_rotation_invitation' \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_withdraw_rotation_invitation(:'maple',:'host',:'managed_enrollment',:'cancel_rotation_invitation'),
  true, 'rotation-invitation cancellation is retry-safe');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select withdrawn_at=:'cancel_rotation_first_withdrawn_at'::timestamptz
    and withdrawn_by=:'ada' from public.sentinel_managed_rotation_invitations
    where id=:'cancel_rotation_invitation'),
  true, 'rotation cancellation preserves the first withdrawal actor and timestamp');
select encode(extensions.digest(decode(repeat('c',3968),'hex'),'sha256'),'hex') as rotation_cancelled_key_fingerprint \gset
select pg_temp.eq(public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'cancel_rotation_invitation','00000000-0000-0000-0000-000000000505',
  :'rotation_new_key_fingerprint',:'rotation_cancelled_key_fingerprint',repeat('b',3968),repeat('c',3968),
  repeat('6',64),:'cancel_rotation_token_digest',repeat('7',6746),repeat('8',6746),
  :'rotation_issued_at'::timestamptz,:'rotation_expires_at'::timestamptz), null::jsonb,
  'a cancelled rotation invitation cannot admit a rotation');

-- Stateful freshness belongs to SQL, so exact already recorded evidence still
-- reconciles after its proof window while a never-admitted expired proof does
-- not gain admission.
select date_trunc('second',clock_timestamp())-interval '600 seconds' as expired_rotation_issued_at,
  date_trunc('second',clock_timestamp())-interval '300 seconds' as expired_rotation_expires_at \gset
insert into public.sentinel_managed_enrollment_key_rotations
  (organization_id,asset_id,enrollment_id,invitation_id,id,rotation_digest,
   token_digest,old_key_fingerprint,new_key_fingerprint,old_public_key_hex,
   new_public_key_hex,old_signature_hex,new_signature_hex,issued_at,
   proof_expires_at,rotated_at)
  values (:'maple',:'host',:'managed_enrollment',:'rotation_invitation',
    '00000000-0000-0000-0000-000000000503',repeat('8',64),:'rotation_token_digest',
    :'rotation_old_key_fingerprint',:'rotation_new_key_fingerprint',repeat('a',3968),repeat('b',3968),
    repeat('9',6746),repeat('a',6746),:'expired_rotation_issued_at'::timestamptz,
    :'expired_rotation_expires_at'::timestamptz,now()-interval '300 seconds');
select public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'rotation_invitation','00000000-0000-0000-0000-000000000503',
  :'rotation_old_key_fingerprint',:'rotation_new_key_fingerprint',repeat('a',3968),repeat('b',3968),
  repeat('8',64),:'rotation_token_digest',repeat('9',6746),repeat('a',6746),
  :'expired_rotation_issued_at'::timestamptz,:'expired_rotation_expires_at'::timestamptz)
  as expired_rotation_result \gset
select pg_temp.eq((:'expired_rotation_result')::jsonb->>'rotation','00000000-0000-0000-0000-000000000503',
  'an exact rotation retry reconciles after proof expiry');

set role authenticated;
select pg_temp.as_user(:'ada');
with i as (select public.sentinel_managed_invite_rotation(:'maple',:'host',:'managed_enrollment') j)
select j->>'invitation' as expired_rotation_invitation,
  encode(extensions.digest(convert_to(j->>'token','UTF8'),'sha256'),'hex') as expired_rotation_token_digest
  from i \gset
reset role;
select pg_temp.as_user('');
select encode(extensions.digest(decode(repeat('c',3968),'hex'),'sha256'),'hex') as rotation_unused_key_fingerprint \gset
select pg_temp.eq(public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'expired_rotation_invitation','00000000-0000-0000-0000-000000000504',
  :'rotation_new_key_fingerprint',:'rotation_unused_key_fingerprint',repeat('b',3968),repeat('c',3968),
  repeat('b',64),:'expired_rotation_token_digest',repeat('c',6746),repeat('d',6746),
  :'expired_rotation_issued_at'::timestamptz,:'expired_rotation_expires_at'::timestamptz), null::jsonb,
  'a never-admitted expired rotation proof is refused');

-- Rotation-invitation administration has the same protected-evidence boundary.
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_rotation_invitation' and outcome='issued'), 4,
  'every accepted rotation invitation is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_rotation_invitation' and outcome='refused'), 2,
  'every refused rotation invitation is audited');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='withdrawn'), 2,
  'every first rotation-invitation withdrawal is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='already_withdrawn'), 1,
  'the rotation-invitation cancellation retry is audited as already withdrawn');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='refused'), 3,
  'every refused rotation-invitation cancellation is audited');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation'
    and detail->>'target_invitation_id'=:'cancel_rotation_invitation'),
  'refused>refused>withdrawn>already_withdrawn',
  'rotation-invitation cancellation audit outcomes preserve exact order');
select pg_temp.eq((select string_agg(action||':'||outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple'
    and action in ('issue_rotation_invitation','withdraw_rotation_invitation')
    and detail->>'target_invitation_id'=:'rotation_back_invitation'),
  'issue_rotation_invitation:issued>withdraw_rotation_invitation:withdrawn',
  'a replacement rotation-invitation audit preserves issuance before superseding withdrawal');
select pg_temp.eq((select detail->>'superseded_by_invitation_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'rotation_back_invitation'), :'cancel_rotation_invitation',
  'the replacement rotation withdrawal audit names the invitation that superseded it');
select pg_temp.eq((select detail->>'target_enrollment_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_rotation_invitation' and outcome='issued'
    and detail->>'target_invitation_id'=:'rotation_invitation'), :'managed_enrollment',
  'the rotation-invitation issuance audit names its target enrollment');
select pg_temp.eq((select detail->>'evidence_issued_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_rotation_invitation' and outcome='issued'
    and detail->>'target_invitation_id'=:'rotation_invitation'),
  (select created_at::text from public.sentinel_managed_rotation_invitations where id=:'rotation_invitation'),
  'the rotation-invitation issuance audit carries the exact issuance timestamp');
select pg_temp.eq((select detail->>'evidence_withdrawn_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='already_withdrawn'
    and detail->>'target_invitation_id'=:'cancel_rotation_invitation'),
  (select withdrawn_at::text from public.sentinel_managed_rotation_invitations where id=:'cancel_rotation_invitation'),
  'the rotation-invitation retry audit preserves the first withdrawal timestamp');
select pg_temp.eq((select detail->>'actor_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'cancel_rotation_invitation'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the rotation-invitation withdrawal audit attributes the caller by membership evidence');
select pg_temp.eq((select detail->>'issuer_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'cancel_rotation_invitation'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the rotation-invitation withdrawal audit attributes the issuer by membership evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_rotation_invitation','withdraw_rotation_invitation')
    and (detail ? 'token' or detail ? 'token_digest')), 0,
  'rotation-invitation audit detail never carries the secret or its digest');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_rotation_invitation','withdraw_rotation_invitation')
    and actor_role='tenant_member'), 2,
  'ordinary-member rotation-invitation refusals name the tenant-member actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_rotation_invitation','withdraw_rotation_invitation')
    and actor_role='authenticated_caller'), 2,
  'foreign rotation-invitation refusals name only the authenticated-caller actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_rotation_invitation','withdraw_rotation_invitation')
    and detail::text like '%'||:'ada'||'%'), 0,
  'rotation-invitation audit detail never embeds admin auth user ids');
select pg_temp.eq((select detail ? 'evidence_withdrawn_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='refused'
    and detail->>'target_invitation_id'=:'rotation_invitation'), false,
  'a consumed rotation-invitation cancellation refusal does not invent withdrawal evidence');

-- ── Authenticated grant, exact plan and approval ────────────────────────────

set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'), null::uuid, 'a foreign caller cannot issue a grant');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'), null::uuid, 'an ordinary member cannot issue a grant');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'mia','host_firewall',1,now()+interval '1 hour'), null::uuid, 'a grant cannot name a non-admin actor');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','arbitrary_shell',1,now()+interval '1 hour'), null::uuid, 'an arbitrary operation cannot be granted');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','disk_encryption',1,now()+interval '1 hour'), null::uuid, 'a capability without an immutable policy definition cannot be granted');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',3,now()+interval '1 hour'), null::uuid, 'an undefined policy version cannot be granted');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '25 hours'), null::uuid, 'the provisional 24 hour grant ceiling is enforced');
select public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour') as managed_grant \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq((select granted_by from public.sentinel_managed_grants where id=:'managed_grant'),
  :'ada'::uuid, 'the grant issuer is the authenticated caller');
set role authenticated;
select pg_temp.as_user(:'ada');

create function pg_temp.managed_firewall_parameters(p_service integer,p_management integer)
returns text language sql immutable as $$
  select encode(convert_to(
    'DUTIVA-SENTINEL-HOST-FIREWALL-V1'||chr(10)||
    'loopback_service_drop'||chr(10)||
    'service_port='||p_service||chr(10)||
    'management_port='||p_management||chr(10),'UTF8'),'hex')
$$;
create function pg_temp.create_firewall_plan_with_text(
  p_org uuid,p_asset uuid,p_enrollment uuid,p_grant uuid,p_payload text,p_expires_at timestamptz
) returns uuid language plpgsql as $$
declare v_hex text;
begin
  v_hex := encode(convert_to(p_payload,'UTF8'),'hex');
  return public.sentinel_managed_create_plan(p_org,p_asset,p_enrollment,p_grant,v_hex,
    encode(extensions.digest(decode(v_hex,'hex'),'sha256'),'hex'),p_expires_at);
end $$;
with payloads as (
  select pg_temp.managed_firewall_parameters(41001,41002) managed,
    pg_temp.managed_firewall_parameters(41101,41102) nonce,
    pg_temp.managed_firewall_parameters(41201,41202) rotation,
    pg_temp.managed_firewall_parameters(41301,41302) withdrawn,
    pg_temp.managed_firewall_parameters(41401,41402) revoked
)
select managed as managed_parameters_hex,
  encode(extensions.digest(decode(managed,'hex'),'sha256'),'hex') as managed_parameters_digest,
  nonce as nonce_parameters_hex,
  encode(extensions.digest(decode(nonce,'hex'),'sha256'),'hex') as nonce_parameters_digest,
  rotation as rotation_parameters_hex,
  encode(extensions.digest(decode(rotation,'hex'),'sha256'),'hex') as rotation_parameters_digest,
  withdrawn as withdrawn_parameters_hex,
  encode(extensions.digest(decode(withdrawn,'hex'),'sha256'),'hex') as withdrawn_parameters_digest,
  revoked as revoked_parameters_hex,
  encode(extensions.digest(decode(revoked,'hex'),'sha256'),'hex') as revoked_parameters_digest
  from payloads \gset

select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  repeat('e',64),encode(extensions.digest(decode(repeat('e',64),'hex'),'sha256'),'hex'),now()+interval '20 minutes'),
  null::uuid, 'untyped opaque parameters are refused');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  '',encode(extensions.digest(decode('','hex'),'sha256'),'hex'),now()+interval '20 minutes'),
  null::uuid, 'empty parameters are refused');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  'ff',encode(extensions.digest(decode('ff','hex'),'sha256'),'hex'),now()+interval '20 minutes'),
  null::uuid, 'parameters that are not UTF-8 text are refused');
select pg_temp.eq(pg_temp.create_firewall_plan_with_text(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  E'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\nservice_port=41001\nmanagement_port=41002\nextra=true\n',
  now()+interval '20 minutes'), null::uuid, 'parameters cannot add extra fields');
select pg_temp.eq(pg_temp.create_firewall_plan_with_text(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  E'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\nmanagement_port=41002\nservice_port=41001\n',
  now()+interval '20 minutes'), null::uuid, 'parameters cannot reorder canonical fields');
select pg_temp.eq(pg_temp.create_firewall_plan_with_text(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  E'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\nservice_port=41001\nmanagement_port=41002',
  now()+interval '20 minutes'), null::uuid, 'parameters without their canonical trailing line ending are refused');
select pg_temp.eq(pg_temp.create_firewall_plan_with_text(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  E'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\nservice_port=41001\nmanagement_port=41001\n',
  now()+interval '20 minutes'), null::uuid, 'parameters cannot target the management port');
select pg_temp.eq(pg_temp.create_firewall_plan_with_text(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  E'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\nservice_port=041001\nmanagement_port=41002\n',
  now()+interval '20 minutes'), null::uuid, 'parameters cannot use noncanonical numeric spelling');
select pg_temp.eq(pg_temp.create_firewall_plan_with_text(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  E'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\nservice_port=65536\nmanagement_port=41002\n',
  now()+interval '20 minutes'), null::uuid, 'parameters cannot use an out-of-range service port');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  repeat('e',64),'not-a-digest',now()+interval '20 minutes'), null::uuid, 'a malformed parameters digest is refused');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  'zz',:'managed_parameters_digest',now()+interval '20 minutes'), null::uuid, 'malformed parameters bytes are refused');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'managed_parameters_hex',repeat('f',64),now()+interval '20 minutes'), null::uuid, 'parameters bytes must hash to their exact digest');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  repeat('a',65538),repeat('f',64),now()+interval '20 minutes'), null::uuid, 'oversized parameters bytes are refused before storage');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'managed_parameters_hex',:'managed_parameters_digest',now()+interval '2 hours'), null::uuid, 'a plan cannot outlive its grant');
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'managed_parameters_hex',:'managed_parameters_digest',now()+interval '20 minutes'), null::uuid, 'another admin cannot create a plan in the grantee''s name');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'managed_parameters_hex',:'managed_parameters_digest',now()+interval '20 minutes'), null::uuid, 'a foreign caller cannot create a managed plan');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'managed_parameters_hex',:'managed_parameters_digest',now()+interval '20 minutes'), null::uuid, 'an ordinary member cannot create a managed plan');
select pg_temp.as_user(:'ada');
select now()+interval '20 minutes' as managed_plan_expiry \gset
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'managed_parameters_hex',:'managed_parameters_digest',:'managed_plan_expiry'::timestamptz) as managed_plan \gset
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'managed_parameters_hex',:'managed_parameters_digest',:'managed_plan_expiry'::timestamptz), :'managed_plan'::uuid,
  'an exact managed plan creation retry reconciles the same plan');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'managed_parameters_hex',:'managed_parameters_digest',
  (:'managed_plan_expiry'::timestamptz)+interval '1 millisecond') as managed_plan_later_expiry \gset
select pg_temp.eq((:'managed_plan_later_expiry'::uuid is not null), true,
  'a different plan expiry remains a distinct lifecycle operation');
select pg_temp.eq((:'managed_plan_later_expiry'::uuid <> :'managed_plan'::uuid), true,
  'a different plan expiry is not collapsed into the exact retry row');
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_plans
  where organization_id=:'maple' and grant_id=:'managed_grant'
    and parameters_digest=:'managed_parameters_digest' and expires_at=:'managed_plan_expiry'::timestamptz), 1,
  'an exact managed plan creation retry does not duplicate the plan');
select pg_temp.eq((select actor_id from public.sentinel_managed_plans where id=:'managed_plan'),
  :'ada'::uuid, 'the plan actor is derived from the grant');
select pg_temp.eq((select capability from public.sentinel_managed_plans where id=:'managed_plan'),
  'host_firewall'::text, 'the plan capability is derived from the grant');
select pg_temp.eq((select pg_catalog.encode(parameters,'hex') from public.sentinel_managed_plans where id=:'managed_plan'),
  :'managed_parameters_hex', 'the plan stores the exact approved parameter bytes');
select pg_temp.eq((select parameters_digest from public.sentinel_managed_plans where id=:'managed_plan'),
  :'managed_parameters_digest', 'the stored parameter bytes remain bound to their digest');
reset role;
create function pg_temp.assert_managed_plan_digest_binding(
  p_org uuid,p_asset uuid,p_enrollment uuid,p_grant uuid,p_actor uuid,p_parameters_hex text
) returns void language plpgsql as $$
begin
  begin
    insert into public.sentinel_managed_plans
      (organization_id,asset_id,enrollment_id,grant_id,actor_id,capability,
        policy_version,parameters_digest,parameters,expires_at)
    values (p_org,p_asset,p_enrollment,p_grant,p_actor,'host_firewall',1,
      repeat('f',64),pg_catalog.decode(p_parameters_hex,'hex'),now()+interval '20 minutes');
  exception when check_violation then
    raise notice 'ok the managed-plan table rejects digest/payload mismatch';
    return;
  end;
  raise exception 'FAIL managed-plan table accepted digest/payload mismatch';
end $$;
select pg_temp.assert_managed_plan_digest_binding(:'maple',:'host',:'managed_enrollment',:'managed_grant',:'ada',:'managed_parameters_hex');

create function pg_temp.assert_managed_plan_typed(
  p_org uuid,p_asset uuid,p_enrollment uuid,p_grant uuid,p_actor uuid
) returns void language plpgsql as $$
declare v_digest text;
begin
  v_digest := encode(extensions.digest(decode(repeat('e',64),'hex'),'sha256'),'hex');
  begin
    insert into public.sentinel_managed_plans
      (organization_id,asset_id,enrollment_id,grant_id,actor_id,capability,
        policy_version,parameters_digest,parameters,expires_at)
    values (p_org,p_asset,p_enrollment,p_grant,p_actor,'host_firewall',1,
      v_digest,pg_catalog.decode(repeat('e',64),'hex'),now()+interval '20 minutes');
  exception when others then
    raise notice 'ok the managed-plan table rejects untyped parameters';
    return;
  end;
  raise exception 'FAIL managed-plan table accepted untyped parameters';
end $$;
select pg_temp.assert_managed_plan_typed(:'maple',:'host',:'managed_enrollment',:'managed_grant',:'ada');

set role authenticated;
select pg_temp.as_user(:'ada');

select pg_temp.eq(public.sentinel_managed_approve_plan(:'maple',:'managed_plan',repeat('f',64),
  now()+interval '10 minutes'), null::uuid, 'approval of the wrong parameter digest is refused');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_approve_plan(:'maple',:'managed_plan',:'managed_parameters_digest',
  now()+interval '10 minutes'), null::uuid, 'an ordinary member cannot approve a managed plan');
select pg_temp.as_user(:'adam');
select now()+interval '10 minutes' as managed_approval_expiry \gset
select public.sentinel_managed_approve_plan(:'maple',:'managed_plan',:'managed_parameters_digest',
  :'managed_approval_expiry'::timestamptz) as managed_approval \gset
select pg_temp.eq(public.sentinel_managed_approve_plan(:'maple',:'managed_plan',:'managed_parameters_digest',
  :'managed_approval_expiry'::timestamptz), :'managed_approval'::uuid,
  'an exact approval retry reconciles the same approval');
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq((select approved_by from public.sentinel_managed_approvals where id=:'managed_approval'),
  :'adam'::uuid, 'the approver is the authenticated caller');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_approve_plan(:'maple',:'managed_plan',:'managed_parameters_digest',
  now()+interval '10 minutes'), null::uuid, 'a plan cannot carry a second approval');

-- A reservation is review evidence only. It is deliberately not execution
-- permission, but revocation and withdrawal must still supersede it.
reset role;
select pg_temp.as_user('');
-- Release-signer fixtures are public synthetic keys only. The first is the
-- protocol contract's public fixture key; no private key or production signer
-- is stored here. Registry rows are provisioned as migration/database-owner
-- fixture state because the production custody/provisioning endpoint remains
-- an unresolved operational gate.
reset role;
insert into public.sentinel_managed_signer_keys
  (organization_id,key_id,public_key_hex,key_fingerprint)
values (:'maple','fixture-release-signer',
  'ed4928c628d1c2c6eae90338905995612959273a5c63f93636c14614ac8737d1553cf52b482de59d66010ef924e8a5cb3fb988e0576dae45d1122797a1df17ce870a3e468e59f38024213bcaf7ef8bbcee260440c32852c748b35b60d3c4e20725309e897679c32cc6468f4cb0fcbcff137f5a2fd43fa40ce3b09381608827d6c5b6d65bd458c141166b75438b585668aa99550d9cf17f67770973ce7da1aba90bda4d1ab98d3c86aa250910d79a3a1a7557d10578386bf1a37879a4ad476928c9002240972328f1a978c587e754fa9225c27ad96752f1129c04c59cd12c650263b29b2541678eab1701ce43bd06b4786f4799ec9867f75ba426bbad5635efd00157113937b0c697bd08dd61920a2fcbf6b4f5b28ff8eef5f37068d70a8c2959c6634765129f81cb8cd64c550e5efdce8a1bbdee30163fd6cd6942a831f6e7121f9cddebc90099829fca8d1e08fb575461f6c9c0bd3791a0755317e0dba5e4e6cbaf3fb14883438ede6a93a979778ec5c2d25a1de8e5c253e61c0355a7fd71e7b815482d3e90af69b93f00895e7e3350b710d8cef9bb4a949a4bee60f49d1ed07dfddacf38941c277eee35cdb54ac1e8a5bbc16ff1373f20f35abe1b992040c55d5088685004b03efa6d4f3191256b003a3c87a535c22ffa24101a7ac67f310c39b6751013840dd3a11d436e0447df027281c2dc8d448cca588bfbe013c9c72b154dc75b91021a75621d4b5d0e6e3383bd12cfe05588fa59be2686189ad1f38f5bdaa56957152d050e6e6b588f346598210ef8b7795a98c223e2fbd584ccaad177bc6b68584f1375650f23fa6e57df1d84d75022fae53aa545f31cad1e9e9e91e9135935e2a2c3047e2e9ea1a7b82f3ef63fd7e5f73b53ee01a8f249a426f28f8a8300a45adb74b66bdec601a6bd855160b2bb39132492a13156144fab6b994c732ae3786225eb0842308d678a28e04957936d9d126d7aedb2e8da386aed64da6c83a6637800b424bf64b12a00ec50c2fcd11e9117ccb92eb40a222fb53c7eebe0091d818089906bd4a5ef77c3e2cb9b313d2ec6dff833405e68d86460e9e9dd22fcc9b69d0acc028e2d2b7d35c3c3c1a386e38b1b306f885df2ffaa1626bf17a03effe445331f1efdc86fc1479d0ba9ac82a5ef570d92fbb8b609178cce96447689b46f770a3eaf970392968d8fbe0eabd1b1519862c7761413a27ef22e8e8b62371278ba3692c8f50a70383c9fc9d7935c9f5741155d9c10b2c99e05aa2a49cf044c6f95ec4763be0a47a2a8a5c73301184c8cc6001609c3dc769c55854801b1d0dd9d82db49a18b15cdf60c639e6854de7136e6814c89946042c533c991e55012fe769eb2ce44c2421302dd2427d2fbfc54f6084314b7be697778b4588f74442051cd5222924b0fefcdc68592d479b3dc82990824edaa15d3e8fc4523a24dc92bfcb6e5491ef1a24f8d11ca2e3daf8169cf8659552745172f0cf7260ae2a8e2973ed5941b57252adee91eb1037beb811ecea6c76e3d14f265590aec9b66f4b7e0e23f5fe70dbbb56a6b4b0a32c2e3a5d73bd0d9b9e11d86a3f55d7f96f1ee994d27f7dac4ae0cb818e03160c342357b580d94f26bcdacedf863076ee5b4d5b1ac6c070c3d79b4e8e551a66b23463c8816d46de045a73de38fd4c74e10308b16e8208749a6e9af4e76b7d13c853eacc39d61a3fd58ee65fa9a839bbb645805f71def0a2e4f141701ba6a7b47f4125a0e23306e35a5b6e04327ec5676a0595a9c5ba659701f65877151c5571bc0d32ff487fc4ed8cbfc8e06d6951224d4b754582a370af862dc3cb53239819c703696f66f64e8ae449c385b54c6bb51775ebb8f2b63933d66c071cc688417989aa58067cde96fdd6f7440d02730f5e935492f6f55588eebcf33d37b93f15dd38ec558c557bf2ca60d610e4d8d89be04e01e85c2d2ba070d44713cdd87a6eefec5fd94b2ec0eb935b9bc1bd54090af147570e86de86fa739c585edc2ff470ff371bbcdd6897e037d33abadb4e85ef17079c0a920bd925e7375713afd0bddb8aabca985c7da565e7ab1c9841a59f0c6830f4a42fbc9108b75ea020fbb68a28fa5c77ea3e4d54df9274db988f0be05fdbc3a630617212c5eff124b72e6dd5fe5a4cca86ef46fd517ab353ca770a063eb5b8d02422d34793b2cdd357aed90b05b3db271ae8aa2b65e2101fb944e93aa8342fa7f919f626c0cc5a98889cf314741530295a550544203aaa8e54aec176d7413b425d770d1f399e8bfda13cd6cdc57c83c005a92fb9756ede91477373ed56ba6ac5b0e6a9cf2024d8fc38dc64d4cbb2271b46abb2e7d509a9e8e5d88addcfcfa97d343a6eaea0b6156b628bbeddb43cc4c1858f06ff80932a41fe3b5af3794ccfb2c4dcb686ed32677c0e955dfa2561b88169e80cf57cd4def3860d3b3785e3c3ff3ad7af23d7f91f1a29e32fde1d670bca31d781a8c0f508ad94e8ee20307b13019986f9490bfa36cec808668f08a31b3ca58e6d940ef3d0c63cba9ee5abd935e14cfc12676f4b06f4298bdc3b366cb7e873499625f59cf7ea332a218f374a578c7403a44e3b36eee97ecfdb9d28c1a8b4d378fd229bb5f023efc86a68942df4f8ef32a55056faf99ae7f326f2b5fab77f745efaf5fe8cd4718c81d5e0791c1238899073b6b849a9697d3e3b7032a026376003a1761fe8d845be836e3eac126b558cd99a12d2d74807defc331499bc925d0d13050937b8bbf10e3985306078389e4079a48135542b8f11a3a85fda399e181b6d8e606381f72f91476f5e3abb09ef531',
  encode(extensions.digest(decode(
    'ed4928c628d1c2c6eae90338905995612959273a5c63f93636c14614ac8737d1553cf52b482de59d66010ef924e8a5cb3fb988e0576dae45d1122797a1df17ce870a3e468e59f38024213bcaf7ef8bbcee260440c32852c748b35b60d3c4e20725309e897679c32cc6468f4cb0fcbcff137f5a2fd43fa40ce3b09381608827d6c5b6d65bd458c141166b75438b585668aa99550d9cf17f67770973ce7da1aba90bda4d1ab98d3c86aa250910d79a3a1a7557d10578386bf1a37879a4ad476928c9002240972328f1a978c587e754fa9225c27ad96752f1129c04c59cd12c650263b29b2541678eab1701ce43bd06b4786f4799ec9867f75ba426bbad5635efd00157113937b0c697bd08dd61920a2fcbf6b4f5b28ff8eef5f37068d70a8c2959c6634765129f81cb8cd64c550e5efdce8a1bbdee30163fd6cd6942a831f6e7121f9cddebc90099829fca8d1e08fb575461f6c9c0bd3791a0755317e0dba5e4e6cbaf3fb14883438ede6a93a979778ec5c2d25a1de8e5c253e61c0355a7fd71e7b815482d3e90af69b93f00895e7e3350b710d8cef9bb4a949a4bee60f49d1ed07dfddacf38941c277eee35cdb54ac1e8a5bbc16ff1373f20f35abe1b992040c55d5088685004b03efa6d4f3191256b003a3c87a535c22ffa24101a7ac67f310c39b6751013840dd3a11d436e0447df027281c2dc8d448cca588bfbe013c9c72b154dc75b91021a75621d4b5d0e6e3383bd12cfe05588fa59be2686189ad1f38f5bdaa56957152d050e6e6b588f346598210ef8b7795a98c223e2fbd584ccaad177bc6b68584f1375650f23fa6e57df1d84d75022fae53aa545f31cad1e9e9e91e9135935e2a2c3047e2e9ea1a7b82f3ef63fd7e5f73b53ee01a8f249a426f28f8a8300a45adb74b66bdec601a6bd855160b2bb39132492a13156144fab6b994c732ae3786225eb0842308d678a28e04957936d9d126d7aedb2e8da386aed64da6c83a6637800b424bf64b12a00ec50c2fcd11e9117ccb92eb40a222fb53c7eebe0091d818089906bd4a5ef77c3e2cb9b313d2ec6dff833405e68d86460e9e9dd22fcc9b69d0acc028e2d2b7d35c3c3c1a386e38b1b306f885df2ffaa1626bf17a03effe445331f1efdc86fc1479d0ba9ac82a5ef570d92fbb8b609178cce96447689b46f770a3eaf970392968d8fbe0eabd1b1519862c7761413a27ef22e8e8b62371278ba3692c8f50a70383c9fc9d7935c9f5741155d9c10b2c99e05aa2a49cf044c6f95ec4763be0a47a2a8a5c73301184c8cc6001609c3dc769c55854801b1d0dd9d82db49a18b15cdf60c639e6854de7136e6814c89946042c533c991e55012fe769eb2ce44c2421302dd2427d2fbfc54f6084314b7be697778b4588f74442051cd5222924b0fefcdc68592d479b3dc82990824edaa15d3e8fc4523a24dc92bfcb6e5491ef1a24f8d11ca2e3daf8169cf8659552745172f0cf7260ae2a8e2973ed5941b57252adee91eb1037beb811ecea6c76e3d14f265590aec9b66f4b7e0e23f5fe70dbbb56a6b4b0a32c2e3a5d73bd0d9b9e11d86a3f55d7f96f1ee994d27f7dac4ae0cb818e03160c342357b580d94f26bcdacedf863076ee5b4d5b1ac6c070c3d79b4e8e551a66b23463c8816d46de045a73de38fd4c74e10308b16e8208749a6e9af4e76b7d13c853eacc39d61a3fd58ee65fa9a839bbb645805f71def0a2e4f141701ba6a7b47f4125a0e23306e35a5b6e04327ec5676a0595a9c5ba659701f65877151c5571bc0d32ff487fc4ed8cbfc8e06d6951224d4b754582a370af862dc3cb53239819c703696f66f64e8ae449c385b54c6bb51775ebb8f2b63933d66c071cc688417989aa58067cde96fdd6f7440d02730f5e935492f6f55588eebcf33d37b93f15dd38ec558c557bf2ca60d610e4d8d89be04e01e85c2d2ba070d44713cdd87a6eefec5fd94b2ec0eb935b9bc1bd54090af147570e86de86fa739c585edc2ff470ff371bbcdd6897e037d33abadb4e85ef17079c0a920bd925e7375713afd0bddb8aabca985c7da565e7ab1c9841a59f0c6830f4a42fbc9108b75ea020fbb68a28fa5c77ea3e4d54df9274db988f0be05fdbc3a630617212c5eff124b72e6dd5fe5a4cca86ef46fd517ab353ca770a063eb5b8d02422d34793b2cdd357aed90b05b3db271ae8aa2b65e2101fb944e93aa8342fa7f919f626c0cc5a98889cf314741530295a550544203aaa8e54aec176d7413b425d770d1f399e8bfda13cd6cdc57c83c005a92fb9756ede91477373ed56ba6ac5b0e6a9cf2024d8fc38dc64d4cbb2271b46abb2e7d509a9e8e5d88addcfcfa97d343a6eaea0b6156b628bbeddb43cc4c1858f06ff80932a41fe3b5af3794ccfb2c4dcb686ed32677c0e955dfa2561b88169e80cf57cd4def3860d3b3785e3c3ff3ad7af23d7f91f1a29e32fde1d670bca31d781a8c0f508ad94e8ee20307b13019986f9490bfa36cec808668f08a31b3ca58e6d940ef3d0c63cba9ee5abd935e14cfc12676f4b06f4298bdc3b366cb7e873499625f59cf7ea332a218f374a578c7403a44e3b36eee97ecfdb9d28c1a8b4d378fd229bb5f023efc86a68942df4f8ef32a55056faf99ae7f326f2b5fab77f745efaf5fe8cd4718c81d5e0791c1238899073b6b849a9697d3e3b7032a026376003a1761fe8d845be836e3eac126b558cd99a12d2d74807defc331499bc925d0d13050937b8bbf10e3985306078389e4079a48135542b8f11a3a85fda399e181b6d8e606381f72f91476f5e3abb09ef531','hex'),'sha256'),'hex'));
insert into public.sentinel_managed_signer_keys
  (organization_id,key_id,public_key_hex,key_fingerprint)
values (:'maple','rotation-successor',repeat('01',1984),
  encode(extensions.digest(decode(repeat('01',1984),'hex'),'sha256'),'hex'));
insert into public.sentinel_managed_signer_keys
  (organization_id,key_id,public_key_hex,key_fingerprint)
values (:'maple','retired-signer',repeat('02',1984),
  encode(extensions.digest(decode(repeat('02',1984),'hex'),'sha256'),'hex'));
update public.sentinel_managed_signer_keys set revoked_at=now()
  where organization_id=:'maple' and key_id='retired-signer';
select key_fingerprint as managed_signer_key_fingerprint
  from public.sentinel_managed_signer_keys
  where organization_id=:'maple' and key_id='fixture-release-signer' \gset
select key_fingerprint as successor_signer_key_fingerprint
  from public.sentinel_managed_signer_keys
  where organization_id=:'maple' and key_id='rotation-successor' \gset
select key_fingerprint as retired_signer_key_fingerprint
  from public.sentinel_managed_signer_keys
  where organization_id=:'maple' and key_id='retired-signer' \gset
select pg_temp.eq(pg_temp.refused($q$insert into public.sentinel_managed_signer_keys
  (organization_id,key_id,public_key_hex,key_fingerprint)
values (gen_random_uuid(),'bad-binding',repeat('03',1984),repeat('0',64))$q$,'23514'),
  'refused', 'a signer fingerprint must be bound to its public key');
select pg_temp.eq(pg_temp.refused($q$insert into public.sentinel_managed_signer_keys
  (organization_id,key_id,public_key_hex,key_fingerprint)
values (gen_random_uuid(),'duplicate-anchor','ed4928c628d1c2c6eae90338905995612959273a5c63f93636c14614ac8737d1553cf52b482de59d66010ef924e8a5cb3fb988e0576dae45d1122797a1df17ce870a3e468e59f38024213bcaf7ef8bbcee260440c32852c748b35b60d3c4e20725309e897679c32cc6468f4cb0fcbcff137f5a2fd43fa40ce3b09381608827d6c5b6d65bd458c141166b75438b585668aa99550d9cf17f67770973ce7da1aba90bda4d1ab98d3c86aa250910d79a3a1a7557d10578386bf1a37879a4ad476928c9002240972328f1a978c587e754fa9225c27ad96752f1129c04c59cd12c650263b29b2541678eab1701ce43bd06b4786f4799ec9867f75ba426bbad5635efd00157113937b0c697bd08dd61920a2fcbf6b4f5b28ff8eef5f37068d70a8c2959c6634765129f81cb8cd64c550e5efdce8a1bbdee30163fd6cd6942a831f6e7121f9cddebc90099829fca8d1e08fb575461f6c9c0bd3791a0755317e0dba5e4e6cbaf3fb14883438ede6a93a979778ec5c2d25a1de8e5c253e61c0355a7fd71e7b815482d3e90af69b93f00895e7e3350b710d8cef9bb4a949a4bee60f49d1ed07dfddacf38941c277eee35cdb54ac1e8a5bbc16ff1373f20f35abe1b992040c55d5088685004b03efa6d4f3191256b003a3c87a535c22ffa24101a7ac67f310c39b6751013840dd3a11d436e0447df027281c2dc8d448cca588bfbe013c9c72b154dc75b91021a75621d4b5d0e6e3383bd12cfe05588fa59be2686189ad1f38f5bdaa56957152d050e6e6b588f346598210ef8b7795a98c223e2fbd584ccaad177bc6b68584f1375650f23fa6e57df1d84d75022fae53aa545f31cad1e9e9e91e9135935e2a2c3047e2e9ea1a7b82f3ef63fd7e5f73b53ee01a8f249a426f28f8a8300a45adb74b66bdec601a6bd855160b2bb39132492a13156144fab6b994c732ae3786225eb0842308d678a28e04957936d9d126d7aedb2e8da386aed64da6c83a6637800b424bf64b12a00ec50c2fcd11e9117ccb92eb40a222fb53c7eebe0091d818089906bd4a5ef77c3e2cb9b313d2ec6dff833405e68d86460e9e9dd22fcc9b69d0acc028e2d2b7d35c3c3c1a386e38b1b306f885df2ffaa1626bf17a03effe445331f1efdc86fc1479d0ba9ac82a5ef570d92fbb8b609178cce96447689b46f770a3eaf970392968d8fbe0eabd1b1519862c7761413a27ef22e8e8b62371278ba3692c8f50a70383c9fc9d7935c9f5741155d9c10b2c99e05aa2a49cf044c6f95ec4763be0a47a2a8a5c73301184c8cc6001609c3dc769c55854801b1d0dd9d82db49a18b15cdf60c639e6854de7136e6814c89946042c533c991e55012fe769eb2ce44c2421302dd2427d2fbfc54f6084314b7be697778b4588f74442051cd5222924b0fefcdc68592d479b3dc82990824edaa15d3e8fc4523a24dc92bfcb6e5491ef1a24f8d11ca2e3daf8169cf8659552745172f0cf7260ae2a8e2973ed5941b57252adee91eb1037beb811ecea6c76e3d14f265590aec9b66f4b7e0e23f5fe70dbbb56a6b4b0a32c2e3a5d73bd0d9b9e11d86a3f55d7f96f1ee994d27f7dac4ae0cb818e03160c342357b580d94f26bcdacedf863076ee5b4d5b1ac6c070c3d79b4e8e551a66b23463c8816d46de045a73de38fd4c74e10308b16e8208749a6e9af4e76b7d13c853eacc39d61a3fd58ee65fa9a839bbb645805f71def0a2e4f141701ba6a7b47f4125a0e23306e35a5b6e04327ec5676a0595a9c5ba659701f65877151c5571bc0d32ff487fc4ed8cbfc8e06d6951224d4b754582a370af862dc3cb53239819c703696f66f64e8ae449c385b54c6bb51775ebb8f2b63933d66c071cc688417989aa58067cde96fdd6f7440d02730f5e935492f6f55588eebcf33d37b93f15dd38ec558c557bf2ca60d610e4d8d89be04e01e85c2d2ba070d44713cdd87a6eefec5fd94b2ec0eb935b9bc1bd54090af147570e86de86fa739c585edc2ff470ff371bbcdd6897e037d33abadb4e85ef17079c0a920bd925e7375713afd0bddb8aabca985c7da565e7ab1c9841a59f0c6830f4a42fbc9108b75ea020fbb68a28fa5c77ea3e4d54df9274db988f0be05fdbc3a630617212c5eff124b72e6dd5fe5a4cca86ef46fd517ab353ca770a063eb5b8d02422d34793b2cdd357aed90b05b3db271ae8aa2b65e2101fb944e93aa8342fa7f919f626c0cc5a98889cf314741530295a550544203aaa8e54aec176d7413b425d770d1f399e8bfda13cd6cdc57c83c005a92fb9756ede91477373ed56ba6ac5b0e6a9cf2024d8fc38dc64d4cbb2271b46abb2e7d509a9e8e5d88addcfcfa97d343a6eaea0b6156b628bbeddb43cc4c1858f06ff80932a41fe3b5af3794ccfb2c4dcb686ed32677c0e955dfa2561b88169e80cf57cd4def3860d3b3785e3c3ff3ad7af23d7f91f1a29e32fde1d670bca31d781a8c0f508ad94e8ee20307b13019986f9490bfa36cec808668f08a31b3ca58e6d940ef3d0c63cba9ee5abd935e14cfc12676f4b06f4298bdc3b366cb7e873499625f59cf7ea332a218f374a578c7403a44e3b36eee97ecfdb9d28c1a8b4d378fd229bb5f023efc86a68942df4f8ef32a55056faf99ae7f326f2b5fab77f745efaf5fe8cd4718c81d5e0791c1238899073b6b849a9697d3e3b7032a026376003a1761fe8d845be836e3eac126b558cd99a12d2d74807defc331499bc925d0d13050937b8bbf10e3985306078389e4079a48135542b8f11a3a85fda399e181b6d8e606381f72f91476f5e3abb09ef531','b0e05eb5c13100b301ac4555efc315e08506ea9058fd576b3ef2495638fac501')$q$,'23505'),
  'refused', 'one signer key cannot be reused under another identity');
set role sentinel_command_verifier;
select pg_temp.eq((select key_fingerprint from public.sentinel_managed_signer_key(:'maple','fixture-release-signer')),
  :'managed_signer_key_fingerprint', 'the verifier lookup returns the exact active public signer');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_signer_key(:'maple','retired-signer')),
  0, 'the verifier lookup hides a revoked signer');
select pg_temp.eq(pg_temp.refused('select public_key_hex from public.sentinel_managed_signer_keys limit 1','42501'),
  'refused', 'the verifier principal cannot scan the signer registry');
reset role;

select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'managed_plan',gen_random_uuid(),
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'managed_approval',
  'host_firewall',1,:'managed_parameters_digest','fixture-release-signer',repeat('1',64),repeat('2',64),repeat('3',6746),
  :'managed_signer_key_fingerprint',
  pg_catalog.date_trunc('second',now()),pg_catalog.date_trunc('second',now())+interval '5 minutes'), null::uuid,
  'an approved plan without its review reservation cannot admit a command');
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'managed_plan',:'ada',:'managed_parameters_digest'),
  'reserved_for_review', 'an exact approved plan can be reserved once for review');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'managed_plan',:'ada',:'managed_parameters_digest'),
  'already_reserved', 'the same plan is not reserved twice');

-- The administrator's review read model is exact, bounded and tenant-scoped.
-- It is a raw evidence snapshot for review surfaces, not permission to execute.
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.managed_firewall_parameters(41901,41902) as review_parameters_hex,
  encode(extensions.digest(decode(pg_temp.managed_firewall_parameters(41901,41902),'hex'),'sha256'),'hex')
    as review_parameters_digest \gset
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'review_parameters_hex',:'review_parameters_digest',now()+interval '19 minutes') as review_pending_plan \gset
select pg_temp.eq(:'review_pending_plan'::uuid is not null,true,
  'a distinct managed-plan fixture exists for review reads');
reset role;
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'maple','host','198.51.100.217',:'ada') returning id as review_revoked_host \gset
insert into public.sentinel_managed_enrollments
  (id,organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at)
  values ('00000000-0000-0000-0000-00000000f101',:'maple',:'review_revoked_host',
    encode(extensions.digest(decode(repeat('7',3968),'hex'),'sha256'),'hex'),repeat('7',3968),
    :'ada',now()-interval '1 hour',now()+interval '1 hour');
insert into public.sentinel_managed_enrollment_revocations
  (organization_id,asset_id,enrollment_id,revoked_by,created_at)
  values (:'maple',:'review_revoked_host','00000000-0000-0000-0000-00000000f101',
    :'ada',now()-interval '30 minutes');
insert into public.sentinel_managed_grants
  (id,organization_id,asset_id,enrollment_id,actor_id,granted_by,
   capability,policy_version,created_at,expires_at)
  values ('00000000-0000-0000-0000-00000000f102',:'maple',:'review_revoked_host',
    '00000000-0000-0000-0000-00000000f101',:'ada',:'ada','host_firewall',1,
    now()-interval '50 minutes',now()+interval '30 minutes');
insert into public.sentinel_managed_grant_revocations
  (organization_id,asset_id,enrollment_id,grant_id,revoked_by,created_at)
  values (:'maple',:'review_revoked_host','00000000-0000-0000-0000-00000000f101',
    '00000000-0000-0000-0000-00000000f102',:'ada',now()-interval '20 minutes');
insert into public.sentinel_managed_plans
  (id,organization_id,asset_id,enrollment_id,grant_id,actor_id,
   capability,policy_version,parameters,parameters_digest,created_at,expires_at)
  values ('00000000-0000-0000-0000-00000000f103',:'maple',:'review_revoked_host',
    '00000000-0000-0000-0000-00000000f101','00000000-0000-0000-0000-00000000f102',
    :'ada','host_firewall',1,decode(pg_temp.managed_firewall_parameters(41911,41912),'hex'),
    encode(extensions.digest(decode(pg_temp.managed_firewall_parameters(41911,41912),'hex'),'sha256'),'hex'),
    now()-interval '10 minutes',now()+interval '10 minutes');
select (select pg_catalog.floor(extract(epoch from created_at) * 1000000)::bigint
    from public.sentinel_managed_enrollment_revocations
   where organization_id=:'maple' and enrollment_id='00000000-0000-0000-0000-00000000f101')
    as review_enrollment_revoked_epoch,
  (select pg_catalog.floor(extract(epoch from created_at) * 1000000)::bigint
    from public.sentinel_managed_grant_revocations
   where organization_id=:'maple' and grant_id='00000000-0000-0000-0000-00000000f102')
    as review_grant_revoked_epoch,
  (select pg_catalog.floor(extract(epoch from expires_at) * 1000000)::bigint
    from public.sentinel_managed_enrollments
   where id='00000000-0000-0000-0000-00000000f101')
    as review_enrollment_expiry_epoch,
  (select pg_catalog.floor(extract(epoch from expires_at) * 1000000)::bigint
    from public.sentinel_managed_grants
   where id='00000000-0000-0000-0000-00000000f102')
    as review_grant_expiry_epoch \gset
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1),
  null::jsonb, 'an ordinary member cannot read managed plan review evidence');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1),
  null::jsonb, 'a foreign caller cannot read managed plan review evidence');
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.sentinel_managed_plan_page(:'maple',:'dom',null::bigint,null::uuid,1),
  null::jsonb, 'managed plan review evidence exists only for managed host and device assets');
select pg_temp.eq(public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,0),
  null::jsonb, 'a zero managed-plan review page size is refused');
select pg_temp.eq(public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,21),
  null::jsonb, 'managed-plan review pages are bounded at twenty rows');
select pg_temp.eq(public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,gen_random_uuid(),1),
  null::jsonb, 'a managed-plan review cursor requires its timestamp half');
select pg_temp.eq(public.sentinel_managed_plan_page(:'maple',:'host',1,null::uuid,1),
  null::jsonb, 'a managed-plan review cursor requires its identifier half');
select pg_temp.eq(public.sentinel_managed_plan_page(:'maple',:'host',9223372036854775807,gen_random_uuid(),1),
  null::jsonb, 'an unrepresentable managed-plan review cursor is refused without erroring');

with page as (
  select public.sentinel_managed_plan_page(:'maple',:'review_revoked_host',null::bigint,null::uuid,1) as j
)
select pg_temp.eq((select (j->'rows'->0->>'enrollment_revoked_at_epoch_microseconds')::bigint from page),
  :'review_enrollment_revoked_epoch'::bigint,
  'managed-plan review carries exact enrollment-revocation evidence');
with page as (
  select public.sentinel_managed_plan_page(:'maple',:'review_revoked_host',null::bigint,null::uuid,1) as j
)
select pg_temp.eq((select (j->'rows'->0->>'grant_revoked_at_epoch_microseconds')::bigint from page),
  :'review_grant_revoked_epoch'::bigint,
  'managed-plan review carries exact grant-revocation evidence');
with page as (
  select public.sentinel_managed_plan_page(:'maple',:'review_revoked_host',null::bigint,null::uuid,1) as j
)
select pg_temp.eq((select (j->'rows'->0->>'enrollment_expires_at_epoch_microseconds')::bigint from page),
  :'review_enrollment_expiry_epoch'::bigint,
  'managed-plan review carries exact enrollment-expiry evidence');
with page as (
  select public.sentinel_managed_plan_page(:'maple',:'review_revoked_host',null::bigint,null::uuid,1) as j
)
select pg_temp.eq((select (j->'rows'->0->>'grant_expires_at_epoch_microseconds')::bigint from page),
  :'review_grant_expiry_epoch'::bigint,
  'managed-plan review carries exact grant-expiry evidence');

with page as (
  select public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1) as j
)
select j->>'next_before_created_at_epoch_microseconds' as review_cursor_epoch,
  j->>'next_before_id' as review_cursor_id,
  j->'rows'->0->>'plan_id' as review_first_plan
  from page \gset

with page as (
  select public.sentinel_managed_plan_page(:'maple',:'host',
    :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1) as j
)
select j->>'next_before_created_at_epoch_microseconds' as review_cursor2_epoch,
  j->>'next_before_id' as review_cursor2_id,
  j->'rows'->0->>'plan_id' as review_second_plan
  from page \gset

select pg_temp.eq((select count(*)::int from jsonb_each(
    public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))), 10,
  'a managed-plan review page has exactly its reviewed metadata fields');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->>'read_version',
  '1', 'the managed-plan review read model carries its exact version');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->>'organization_id',
  :'maple', 'the managed-plan review page echoes its tenant');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->>'asset_id',
  :'host', 'the managed-plan review page echoes its asset');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->>'limit',
  '1', 'the managed-plan review page echoes its bound');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->>'has_more',
  'true', 'the first managed-plan review page continues');
select pg_temp.eq((select pg_catalog.jsonb_array_length(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows')), 1,
  'a bounded managed-plan review page returns exactly its requested row count');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',
    :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->>'before_created_at_epoch_microseconds',
  :'review_cursor_epoch', 'the second managed-plan review page echoes its exact cursor timestamp');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',
    :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->>'before_id',
  :'review_cursor_id', 'the second managed-plan review page echoes its exact cursor identifier');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',
    :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->>'has_more',
  'true', 'the second managed-plan review page continues to the oldest fixture row');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',
    :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows'->0->>'plan_id'
    is distinct from :'review_first_plan', true,
  'managed-plan review keyset paging does not repeat its boundary row');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',
    :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->>'has_more',
  'false', 'the third managed-plan review page is terminal');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',
    :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows'->0->>'plan_id'
    is distinct from :'review_first_plan', true,
  'the terminal managed-plan review page does not repeat the first row');
select pg_temp.eq((public.sentinel_managed_plan_page(:'maple',:'host',
    :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows'->0->>'plan_id'
    is distinct from :'review_second_plan', true,
  'the terminal managed-plan review page does not repeat the second row');

with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
)
select pg_temp.eq((select count(distinct value->>'plan_id')::int from page_rows), 3,
  'the three managed-plan review pages carry three distinct plans');
with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
)
select pg_temp.eq((select count(*)::int from page_rows
  where value->>'plan_id' in (:'managed_plan',:'managed_plan_later_expiry',:'review_pending_plan')), 3,
  'managed-plan review pages carry exactly the fixture plans');
with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
)
select pg_temp.eq((select count(*)::int from page_rows
  where (select count(*)::int from jsonb_each(value)) <> 24), 0,
  'every managed-plan review row has exactly its reviewed evidence fields');
with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
)
select pg_temp.eq((select count(*)::int from page_rows
  where exists (select 1 from jsonb_each(value)
    where key in ('auth_user_id','user_id','token','token_digest','private_key','public_key_hex','key_fingerprint'))), 0,
  'managed-plan review rows carry no auth identifiers, secrets or device key material');
with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
), target as (
  select value from page_rows where value->>'plan_id'=:'managed_plan'
)
select pg_temp.eq((select value->>'parameters_hex' from target), :'managed_parameters_hex',
  'the approved managed-plan row carries exact parameter bytes');
with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
), target as (
  select value from page_rows where value->>'plan_id'=:'managed_plan'
)
select pg_temp.eq((select value->>'parameters_digest' from target), :'managed_parameters_digest',
  'the approved managed-plan row carries its exact parameter digest');
with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
), target as (
  select value from page_rows where value->>'plan_id'=:'managed_plan'
)
select pg_temp.eq((select value->>'approval_id' from target), :'managed_approval',
  'the approved managed-plan row carries exact approval evidence');
with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
), target as (
  select value from page_rows where value->>'plan_id'=:'managed_plan'
)
select pg_temp.eq((select value->>'approved_by_membership_id' from target),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'adam'),
  'the approved managed-plan row names the approver membership without an auth identifier');
with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
), target as (
  select value from page_rows where value->>'plan_id'=:'managed_plan'
)
select pg_temp.eq((select value ? 'review_reserved_at_epoch_microseconds' from target), true,
  'the approved managed-plan row carries review-reservation evidence');
with page_rows as (
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',null::bigint,null::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor_epoch'::bigint,:'review_cursor_id'::uuid,1))->'rows') value
  union all
  select value from pg_catalog.jsonb_array_elements(
    (public.sentinel_managed_plan_page(:'maple',:'host',
      :'review_cursor2_epoch'::bigint,:'review_cursor2_id'::uuid,1))->'rows') value
), target as (
  select value from page_rows where value->>'plan_id'=:'review_pending_plan'
)
select pg_temp.eq((select coalesce(value->>'approval_id','null') || ':' ||
    coalesce(value->>'review_reserved_at_epoch_microseconds','null') || ':' ||
    coalesce(value->>'approval_withdrawn_at_epoch_microseconds','null') from target),
  'null:null:null', 'the pending managed-plan row has no approval, withdrawal or review-reservation evidence');

-- The member-facing three-argument reservation surface derives its actor from
-- auth.uid(). It is still only review evidence, never command admission or
-- execution permission. The read-only pending-state assertions above completed
-- before this mutation.
select pg_temp.as_user(:'ada');
select public.sentinel_managed_approve_plan(:'maple',:'review_pending_plan',:'review_parameters_digest',
  now()+interval '9 minutes') as authreserve_approval \gset
select pg_temp.eq(:'authreserve_approval'::uuid is not null,true,
  'the member-facing reservation fixture is approved');
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_reserve_review(%L,%L,%L,%L)',
  :'maple',:'review_pending_plan',:'adam',:'review_parameters_digest'),'42501'),
  'refused', 'the service-only four-argument reservation is not a member-facing function');
select pg_temp.eq(sentinel_private.sentinel_managed_reserve_review(:'maple',:'review_pending_plan',:'adam',:'review_parameters_digest'),
  'refused', 'the internal reservation binding refuses authenticated actor impersonation');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_pending_plan',repeat('0',64)),
  'refused', 'member-facing reservation refuses the wrong parameter digest');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_pending_plan',:'review_parameters_digest'),
  'reserved_for_review', 'the plan actor can reserve an exact approved plan for review');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_pending_plan',:'review_parameters_digest'),
  'already_reserved', 'an exact member-facing reservation retry reconciles the same review evidence');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_pending_plan',:'review_parameters_digest'),
  'refused', 'an ordinary member cannot reserve a managed plan for review');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='reserved_for_review'
    and actor_role='tenant_admin' and detail->>'target_plan_id'=:'review_pending_plan'), 1,
  'member-facing reservation audit names the tenant administrator class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='already_reserved'
    and actor_role='tenant_admin' and detail->>'target_plan_id'=:'review_pending_plan'), 1,
  'member-facing exact reservation retry audit names the tenant administrator class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review'
    and detail->>'target_plan_id'=:'review_pending_plan'
    and detail ? 'actor_auth_user_id'), 0,
  'member-facing reservation audit carries no auth user identifier');
set role authenticated;
select pg_temp.as_user(:'ada');
set role service_role;
select pg_temp.as_user('');


-- ── Inert proof-bound command admission and receipts ───────────────────────
-- SQL exercises the database boundary with shaped fixture signatures only. It
-- does not verify Ed25519. Signer key IDs and fingerprints are now checked
-- against the tenant-scoped registry; receipt fingerprints are bound to the
-- enrolled device key. No deployed endpoint or verifier credential exists.

select key_fingerprint as managed_key_fingerprint
  from public.sentinel_managed_enrollments where id=:'managed_enrollment' \gset
select gen_random_uuid() as managed_command,
  gen_random_uuid() as managed_command_conflict,
  gen_random_uuid() as post_receipt_command,
  gen_random_uuid() as rotation_command,
  gen_random_uuid() as dispatch_cancel_command,
  gen_random_uuid() as dispatch_partial_command,
  gen_random_uuid() as dispatch_claimed_cancel_command,
  gen_random_uuid() as dispatch_claimed_receipt_command,
  gen_random_uuid() as progress_receipt,
  gen_random_uuid() as unknown_receipt,
  gen_random_uuid() as terminal_receipt,
  gen_random_uuid() as post_terminal_receipt,
  gen_random_uuid() as conflicting_receipt,
  pg_catalog.date_trunc('second',now()) as command_issued,
  pg_catalog.date_trunc('second',now())+interval '5 minutes' as command_expires \gset

-- Mirrors the trusted verifier's exact envelope-to-RPC binding for an
-- unmodified plan. Mismatch regressions below call the public RPC directly.
create function pg_temp.admit_command(
  p_org uuid, p_plan uuid, p_command uuid, p_nonce text, p_command_digest text,
  p_signature_hex text, p_signer_key_fingerprint text,
  p_issued_at timestamptz, p_expires_at timestamptz
) returns uuid language plpgsql security invoker set search_path='' as $$
declare
  v_plan public.sentinel_managed_plans%rowtype;
  v_approval uuid;
begin
  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan;
  select id into v_approval from public.sentinel_managed_approvals
    where organization_id=p_org and plan_id=p_plan;
  return public.sentinel_managed_admit_command(p_org,p_plan,p_command,
    v_plan.asset_id,v_plan.enrollment_id,v_plan.actor_id,v_plan.grant_id,
    v_approval,v_plan.capability,v_plan.policy_version,v_plan.parameters_digest,
    'fixture-release-signer',p_nonce,p_command_digest,p_signature_hex,p_signer_key_fingerprint,
    p_issued_at,p_expires_at);
end;
$$;

-- A second isolated host proves the immutable version-2 rollback policy through
-- the same grant/plan/approval/review/admission boundary without changing the
-- original read-model fixture cardinality. This remains shaped SQL evidence,
-- not dispatch or execution authority.
set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_create_org('Rollback policy fixture') ->> 'id' as rollback_org \gset
reset role;
insert into public.organization_members (organization_id,user_id,role,invited_by)
values (:'rollback_org',:'adam','admin',:'ada');
insert into public.sentinel_managed_signer_keys
  (organization_id,key_id,public_key_hex,key_fingerprint)
values (:'rollback_org','fixture-release-signer',repeat('05',1984),
  encode(extensions.digest(decode(repeat('05',1984),'hex'),'sha256'),'hex'));
select key_fingerprint as rollback_signer_key_fingerprint
  from public.sentinel_managed_signer_keys
  where organization_id=:'rollback_org' and key_id='fixture-release-signer' \gset
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'rollback_org','host','198.51.100.218',:'ada') returning id as rollback_host \gset
insert into public.sentinel_managed_enrollments
  (organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,expires_at)
  values (:'rollback_org',:'rollback_host',
    encode(extensions.digest(decode(repeat('8',3968),'hex'),'sha256'),'hex'),repeat('8',3968),
    :'ada',now()+interval '30 days')
  returning id as rollback_enrollment \gset
select gen_random_uuid() as rollback_command \gset
create function pg_temp.managed_firewall_rollback_parameters(p_service integer,p_management integer)
returns text language sql immutable as $$
  select encode(convert_to(
    'DUTIVA-SENTINEL-HOST-FIREWALL-V1'||chr(10)||
    'loopback_service_drop_rollback'||chr(10)||
    'service_port='||p_service||chr(10)||
    'management_port='||p_management||chr(10),'UTF8'),'hex')
$$;
select pg_temp.managed_firewall_rollback_parameters(41501,41502) as rollback_parameters_hex,
  encode(extensions.digest(decode(pg_temp.managed_firewall_rollback_parameters(41501,41502),'hex'),'sha256'),'hex')
    as rollback_parameters_digest \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_issue_grant(:'rollback_org',:'rollback_host',:'rollback_enrollment',
  :'ada','host_firewall',2,now()+interval '1 hour') as rollback_grant \gset
select pg_temp.eq((:'rollback_grant'::uuid is not null), true,
  'the immutable rollback policy version can be granted for its exact host');
select now()+interval '20 minutes' as rollback_plan_expiry \gset
select public.sentinel_managed_create_plan(:'rollback_org',:'rollback_host',:'rollback_enrollment',:'rollback_grant',
  :'rollback_parameters_hex',:'rollback_parameters_digest',:'rollback_plan_expiry'::timestamptz) as rollback_plan \gset
select pg_temp.eq((:'rollback_plan'::uuid is not null), true,
  'the immutable rollback policy version admits exact typed parameter bytes');
select pg_temp.as_user(:'adam');
select now()+interval '10 minutes' as rollback_approval_expiry \gset
select public.sentinel_managed_approve_plan(:'rollback_org',:'rollback_plan',:'rollback_parameters_digest',
  :'rollback_approval_expiry'::timestamptz) as rollback_approval \gset
select pg_temp.eq((:'rollback_approval'::uuid is not null), true,
  'the exact rollback plan can be approved');
select pg_temp.eq((public.sentinel_managed_plan_page(:'rollback_org',:'rollback_host',null::bigint,null::uuid,1)
  ->'rows'->0->>'policy_version'), '2',
  'the admin read model exposes the rollback policy version');
select pg_temp.eq((public.sentinel_managed_plan_page(:'rollback_org',:'rollback_host',null::bigint,null::uuid,1)
  ->'rows'->0->>'parameter_format'), 'DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-ROLLBACK-V1',
  'the admin read model exposes the exact rollback parameter format');
select pg_temp.eq((public.sentinel_managed_plan_page(:'rollback_org',:'rollback_host',null::bigint,null::uuid,1)
  ->'rows'->0->>'parameters_digest'), :'rollback_parameters_digest',
  'the admin read model preserves the rollback parameter digest');
reset role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'rollback_org',:'rollback_plan',:'ada',:'rollback_parameters_digest'),
  'reserved_for_review', 'the exact rollback plan can be reserved for review');
select pg_temp.eq(public.sentinel_managed_admit_command(:'rollback_org',:'rollback_plan',gen_random_uuid(),
  :'rollback_host',:'rollback_enrollment',:'ada',:'rollback_grant',:'rollback_approval',
  'host_firewall',1,:'rollback_parameters_digest','fixture-release-signer',repeat('1',64),repeat('2',64),repeat('3',6746),
  :'rollback_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'a rollback command cannot be rebound to the forward-drop policy version');
select pg_temp.admit_command(:'rollback_org',:'rollback_plan',:'rollback_command',
  repeat('4',64),repeat('5',64),repeat('6',6746),:'rollback_signer_key_fingerprint',
  :'command_issued'::timestamptz,:'command_expires'::timestamptz) as rollback_admitted \gset
select pg_temp.eq(:'rollback_admitted'::uuid, :'rollback_command'::uuid,
  'the exact rollback policy admits one proof-bound command');
select pg_temp.eq(pg_temp.admit_command(:'rollback_org',:'rollback_plan',:'rollback_command',
  repeat('4',64),repeat('5',64),repeat('6',6746),:'rollback_signer_key_fingerprint',
  :'command_issued'::timestamptz,:'command_expires'::timestamptz), :'rollback_command'::uuid,
  'an exact rollback command retry reconciles the same command');
select pg_temp.eq((select p.policy_version from public.sentinel_managed_commands c
  join public.sentinel_managed_plans p on p.organization_id=c.organization_id and p.id=c.plan_id
  where c.organization_id=:'rollback_org' and c.id=:'rollback_command'), 2::bigint,
  'the admitted rollback command preserves its immutable policy version through its plan binding');

set role service_role;
select pg_temp.eq(pg_temp.refused(format(
  'update public.organizations set managed_execution_paused_at = now() where id = %L', :'maple'),
  'managed_pause_write_refused'), 'refused', 'the service role cannot directly rewrite the emergency stop');

set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_execution_status(:'maple'), null::jsonb,
  'a foreign caller cannot read managed execution pause status');
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',true),
  false, 'a foreign caller cannot pause managed execution');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_execution_status(:'maple'), null::jsonb,
  'an ordinary member cannot read managed execution pause status');
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',true),
  false, 'an ordinary member cannot pause managed execution');
select pg_temp.as_user(:'ada');
select pg_temp.eq((public.sentinel_managed_execution_status(:'maple'))->>'organization_id',
  :'maple', 'the execution pause status belongs to the exact organization');
select pg_temp.eq((public.sentinel_managed_execution_status(:'maple'))->>'managed_execution_paused',
  'false', 'managed execution starts unpaused in the status snapshot');
select pg_temp.eq((public.sentinel_managed_execution_status(:'maple'))->'managed_execution_paused_at_epoch_microseconds',
  'null'::jsonb, 'an unpaused snapshot has no pause timestamp');
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',true),
  true, 'an owner pauses managed execution');
select pg_temp.eq((public.sentinel_managed_execution_status(:'maple'))->>'managed_execution_paused',
  'true', 'the pause status snapshot shows the pause');
select pg_temp.eq((public.sentinel_managed_execution_status(:'maple'))->>'managed_execution_paused_at_epoch_microseconds' ~ '^[0-9]+$',
  true, 'a paused snapshot carries integer epoch-microsecond evidence');
select (public.sentinel_managed_execution_status(:'maple'))->>'managed_execution_paused_at_epoch_microseconds' as pause_first_epoch \gset
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',true),
  true, 'pausing managed execution is idempotent');
select pg_temp.eq((public.sentinel_managed_execution_status(:'maple'))->>'managed_execution_paused_at_epoch_microseconds',
  :'pause_first_epoch', 'an exact pause retry preserves the first pause evidence');
reset role;
select pg_temp.as_user('');

select pg_temp.eq(pg_temp.admit_command(:'maple',:'managed_plan',:'managed_command',
  repeat('1',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  :'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'the emergency stop refuses command admission');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',false),
  true, 'an owner resumes managed admission review');
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',false),
  true, 'resuming managed execution is idempotent');
select pg_temp.eq((public.sentinel_managed_execution_status(:'maple'))->>'managed_execution_paused',
  'false', 'the pause status snapshot shows resumption');
select pg_temp.eq((public.sentinel_managed_execution_status(:'maple'))->'managed_execution_paused_at_epoch_microseconds',
  'null'::jsonb, 'a resumed snapshot has no pause timestamp');
reset role;
select pg_temp.as_user('');

select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'managed_plan',:'managed_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'managed_approval',
  'host_firewall',1,:'managed_parameters_digest','unknown-signer',repeat('1',64),repeat('2',64),repeat('3',6746),
  :'managed_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'an unregistered signer key is refused');
select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'managed_plan',:'managed_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'managed_approval',
  'host_firewall',1,:'managed_parameters_digest','fixture-release-signer',repeat('1',64),repeat('2',64),repeat('3',6746),
  repeat('c',64),:'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'a registered signer key cannot carry another fingerprint');
select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'managed_plan',:'managed_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'managed_approval',
  'host_firewall',1,:'managed_parameters_digest','retired-signer',repeat('1',64),repeat('2',64),repeat('3',6746),
  :'retired_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'a revoked signer key is refused');

select pg_temp.eq(pg_temp.admit_command(:'maple',:'managed_plan',:'managed_command',
  repeat('1',64),repeat('2',64),repeat('3',64),:'managed_signer_key_fingerprint',
  :'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'a malformed command signature is refused');
set role sentinel_command_verifier;
select public.sentinel_managed_admit_command(:'maple',:'managed_plan',:'managed_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'managed_approval',
  'host_firewall',1,:'managed_parameters_digest','fixture-release-signer',repeat('1',64),repeat('2',64),repeat('3',6746),
  :'managed_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz) as admitted_command \gset
reset role;
select pg_temp.eq(:'admitted_command'::uuid, :'managed_command'::uuid,
  'the narrow verifier principal can admit one inert command reservation');
set role sentinel_command_verifier;
select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'managed_plan',:'managed_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'managed_approval',
  'host_firewall',1,:'managed_parameters_digest','fixture-release-signer',repeat('1',64),repeat('2',64),repeat('3',6746),
  :'managed_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz), :'managed_command'::uuid,
  'an exact command admission retry reconciles for the verifier');
reset role;
select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'managed_plan',:'managed_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'managed_approval',
  'host_firewall',1,:'managed_parameters_digest','rotation-successor',repeat('1',64),repeat('2',64),repeat('3',6746),
  :'successor_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'the same command id cannot change its signer key');
select pg_temp.eq(pg_temp.admit_command(:'maple',:'managed_plan',:'managed_command',
  repeat('4',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  :'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'the same command id cannot carry a different nonce');
select pg_temp.eq(pg_temp.admit_command(:'maple',:'managed_plan',:'managed_command_conflict',
  repeat('4',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  :'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'one approved plan cannot mint a second command');

select public_key_hex as managed_public_key_hex
  from public.sentinel_managed_enrollments where id=:'managed_enrollment' \gset
set role sentinel_receipt_verifier;
select pg_temp.eq((select public_key_hex from public.sentinel_managed_receipt_device_key(:'maple',:'managed_command')),
  :'managed_public_key_hex', 'the receipt verifier lookup returns the exact enrolled device key');
select pg_temp.eq((select key_fingerprint from public.sentinel_managed_receipt_device_key(:'maple',:'managed_command')),
  :'managed_key_fingerprint', 'the receipt verifier lookup returns the exact enrolled fingerprint');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_receipt_device_key(:'maple',gen_random_uuid())),
  0, 'the receipt verifier lookup does not invent a key for an unknown command');
select pg_temp.eq(pg_temp.refused('select public_key_hex from public.sentinel_managed_enrollments limit 1','42501'),
  'refused', 'the verifier principal cannot scan enrolled device keys');
reset role;

select now() as receipted_at \gset
set role sentinel_receipt_verifier;
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'progress_receipt',
  repeat('5',64),repeat('6',64),'partial',repeat('7',6746),repeat('b',64),
  :'receipted_at'::timestamptz), null::uuid,
  'a receipt key must match the enrolled device key');
select public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'progress_receipt',
  repeat('5',64),repeat('6',64),'partial',repeat('7',6746),:'managed_key_fingerprint',
  :'receipted_at'::timestamptz) as recorded_progress \gset
select pg_temp.eq(:'recorded_progress'::uuid, :'progress_receipt'::uuid,
  'a partial progress receipt is recorded');
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'progress_receipt',
  repeat('5',64),repeat('6',64),'partial',repeat('7',6746),:'managed_key_fingerprint',
  :'receipted_at'::timestamptz), :'progress_receipt'::uuid,
  'an exact receipt retry reconciles');
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'progress_receipt',
  repeat('8',64),repeat('6',64),'partial',repeat('7',6746),:'managed_key_fingerprint',
  :'receipted_at'::timestamptz), null::uuid,
  'the same receipt id cannot change its nonce');
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'conflicting_receipt',
  repeat('5',64),repeat('6',64),'partial',repeat('7',6746),:'managed_key_fingerprint',
  :'receipted_at'::timestamptz), null::uuid,
  'a receipt nonce cannot be reused for different facts');
select public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'unknown_receipt',
  repeat('b',64),repeat('c',64),'unknown',repeat('d',6746),:'managed_key_fingerprint',
  :'receipted_at'::timestamptz) as recorded_unknown \gset
select pg_temp.eq(:'recorded_unknown'::uuid, :'unknown_receipt'::uuid,
  'an unknown progress receipt is recorded as nonterminal evidence');
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'unknown_receipt',
  repeat('b',64),repeat('c',64),'unknown',repeat('d',6746),:'managed_key_fingerprint',
  :'receipted_at'::timestamptz), :'unknown_receipt'::uuid,
  'an exact unknown-outcome retry reconciles while the command remains nonterminal');
reset role;

-- Cancellation is administrator authority-reduction evidence only. It does
-- not prove that an in-flight device stopped or rolled back. Partial/unknown
-- progress remains nonterminal, and a later terminal receipt is still evidence.
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_cancel_command(:'maple',:'managed_command'),
  false, 'an ordinary member cannot cancel a managed command');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_cancel_command(:'maple',:'managed_command'),
  false, 'a foreign caller cannot cancel a managed command');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_cancel_command(:'maple',:'managed_command'),
  true, 'an administrator cancels a nonterminal managed command');
reset role;
select pg_temp.as_user('');
select cancelled_at as command_first_cancelled_at, cancelled_by as command_first_cancelled_by
  from public.sentinel_managed_command_cancellations
 where organization_id=:'maple' and command_id=:'managed_command' \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_cancel_command(:'maple',:'managed_command'),
  true, 'command cancellation is retry-safe');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select cancelled_at=:'command_first_cancelled_at'::timestamptz
    and cancelled_by=:'ada' from public.sentinel_managed_command_cancellations
   where organization_id=:'maple' and command_id=:'managed_command'),
  true, 'command cancellation preserves the first actor and timestamp');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_command_cancellations
  where organization_id=:'maple' and command_id=:'managed_command'), 1,
  'command cancellation stores one immutable final-state row');

-- A nonce is single-use across the enrollment, not only within one plan.
set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'nonce_parameters_hex',:'nonce_parameters_digest',now()+interval '20 minutes') as nonce_plan \gset
select pg_temp.as_user(:'adam');
select public.sentinel_managed_approve_plan(:'maple',:'nonce_plan',:'nonce_parameters_digest',
  now()+interval '10 minutes') as nonce_approval \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'nonce_plan',:'ada',:'nonce_parameters_digest'),
  'reserved_for_review', 'a second exact approved plan can be review-reserved');
reset role;
select pg_temp.as_user('');
-- Regression for the reproduced rebinding defect: artifacts signed for the
-- first approved plan must not admit a command when the caller names this
-- independently approved plan. Approval, parameters digest, capability and
-- actor are all signed authority fields, not transport hints.
select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'nonce_plan',:'managed_command_conflict',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'managed_approval',
  'host_firewall',1,:'managed_parameters_digest','fixture-release-signer',repeat('4',64),repeat('2',64),repeat('3',6746),
  :'managed_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'signed fields for one approved plan cannot be rebound to another plan');
select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'nonce_plan',:'managed_command_conflict',
  :'host',:'managed_enrollment',:'adam',:'managed_grant',:'nonce_approval',
  'host_firewall',1,:'nonce_parameters_digest','fixture-release-signer',repeat('4',64),repeat('2',64),repeat('3',6746),
  :'managed_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'a signed actor cannot differ from the server plan');
select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'nonce_plan',:'managed_command_conflict',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'nonce_approval',
  'disk_encryption',1,:'nonce_parameters_digest','fixture-release-signer',repeat('4',64),repeat('2',64),repeat('3',6746),
  :'managed_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'a signed capability cannot differ from the server plan');
select pg_temp.eq(public.sentinel_managed_admit_command(:'maple',:'nonce_plan',:'managed_command_conflict',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'nonce_approval',
  'host_firewall',1,:'managed_parameters_digest','fixture-release-signer',repeat('4',64),repeat('2',64),repeat('3',6746),
  :'managed_signer_key_fingerprint',:'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'a signed parameters digest cannot differ from the server plan');
select pg_temp.eq(pg_temp.admit_command(:'maple',:'nonce_plan',:'managed_command_conflict',
  repeat('1',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  :'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'a command nonce cannot be reused on another plan');
select pg_temp.eq(pg_temp.admit_command(:'maple',:'nonce_plan',:'managed_command_conflict',
  repeat('4',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  pg_catalog.date_trunc('second',now())-interval '10 minutes',pg_catalog.date_trunc('second',now())-interval '5 minutes'), null::uuid,
  'an expired command cannot be admitted');
select pg_temp.eq(pg_temp.admit_command(:'maple',:'nonce_plan',:'managed_command_conflict',
  repeat('4',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  pg_catalog.date_trunc('second',now()),pg_catalog.date_trunc('second',now())+interval '5 minutes' + interval '1 second'), null::uuid,
  'a command cannot exceed the five-minute protocol lifetime');
select pg_temp.eq(pg_temp.admit_command(:'maple',:'nonce_plan',:'managed_command_conflict',
  repeat('4',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  pg_catalog.date_trunc('second',now())+interval '0.5 seconds',
  pg_catalog.date_trunc('second',now())+interval '5.5 seconds'), null::uuid,
  'fractional command timestamps cannot represent the canonical envelope');
select pg_temp.admit_command(:'maple',:'nonce_plan',:'post_receipt_command',
  repeat('4',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  pg_catalog.date_trunc('second',now()),pg_catalog.date_trunc('second',now())+interval '5 minutes') as admitted_post_receipt_command \gset
select pg_temp.eq(:'admitted_post_receipt_command'::uuid, :'post_receipt_command'::uuid,
  'a second approved plan can admit its own command');

-- Dispatch-refusal fixtures isolate cancellation and nonterminal receipt
-- evidence before signer revocation. They use the same immutable host-firewall
-- policy bytes; each still has its own plan, approval, review reservation,
-- command identity and one-use command nonce.
set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'rotation_parameters_hex',:'rotation_parameters_digest',now()+interval '20 minutes') as dispatch_cancel_plan \gset
select pg_temp.as_user(:'adam');
select public.sentinel_managed_approve_plan(:'maple',:'dispatch_cancel_plan',:'rotation_parameters_digest',
  now()+interval '10 minutes') as dispatch_cancel_approval \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'dispatch_cancel_plan',:'ada',:'rotation_parameters_digest'),
  'reserved_for_review', 'a cancellation dispatch fixture can be review-reserved');
reset role;
select pg_temp.as_user('');
select pg_temp.admit_command(:'maple',:'dispatch_cancel_plan',:'dispatch_cancel_command',
  repeat('6',64),repeat('c',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  pg_catalog.date_trunc('second',now()),pg_catalog.date_trunc('second',now())+interval '5 minutes') as admitted_dispatch_cancel_command \gset
select pg_temp.eq(:'admitted_dispatch_cancel_command'::uuid, :'dispatch_cancel_command'::uuid,
  'the cancellation dispatch fixture command is admitted');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_cancel_command(:'maple',:'dispatch_cancel_command'),
  true, 'the cancellation dispatch fixture is cancelled before any receipt');
reset role;
select pg_temp.as_user('');

set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'rotation_parameters_hex',:'rotation_parameters_digest',now()+interval '20 minutes') as dispatch_partial_plan \gset
select pg_temp.as_user(:'adam');
select public.sentinel_managed_approve_plan(:'maple',:'dispatch_partial_plan',:'rotation_parameters_digest',
  now()+interval '10 minutes') as dispatch_partial_approval \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'dispatch_partial_plan',:'ada',:'rotation_parameters_digest'),
  'reserved_for_review', 'a partial-outcome dispatch fixture can be review-reserved');
reset role;
select pg_temp.as_user('');
select pg_temp.admit_command(:'maple',:'dispatch_partial_plan',:'dispatch_partial_command',
  repeat('7',64),repeat('d',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  pg_catalog.date_trunc('second',now()),pg_catalog.date_trunc('second',now())+interval '5 minutes') as admitted_dispatch_partial_command \gset
select pg_temp.eq(:'admitted_dispatch_partial_command'::uuid, :'dispatch_partial_command'::uuid,
  'the partial-outcome dispatch fixture command is admitted');
set role sentinel_receipt_verifier;
select public.sentinel_managed_record_receipt(:'maple',:'dispatch_partial_command',gen_random_uuid(),
  repeat('f',64),repeat('a',64),'partial',repeat('b',6746),:'managed_key_fingerprint',
  now()) as dispatch_partial_receipt \gset
select pg_temp.eq(:'dispatch_partial_receipt' is not null, true,
  'the partial-outcome dispatch fixture records nonterminal evidence');
reset role;
select pg_temp.as_user('');

update public.sentinel_managed_signer_keys set revoked_at=now()
  where organization_id=:'maple' and key_id='fixture-release-signer';
select pg_temp.eq(pg_temp.admit_command(:'maple',:'managed_plan',:'managed_command',
  repeat('1',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  :'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'signer revocation supersedes even an exact command admission retry');

-- Planned rotation: a successor anchor is already active, so revoking the
-- predecessor does not create an availability gap. This is still only inert
-- admission evidence; production key custody/provisioning remains open.
set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'rotation_parameters_hex',:'rotation_parameters_digest',now()+interval '20 minutes') as rotation_plan \gset
select pg_temp.as_user(:'adam');
select public.sentinel_managed_approve_plan(:'maple',:'rotation_plan',:'rotation_parameters_digest',
  now()+interval '10 minutes') as rotation_approval \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'rotation_plan',:'ada',:'rotation_parameters_digest'),
  'reserved_for_review', 'a rotation plan can be review-reserved');
reset role;
select public.sentinel_managed_admit_command(:'maple',:'rotation_plan',:'rotation_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'rotation_approval',
  'host_firewall',1,:'rotation_parameters_digest','rotation-successor',repeat('a',64),repeat('a',64),repeat('3',6746),
  :'successor_signer_key_fingerprint',pg_catalog.date_trunc('second',now()),
  pg_catalog.date_trunc('second',now())+interval '5 minutes') as admitted_rotation_command \gset
select pg_temp.eq(:'admitted_rotation_command'::uuid, :'rotation_command'::uuid,
  'a rotation successor can admit after the predecessor is revoked');

-- Two additional successor-signer commands isolate post-claim cancellation
-- and post-claim receipt evidence for the pre-execution recheck boundary.
-- Each still uses the real plan, approval, review and admission path.
set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'rotation_parameters_hex',:'rotation_parameters_digest',now()+interval '20 minutes') as dispatch_claimed_cancel_plan \gset
select pg_temp.as_user(:'adam');
select public.sentinel_managed_approve_plan(:'maple',:'dispatch_claimed_cancel_plan',:'rotation_parameters_digest',
  now()+interval '10 minutes') as dispatch_claimed_cancel_approval \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'dispatch_claimed_cancel_plan',:'ada',:'rotation_parameters_digest'),
  'reserved_for_review', 'a claimed-cancellation recheck fixture can be review-reserved');
reset role;
select public.sentinel_managed_admit_command(:'maple',:'dispatch_claimed_cancel_plan',:'dispatch_claimed_cancel_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'dispatch_claimed_cancel_approval',
  'host_firewall',1,:'rotation_parameters_digest','rotation-successor',repeat('0123456789abcdef',4),repeat('0123456789abcdef',4),repeat('3',6746),
  :'successor_signer_key_fingerprint',pg_catalog.date_trunc('second',now()),
  pg_catalog.date_trunc('second',now())+interval '5 minutes') as admitted_dispatch_claimed_cancel \gset
select pg_temp.eq(:'admitted_dispatch_claimed_cancel'::uuid, :'dispatch_claimed_cancel_command'::uuid,
  'the claimed-cancellation recheck fixture command is admitted');

set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'rotation_parameters_hex',:'rotation_parameters_digest',now()+interval '20 minutes') as dispatch_claimed_receipt_plan \gset
select pg_temp.as_user(:'adam');
select public.sentinel_managed_approve_plan(:'maple',:'dispatch_claimed_receipt_plan',:'rotation_parameters_digest',
  now()+interval '10 minutes') as dispatch_claimed_receipt_approval \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'dispatch_claimed_receipt_plan',:'ada',:'rotation_parameters_digest'),
  'reserved_for_review', 'a claimed-receipt recheck fixture can be review-reserved');
reset role;
select public.sentinel_managed_admit_command(:'maple',:'dispatch_claimed_receipt_plan',:'dispatch_claimed_receipt_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'dispatch_claimed_receipt_approval',
  'host_firewall',1,:'rotation_parameters_digest','rotation-successor',repeat('abcdef0123456789',4),repeat('abcdef0123456789',4),repeat('3',6746),
  :'successor_signer_key_fingerprint',pg_catalog.date_trunc('second',now()),
  pg_catalog.date_trunc('second',now())+interval '5 minutes') as admitted_dispatch_claimed_receipt \gset
select pg_temp.eq(:'admitted_dispatch_claimed_receipt'::uuid, :'dispatch_claimed_receipt_command'::uuid,
  'the claimed-receipt recheck fixture command is admitted');

set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'dispatch_claimed_cancel_command'),
  'claimed', 'the cancellation-after-claim fixture is first claimable');
select pg_temp.eq(public.sentinel_managed_recheck_execution(:'maple',:'dispatch_claimed_cancel_command'),
  'ready', 'the cancellation-after-claim fixture is ready before cancellation');
reset role;
set role sentinel_execution_verifier;
select pg_temp.eq(public.sentinel_managed_execution_recheck(:'maple',:'dispatch_claimed_cancel_command'),
  'ready', 'the separate execution recheck is ready before cancellation');
reset role;
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_cancel_command(:'maple',:'dispatch_claimed_cancel_command'),
  true, 'the owner cancels the claimed cancellation fixture');
set role sentinel_execution_verifier;
select pg_temp.eq(public.sentinel_managed_execution_recheck(:'maple',:'dispatch_claimed_cancel_command'),
  'refused', 'the separate execution recheck refuses after command cancellation');
reset role;
set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_recheck_execution(:'maple',:'dispatch_claimed_cancel_command'),
  'refused', 'pre-execution recheck refuses after command cancellation');
select pg_temp.eq(public.sentinel_managed_dispatch_work(:'maple',:'dispatch_claimed_cancel_command'),
  null::jsonb, 'the work lookup refuses after command cancellation');
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'dispatch_claimed_cancel_command'),
  'already_claimed', 'the cancelled claimed command still has exact claim retry reconciliation');
reset role;
select pg_temp.as_user('');

set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'dispatch_claimed_receipt_command'),
  'claimed', 'the receipt-after-claim fixture is first claimable');
select pg_temp.eq(public.sentinel_managed_recheck_execution(:'maple',:'dispatch_claimed_receipt_command'),
  'ready', 'the receipt-after-claim fixture is ready before outcome evidence');
reset role;
set role sentinel_receipt_verifier;
select public.sentinel_managed_record_receipt(:'maple',:'dispatch_claimed_receipt_command',gen_random_uuid(),
  repeat('13579bdf2468ace0',4),repeat('a',64),'partial',repeat('b',6746),:'managed_key_fingerprint',
  now()) as dispatch_claimed_partial_receipt \gset
select pg_temp.eq(:'dispatch_claimed_partial_receipt' is not null, true,
  'the receipt-after-claim fixture records nonterminal evidence');
set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_recheck_execution(:'maple',:'dispatch_claimed_receipt_command'),
  'refused', 'pre-execution recheck refuses after partial outcome evidence');
select pg_temp.eq(public.sentinel_managed_dispatch_work(:'maple',:'dispatch_claimed_receipt_command'),
  null::jsonb, 'the work lookup refuses after partial outcome evidence');
reset role;
select pg_temp.as_user('');

-- Dispatch claiming is deliberately separate from command admission. The
-- dedicated dispatcher principal gets one atomic first claim only while the
-- whole authority chain is current. Lost-response retries reconcile without
-- adding a fact; cancellation, signer revocation and partial/unknown outcomes
-- all refuse a new claim rather than guessing about device state.
set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'dispatch_cancel_command'),
  'refused', 'a cancelled command cannot be newly dispatch-claimed');
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'dispatch_partial_command'),
  'refused', 'a partial or unknown outcome blocks automatic redispatch');
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'post_receipt_command'),
  'refused', 'signer revocation refuses a new dispatch claim');
select pg_temp.eq(public.sentinel_managed_recheck_execution(:'maple',:'rotation_command'),
  'refused', 'pre-execution recheck refuses an unclaimed command');
select pg_temp.eq(public.sentinel_managed_dispatch_work(:'maple',:'rotation_command'),
  null::jsonb, 'the work lookup refuses an unclaimed command');
reset role;
set role sentinel_execution_verifier;
select pg_temp.eq(public.sentinel_managed_execution_recheck(:'maple',:'rotation_command'),
  'refused', 'the separate execution recheck refuses an unclaimed command');
reset role;
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',true),
  true, 'the owner pauses dispatch authority for the dispatch regression');
set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'rotation_command'),
  'refused', 'the emergency stop refuses a new dispatch claim');
reset role;
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',false),
  true, 'the owner resumes dispatch authority for the dispatch regression');
set role sentinel_dispatcher;
select public.sentinel_managed_begin_dispatch(:'maple',:'rotation_command') as first_dispatch_claim \gset
select pg_temp.eq(:'first_dispatch_claim'::text, 'claimed',
  'the dispatcher can claim a current admitted command once');
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'rotation_command'),
  'already_claimed', 'a lost dispatch response reconciles the existing claim');
select pg_temp.eq(public.sentinel_managed_recheck_execution(:'maple',:'rotation_command'),
  'ready', 'pre-execution recheck accepts a currently authorized claimed command');
create temporary table rotation_dispatch_work as
select public.sentinel_managed_dispatch_work(:'maple',:'rotation_command') as work;
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select work is not null from pg_temp.rotation_dispatch_work), true,
  'the work lookup returns one package for a currently authorized claimed command');
select pg_temp.eq((select string_agg(key,' ' order by key) from pg_catalog.jsonb_object_keys((select work from pg_temp.rotation_dispatch_work)) as keys(key)),
  'device_key_fingerprint device_public_key_hex envelope parameters_hex signature_hex signer_key_fingerprint signer_public_key_hex',
  'the work lookup exposes only the exact carrier package, not asset routing identifiers');
select pg_temp.eq((select string_agg(key,' ' order by key) from pg_catalog.jsonb_object_keys(((select work from pg_temp.rotation_dispatch_work) -> 'envelope')) as keys(key)),
  'actor_id approval_id asset_id capability command_id enrollment_id expires_at grant_id issued_at key_id parameters_sha256 policy_version tenant_id',
  'the work envelope has exactly the canonical command fields');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'key_id'),
  'rotation-successor', 'the work envelope carries the exact signer key id');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'command_id'),
  :'rotation_command', 'the work envelope carries the exact command id');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'tenant_id'),
  :'maple', 'the work envelope carries the exact tenant id');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'asset_id'),
  :'host', 'the work envelope carries the exact asset id');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'enrollment_id'),
  :'managed_enrollment', 'the work envelope carries the exact enrollment id');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'actor_id'),
  :'ada', 'the work envelope carries the exact actor id');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'grant_id'),
  :'managed_grant', 'the work envelope carries the exact grant id');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'approval_id'),
  :'rotation_approval', 'the work envelope carries the exact approval id');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'capability'),
  'host_firewall', 'the work envelope carries the exact capability');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'policy_version'),
  '1', 'the work envelope carries the canonical policy version text');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'parameters_sha256'),
  :'rotation_parameters_digest', 'the work envelope carries the exact parameter digest');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'issued_at'),
  (select pg_catalog.floor(extract(epoch from issued_at))::bigint::text from public.sentinel_managed_commands
    where organization_id=:'maple' and id=:'rotation_command'),
  'the work envelope carries the whole-second issue time');
select pg_temp.eq((((select work from pg_temp.rotation_dispatch_work) -> 'envelope') ->> 'expires_at'),
  (select pg_catalog.floor(extract(epoch from expires_at))::bigint::text from public.sentinel_managed_commands
    where organization_id=:'maple' and id=:'rotation_command'),
  'the work envelope carries the whole-second expiry time');
select pg_temp.eq(((select work from pg_temp.rotation_dispatch_work) ->> 'signature_hex'),
  repeat('3',6746), 'the work lookup carries the exact command signature');
select pg_temp.eq(((select work from pg_temp.rotation_dispatch_work) ->> 'parameters_hex'),
  :'rotation_parameters_hex', 'the work lookup carries the exact approved parameter bytes');
select pg_temp.eq(((select work from pg_temp.rotation_dispatch_work) ->> 'device_public_key_hex'),
  (select public_key_hex from public.sentinel_managed_enrollments where organization_id=:'maple' and id=:'managed_enrollment'),
  'the work lookup carries the current enrolled device public key');
select pg_temp.eq(((select work from pg_temp.rotation_dispatch_work) ->> 'device_key_fingerprint'),
  (select key_fingerprint from public.sentinel_managed_enrollments where organization_id=:'maple' and id=:'managed_enrollment'),
  'the work lookup carries the current enrolled device fingerprint');
select pg_temp.eq(((select work from pg_temp.rotation_dispatch_work) ->> 'signer_public_key_hex'),
  repeat('01',1984), 'the work lookup carries the exact signer public key');
select pg_temp.eq(((select work from pg_temp.rotation_dispatch_work) ->> 'signer_key_fingerprint'),
  :'successor_signer_key_fingerprint', 'the work lookup carries the exact signer fingerprint');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',true),
  true, 'the owner pauses authority again after the dispatch claim');
set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_recheck_execution(:'maple',:'rotation_command'),
  'refused', 'pre-execution recheck refuses while the emergency stop is active');
select pg_temp.eq(public.sentinel_managed_dispatch_work(:'maple',:'rotation_command'),
  null::jsonb, 'the work lookup refuses while the emergency stop is active');
reset role;
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_set_execution_paused(:'maple',false),
  true, 'the owner resumes authority again after the dispatch claim');
set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_recheck_execution(:'maple',:'rotation_command'),
  'ready', 'pre-execution recheck evaluates authority again after the stop clears');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_dispatch_claims
  where organization_id=:'maple' and command_id=:'rotation_command'), 1,
  'dispatch retry stores one immutable claim');
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'post_receipt_command',:'conflicting_receipt',
  repeat('5',64),repeat('6',64),'partial',repeat('7',6746),:'managed_key_fingerprint',
  :'receipted_at'::timestamptz), null::uuid,
  'a receipt nonce cannot be reused across commands');

-- A terminal outcome is complete truth, not a cancellable future state.
set role sentinel_receipt_verifier;
select public.sentinel_managed_record_receipt(:'maple',:'post_receipt_command',:'post_terminal_receipt',
  repeat('e',64),repeat('f',64),'failed',repeat('1',6746),:'managed_key_fingerprint',
  :'receipted_at'::timestamptz) as recorded_post_terminal \gset
select pg_temp.eq(:'recorded_post_terminal'::uuid, :'post_terminal_receipt'::uuid,
  'a terminal outcome is recorded before the cancellation attempt');
reset role;
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_cancel_command(:'maple',:'post_receipt_command'),
  false, 'a command with a terminal outcome cannot be cancelled afterwards');
reset role;
select pg_temp.as_user('');

set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'withdrawn_parameters_hex',:'withdrawn_parameters_digest',now()+interval '20 minutes') as withdrawn_plan \gset
select pg_temp.as_user(:'adam');
select now()+interval '10 minutes' as withdrawn_approval_expiry \gset
select public.sentinel_managed_approve_plan(:'maple',:'withdrawn_plan',:'withdrawn_parameters_digest',
  :'withdrawn_approval_expiry'::timestamptz) as withdrawn_approval \gset
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_withdraw_approval(:'maple',:'withdrawn_plan'),
  false, 'a foreign caller cannot withdraw an approval');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_withdraw_approval(:'maple',:'withdrawn_plan'),
  false, 'an ordinary member cannot withdraw an approval');
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.sentinel_managed_withdraw_approval(:'maple',:'withdrawn_plan'),
  true, 'an authenticated admin withdraws an approval');
select pg_temp.eq(public.sentinel_managed_withdraw_approval(:'maple',:'withdrawn_plan'),
  true, 'approval withdrawal is idempotent');
select pg_temp.eq(public.sentinel_managed_approve_plan(:'maple',:'withdrawn_plan',:'withdrawn_parameters_digest',
  :'withdrawn_approval_expiry'::timestamptz), :'withdrawn_approval'::uuid,
  'an exact approval retry still reconciles after withdrawal without new authority');
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_approvals
  where organization_id=:'maple' and plan_id=:'withdrawn_plan'), 1,
  'the post-withdrawal exact approval retry does not duplicate approval evidence');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'withdrawn_plan',:'ada',:'withdrawn_parameters_digest'),
  'refused', 'a withdrawn approval cannot be reserved');
select pg_temp.eq((select withdrawn_by from public.sentinel_managed_approval_withdrawals
  where organization_id=:'maple' and plan_id=:'withdrawn_plan'), :'adam'::uuid,
  'the withdrawer is the authenticated caller');

-- Audit failure is part of the dispatcher action's transaction. A forced
-- writer failure must roll back the first claim rather than leaving
-- dispatch evidence or authority state half-written.
reset role;
select pg_temp.as_user('');
select '00000000-0000-0000-0000-000000000701'::uuid as audit_atomic_command \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'rotation_parameters_hex',:'rotation_parameters_digest',now()+interval '20 minutes') as audit_atomic_plan \gset
select pg_temp.as_user(:'adam');
select public.sentinel_managed_approve_plan(:'maple',:'audit_atomic_plan',:'rotation_parameters_digest',
  now()+interval '10 minutes') as audit_atomic_approval \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'audit_atomic_plan',:'ada',:'rotation_parameters_digest'),
  'reserved_for_review', 'the audit-atomicity fixture can be review-reserved');
reset role;
create trigger sentinel_managed_audit_events_test_block
  before insert on public.sentinel_managed_audit_events
  for each row execute function sentinel_private.sentinel_managed_audit_immutable();
set role sentinel_command_verifier;
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_admit_command(%L,%L,%L,%L,%L,%L,%L,%L,''host_firewall'',1,%L,''rotation-successor'',repeat(''9a'',32),repeat(''9a'',32),repeat(''9b'',64),%L,pg_catalog.date_trunc(''second'',now()),pg_catalog.date_trunc(''second'',now())+interval ''5 minutes'')',
  :'maple', :'audit_atomic_plan', :'audit_atomic_command', :'host', :'managed_enrollment',
  :'ada', :'managed_grant', :'audit_atomic_approval', :'rotation_parameters_digest',
  :'successor_signer_key_fingerprint'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses command admission');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_commands
  where organization_id=:'maple' and id=:'audit_atomic_command'), 0,
  'an audit-writer failure rolls back command admission');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command'
    and detail->>'target_command_id'=:'audit_atomic_command'), 0,
  'an audit-writer failure leaves no partial command-admission audit row');
drop trigger sentinel_managed_audit_events_test_block on public.sentinel_managed_audit_events;
select public.sentinel_managed_admit_command(:'maple',:'audit_atomic_plan',:'audit_atomic_command',
  :'host',:'managed_enrollment',:'ada',:'managed_grant',:'audit_atomic_approval',
  'host_firewall',1,:'rotation_parameters_digest','rotation-successor',repeat('9a',32),repeat('9a',32),repeat('9b',3373),
  :'successor_signer_key_fingerprint',pg_catalog.date_trunc('second',now()),
  pg_catalog.date_trunc('second',now())+interval '5 minutes') as audit_atomic_admitted \gset
select pg_temp.eq(:'audit_atomic_admitted'::uuid, :'audit_atomic_command'::uuid,
  'the audit-atomicity fixture command is admitted');
create trigger sentinel_managed_audit_events_test_block
  before insert on public.sentinel_managed_audit_events
  for each row execute function sentinel_private.sentinel_managed_audit_immutable();
set role sentinel_dispatcher;
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_begin_dispatch(%L,%L)', :'maple', :'audit_atomic_command'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses the dispatcher action');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_dispatch_claims
  where organization_id=:'maple' and command_id=:'audit_atomic_command'), 0,
  'an audit-writer failure rolls back the first dispatch claim');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and command_id=:'audit_atomic_command'
    and action='begin_dispatch'), 0,
  'an audit-writer failure leaves no partial audit row');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_revoke_grant(%L,%L)', :'maple', :'managed_grant'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses grant revocation');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_grant_revocations
  where organization_id=:'maple' and grant_id=:'managed_grant'), 0,
  'an audit-writer failure rolls back the grant revocation');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_grant'), 0,
  'an audit-writer failure leaves no partial grant revocation audit row');
with payload as (
  select pg_temp.managed_firewall_parameters(41501,41502) as hex
)
select hex as audit_create_parameters_hex,
  encode(extensions.digest(decode(hex,'hex'),'sha256'),'hex') as audit_create_parameters_digest
  from payload \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_create_plan(%L,%L,%L,%L,%L,%L,now()+interval ''20 minutes'')',
  :'maple', :'host', :'managed_enrollment', :'managed_grant',
  :'audit_create_parameters_hex', :'audit_create_parameters_digest'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses managed plan creation');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_plans
  where organization_id=:'maple' and parameters_digest=:'audit_create_parameters_digest'), 0,
  'an audit-writer failure rolls back managed plan creation');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan'
    and detail->>'parameters_digest'=:'audit_create_parameters_digest'), 0,
  'an audit-writer failure leaves no partial plan-creation audit row');
set role authenticated;
select pg_temp.as_user(:'adam');
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_withdraw_approval(%L,%L)', :'maple', :'audit_atomic_plan'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses approval withdrawal');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_approval_withdrawals
  where organization_id=:'maple' and plan_id=:'audit_atomic_plan'), 0,
  'an audit-writer failure rolls back the approval withdrawal');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_approval'
    and detail->>'target_plan_id'=:'audit_atomic_plan'), 0,
  'an audit-writer failure leaves no partial approval-withdrawal audit row');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_cancel_command(%L,%L)', :'maple', :'audit_atomic_command'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses command cancellation');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_command_cancellations
  where organization_id=:'maple' and command_id=:'audit_atomic_command'), 0,
  'an audit-writer failure rolls back command cancellation');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command'
    and detail->>'target_command_id'=:'audit_atomic_command'), 0,
  'an audit-writer failure leaves no partial command-cancellation audit row');
set role sentinel_receipt_verifier;
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_record_receipt(%L,%L,%L,repeat(''f0'',32),repeat(''f1'',32),''partial'',repeat(''f2'',64),%L,now())',
  :'maple', :'audit_atomic_command', '00000000-0000-0000-0000-000000000702', :'managed_key_fingerprint'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses receipt recording');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_command_receipts
  where organization_id=:'maple' and command_id=:'audit_atomic_command'), 0,
  'an audit-writer failure rolls back receipt recording');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt'
    and detail->>'target_command_id'=:'audit_atomic_command'), 0,
  'an audit-writer failure leaves no partial receipt audit row');
select count(*)::int as audit_atomic_cancel_host_invitations
  from public.sentinel_managed_invitations
  where organization_id=:'maple' and asset_id=:'cancel_host' \gset
select (:'replacement_invitation_result')::jsonb->>'invitation' as audit_atomic_existing_invitation \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_invite(%L,%L)', :'maple', :'cancel_host'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses enrollment-invitation issuance');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_invitations
  where organization_id=:'maple' and asset_id=:'cancel_host'), :'audit_atomic_cancel_host_invitations'::int,
  'an audit-writer failure rolls back enrollment-invitation issuance');
select pg_temp.eq((select withdrawn_at is null from public.sentinel_managed_invitations
  where id=:'audit_atomic_existing_invitation'), true,
  'an audit-writer failure rolls back replacement-invitation withdrawal');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_invitation','withdraw_invitation')
    and detail->>'target_asset_id'=:'cancel_host'
    and sequence>(select max(sequence) from public.sentinel_managed_audit_events
      where organization_id=:'maple' and action='record_receipt')), 0,
  'an audit-writer failure leaves no partial enrollment-invitation audit row');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_withdraw_rotation_invitation(%L,%L,%L,%L)',
  :'maple', :'host', :'managed_enrollment', :'expired_rotation_invitation'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses rotation-invitation withdrawal');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select withdrawn_at is null from public.sentinel_managed_rotation_invitations
  where id=:'expired_rotation_invitation'), true,
  'an audit-writer failure rolls back rotation-invitation withdrawal');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation'
    and detail->>'target_invitation_id'=:'expired_rotation_invitation'), 0,
  'an audit-writer failure leaves no partial rotation-withdrawal audit row');
select encode(extensions.digest(convert_to(
  (:'replacement_invitation_result')::jsonb->>'token','UTF8'),'sha256'),'hex')
  as audit_atomic_invite_digest \gset
set role sentinel_enrollment_verifier;
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_consume_invite(%L,%L,%L,%L,repeat(''d0'',32))',
  :'maple', :'cancel_host', :'audit_atomic_existing_invitation', :'audit_atomic_invite_digest'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses invitation consumption');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollments
  where organization_id=:'maple' and invitation_id=:'audit_atomic_existing_invitation'), 0,
  'an audit-writer failure rolls back enrollment creation');
select pg_temp.eq((select consumed_at is null from public.sentinel_managed_invitations
  where id=:'audit_atomic_existing_invitation'), true,
  'an audit-writer failure rolls back invitation consumption');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='consume_invitation'
    and detail->>'target_invitation_id'=:'audit_atomic_existing_invitation'), 0,
  'an audit-writer failure leaves no partial consumption audit row');
select expires_at as audit_atomic_enrollment_expiry
  from public.sentinel_managed_enrollments where id=:'managed_enrollment' \gset
select pg_catalog.date_trunc('second',clock_timestamp()) as audit_atomic_renewal_issued,
  pg_catalog.date_trunc('second',clock_timestamp())+interval '240 seconds' as audit_atomic_renewal_expires \gset
set role sentinel_enrollment_verifier;
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_renew_enrollment(%L,%L,%L,''00000000-0000-0000-0000-000000000703'',%L,repeat(''ab'',32),repeat(''ac'',64),%L,%L)',
  :'maple', :'host', :'managed_enrollment', :'renewal_device_key_fingerprint',
  :'audit_atomic_renewal_issued', :'audit_atomic_renewal_expires'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses enrollment renewal');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_renewals
  where organization_id=:'maple' and id='00000000-0000-0000-0000-000000000703'), 0,
  'an audit-writer failure rolls back enrollment-renewal evidence');
select pg_temp.eq((select expires_at from public.sentinel_managed_enrollments
  where id=:'managed_enrollment'), :'audit_atomic_enrollment_expiry'::timestamptz,
  'an audit-writer failure rolls back enrollment lifetime extension');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment'
    and detail->>'target_renewal_id'='00000000-0000-0000-0000-000000000703'), 0,
  'an audit-writer failure leaves no partial renewal audit row');
select encode(extensions.digest(decode(repeat('e',3968),'hex'),'sha256'),'hex') as audit_atomic_rotation_new_fingerprint,
  pg_catalog.date_trunc('second',clock_timestamp()) as audit_atomic_rotation_issued,
  pg_catalog.date_trunc('second',clock_timestamp())+interval '240 seconds' as audit_atomic_rotation_expires \gset
set role sentinel_enrollment_verifier;
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_rotate_enrollment_key(%L,%L,%L,%L,''00000000-0000-0000-0000-000000000704'',%L,%L,repeat(''b'',64),repeat(''e'',64),repeat(''ad'',32),%L,repeat(''ae'',64),repeat(''af'',64),%L,%L)',
  :'maple', :'host', :'managed_enrollment', :'expired_rotation_invitation',
  :'rotation_new_key_fingerprint', :'audit_atomic_rotation_new_fingerprint',
  :'expired_rotation_token_digest', :'audit_atomic_rotation_issued', :'audit_atomic_rotation_expires'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses enrollment-key rotation');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_key_rotations
  where organization_id=:'maple' and id='00000000-0000-0000-0000-000000000704'), 0,
  'an audit-writer failure rolls back enrollment-rotation evidence');
select pg_temp.eq((select key_fingerprint from public.sentinel_managed_enrollments
  where id=:'managed_enrollment'), :'rotation_new_key_fingerprint',
  'an audit-writer failure rolls back enrollment-key replacement');
select pg_temp.eq((select consumed_at is null from public.sentinel_managed_rotation_invitations
  where id=:'expired_rotation_invitation'), true,
  'an audit-writer failure rolls back rotation-invitation consumption');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key'
    and detail->>'target_rotation_id'='00000000-0000-0000-0000-000000000704'), 0,
  'an audit-writer failure leaves no partial rotation audit row');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_revoke_enrollment(%L,%L,%L)',
  :'maple', :'host', :'managed_enrollment'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses enrollment withdrawal');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_revocations
  where organization_id=:'maple' and enrollment_id=:'managed_enrollment'), 0,
  'an audit-writer failure rolls back enrollment-withdrawal evidence');
select pg_temp.eq((select withdrawn_at is null from public.sentinel_managed_rotation_invitations
  where id=:'expired_rotation_invitation'), true,
  'an audit-writer failure rolls back enrollment-withdrawal invitation effects');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment'
    and detail->>'target_enrollment_id'=:'managed_enrollment'), 0,
  'an audit-writer failure leaves no partial withdrawal audit row');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation'
    and detail->>'target_invitation_id'=:'expired_rotation_invitation'), 0,
  'an audit-writer failure leaves no partial withdrawal side-effect audit row');
drop trigger sentinel_managed_audit_events_test_block on public.sentinel_managed_audit_events;
set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'audit_atomic_command'),
  'claimed', 'the same command claims once audit writing is restored');
reset role;
select pg_temp.as_user('');

-- Grant and enrollment revocation remain authenticated member acts and close
-- downstream authority without deleting the historical records.
set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'maple',:'managed_grant'),
  false, 'a foreign caller cannot revoke the grant');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'maple',:'managed_grant'),
  true, 'an owner revokes the grant');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'maple',:'managed_grant'),
  true, 'grant revocation is idempotent');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  :'revoked_parameters_hex',:'revoked_parameters_digest',now()+interval '5 minutes'), null::uuid, 'a revoked grant cannot create another plan');
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'managed_plan',:'ada',:'managed_parameters_digest'),
  'refused', 'grant revocation supersedes even an existing review reservation');
set role sentinel_dispatcher;
select pg_temp.eq(public.sentinel_managed_begin_dispatch(:'maple',:'rotation_command'),
  'already_claimed', 'an existing dispatch claim still reconciles after grant revocation');
select pg_temp.eq(public.sentinel_managed_recheck_execution(:'maple',:'rotation_command'),
  'refused', 'pre-execution recheck refuses the claimed command after grant revocation');
select pg_temp.eq(public.sentinel_managed_dispatch_work(:'maple',:'rotation_command'),
  null::jsonb, 'the work lookup refuses the claimed command after grant revocation');
reset role;
select pg_temp.as_user('');

-- Grant revocation closes new admission but does not erase outcome evidence
-- for a command already admitted while its device enrollment remains active.
reset role;
select pg_temp.as_user('');
select now() as late_receipted_at \gset
set role sentinel_receipt_verifier;
select public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'terminal_receipt',
  repeat('8',64),repeat('9',64),'succeeded',repeat('a',6746),:'managed_key_fingerprint',
  :'late_receipted_at'::timestamptz) as recorded_terminal \gset
select pg_temp.eq(:'recorded_terminal'::uuid, :'terminal_receipt'::uuid,
  'command cancellation and grant revocation do not erase outcome evidence for an admitted command');
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'terminal_receipt',
  repeat('8',64),repeat('9',64),'succeeded',repeat('a',6746),:'managed_key_fingerprint',
  :'late_receipted_at'::timestamptz), :'terminal_receipt'::uuid,
  'an exact terminal receipt retry reconciles');

select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'conflicting_receipt',
  repeat('9',64),repeat('0',64),'failed',repeat('b',6746),:'managed_key_fingerprint',
  :'late_receipted_at'::timestamptz), null::uuid,
  'a terminal command cannot gain a conflicting outcome');

reset role;

-- Compress an already-reviewed rotation chain into immutable fixture rows: a
-- consumed second invitation rotates the receipt key while preserving its
-- public key as historical rotation evidence. This fixture isolates receipt
-- reconciliation; rotation admission itself is exercised elsewhere.
select encode(extensions.digest(decode(repeat('f',3968),'hex'),'sha256'),'hex')
  as receipt_rotated_key_fingerprint \gset
insert into public.sentinel_managed_rotation_invitations
  (id,organization_id,asset_id,enrollment_id,issued_by,token_digest,created_at,
   expires_at,consumed_at)
  values ('00000000-0000-0000-0000-000000000704',:'maple',:'host',
    :'managed_enrollment',:'ada',repeat('c5',32),clock_timestamp(),
    clock_timestamp()+interval '1 hour',clock_timestamp());
insert into public.sentinel_managed_enrollment_key_rotations
  (organization_id,asset_id,enrollment_id,invitation_id,id,rotation_digest,
   token_digest,old_key_fingerprint,new_key_fingerprint,old_public_key_hex,
   new_public_key_hex,old_signature_hex,new_signature_hex,issued_at,
   proof_expires_at,rotated_at)
  values (:'maple',:'host',:'managed_enrollment','00000000-0000-0000-0000-000000000704',
    '00000000-0000-0000-0000-000000000705',repeat('c1',32),repeat('c2',32),
    :'rotation_new_key_fingerprint',:'receipt_rotated_key_fingerprint',
    repeat('b',3968),repeat('f',3968),repeat('c3',3373),repeat('c4',3373),
    pg_catalog.date_trunc('second',clock_timestamp()),
    pg_catalog.date_trunc('second',clock_timestamp())+interval '240 seconds',
    clock_timestamp());
update public.sentinel_managed_enrollments
  set key_fingerprint=:'receipt_rotated_key_fingerprint', public_key_hex=repeat('f',3968)
  where organization_id=:'maple' and asset_id=:'host' and id=:'managed_enrollment';
set role sentinel_receipt_verifier;
select pg_temp.eq((select public_key_hex from public.sentinel_managed_receipt_exact_key(
    :'maple',:'managed_command',:'terminal_receipt',repeat('8',64),repeat('9',64),
    'succeeded',repeat('a',6746),:'late_receipted_at'::timestamptz)),
  repeat('b',3968),
  'the exact receipt key lookup returns historical rotation key evidence');
select pg_temp.eq((select key_fingerprint from public.sentinel_managed_receipt_exact_key(
    :'maple',:'managed_command',:'terminal_receipt',repeat('8',64),repeat('9',64),
    'succeeded',repeat('a',6746),:'late_receipted_at'::timestamptz)),
  :'managed_key_fingerprint',
  'the exact receipt key lookup returns the retired signing fingerprint');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_receipt_exact_key(
    :'maple',:'managed_command',:'terminal_receipt',repeat('8',64),repeat('9',64),
    'failed',repeat('a',6746),:'late_receipted_at'::timestamptz)),
  0, 'the exact receipt key lookup does not match altered receipt facts');
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'terminal_receipt',
  repeat('8',64),repeat('9',64),'succeeded',repeat('a',6746),:'managed_key_fingerprint',
  :'late_receipted_at'::timestamptz), :'terminal_receipt'::uuid,
  'an exact receipt retry reconciles after enrollment-key rotation');
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',gen_random_uuid(),
  repeat('a',64),repeat('b',64),'partial',repeat('c',6746),:'managed_key_fingerprint',
  :'late_receipted_at'::timestamptz), null::uuid,
  'a rotated-out key cannot add new receipt evidence');
reset role;
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_revoke_enrollment(:'maple',:'host',:'managed_enrollment'),
  false, 'an ordinary member cannot withdraw enrollment');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_revoke_enrollment(:'maple',:'host',:'managed_enrollment'),
  true, 'an owner withdraws enrollment');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'enrollment_state',
  'revoked', 'managed status reports enrollment withdrawal');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'host'))->>'enrollment_id',
  null::text, 'a revoked enrollment exposes no withdrawal identifier');
select pg_temp.eq(public.sentinel_managed_revoke_enrollment(:'maple',:'host',:'managed_enrollment'),
  true, 'enrollment withdrawal is idempotent');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'), null::uuid,
  'a withdrawn enrollment cannot receive new grants');
reset role;
select pg_temp.as_user('');

-- Enrollment withdrawal is protected evidence for an administrative authority
-- reduction only. It does not claim device uninstall, network delivery,
-- compromise recovery, dispatch or execution. Its invitation side effects are
-- audited truthfully as invitation withdrawals in the same atomic transaction.
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and outcome='revoked'), 1,
  'the first enrollment withdrawal is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and outcome='already_revoked'), 1,
  'the exact enrollment-withdrawal retry is audited as already revoked');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and outcome='refused'), 1,
  'the ordinary-member enrollment-withdrawal refusal is audited');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment'),
  'refused>revoked>already_revoked',
  'enrollment-withdrawal audit outcomes preserve exact order');
select pg_temp.eq((select detail->>'evidence_enrollment_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and outcome='revoked'), :'managed_enrollment',
  'the enrollment-withdrawal audit references its durable enrollment evidence');
select pg_temp.eq((select detail->>'evidence_revoked_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and outcome='revoked'),
  (select created_at::text from public.sentinel_managed_enrollment_revocations
   where organization_id=:'maple' and enrollment_id=:'managed_enrollment'),
  'the enrollment-withdrawal audit carries the exact revocation timestamp');
select pg_temp.eq((select detail->>'actor_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and outcome='revoked'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the enrollment-withdrawal audit attributes the administrator by membership evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and actor_role='tenant_admin'), 2,
  'accepted enrollment withdrawals name the tenant-admin actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and actor_role='tenant_member'), 1,
  'the ordinary-member enrollment-withdrawal refusal names the tenant-member actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment'
    and detail::text like '%'||:'ada'||'%'), 0,
  'enrollment-withdrawal audit detail never embeds administrator auth user ids');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and outcome='refused'
    and detail ? 'evidence_revoked_at'), 0,
  'a refused enrollment withdrawal does not invent revocation evidence');
select pg_temp.eq((select detail->>'target_invitation_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='withdrawn'
    and detail->>'revoked_enrollment_id'=:'managed_enrollment'), :'expired_rotation_invitation',
  'enrollment withdrawal audits its rotation-invitation side effect');
select pg_temp.eq((select detail->>'evidence_withdrawn_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'expired_rotation_invitation'),
  (select withdrawn_at::text from public.sentinel_managed_rotation_invitations
   where id=:'expired_rotation_invitation'),
  'the enrollment-withdrawal side-effect audit carries the exact invitation withdrawal timestamp');
select pg_temp.eq((select detail->>'issuer_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'expired_rotation_invitation'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the enrollment-withdrawal side-effect audit attributes the issuer by membership evidence');
select pg_temp.eq(pg_temp.admit_command(:'maple',:'managed_plan',:'managed_command',
  repeat('1',64),repeat('2',64),repeat('3',6746),:'managed_signer_key_fingerprint',
  :'command_issued'::timestamptz,:'command_expires'::timestamptz), null::uuid,
  'revocation supersedes even an exact command admission retry');
set role sentinel_receipt_verifier;
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'managed_command',:'terminal_receipt',
  repeat('8',64),repeat('9',64),'succeeded',repeat('a',6746),:'managed_key_fingerprint',
  :'late_receipted_at'::timestamptz), :'terminal_receipt'::uuid,
  'an already recorded receipt still reconciles after enrollment withdrawal');
select pg_temp.eq(public.sentinel_managed_record_receipt(:'maple',:'post_receipt_command',:'conflicting_receipt',
  repeat('c',64),repeat('d',64),'partial',repeat('e',6746),:'managed_key_fingerprint',
  :'late_receipted_at'::timestamptz), null::uuid,
  'a withdrawn enrollment cannot add new receipt evidence');
reset role;
set role sentinel_enrollment_verifier;
select pg_temp.eq(public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000301',
  :'renewal_device_key_fingerprint',
  repeat('1',64),repeat('2',6746),:'renewal_issued_at'::timestamptz,:'renewal_expires_at'::timestamptz),
  (:'managed_renewal_result')::jsonb,
  'an already recorded renewal still reconciles after enrollment withdrawal');
select pg_temp.eq(public.sentinel_managed_renew_enrollment(:'maple',:'host',:'managed_enrollment',
  '00000000-0000-0000-0000-000000000302',
  :'renewal_device_key_fingerprint',
  repeat('4',64),repeat('5',6746),:'renewal_issued_at'::timestamptz,:'renewal_expires_at'::timestamptz),
  null::jsonb, 'a withdrawn enrollment cannot renew again');

reset role;
select pg_temp.as_user('');

-- Renewal recording is protected machine evidence. Signature bytes remain in
-- the immutable proof row but are not duplicated into audit detail.
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='renewed'), 2,
  'every first enrollment renewal is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='already_renewed'), 3,
  'every exact enrollment-renewal retry is audited as already renewed');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='refused'), 6,
  'every refused enrollment renewal is audited');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment'
    and actor_role='sentinel_enrollment_verifier'), 11,
  'enrollment-renewal audit rows name only the narrow verifier boundary');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment'),
  'refused>refused>refused>renewed>already_renewed>refused>renewed>already_renewed>refused>already_renewed>refused',
  'enrollment-renewal audit outcomes preserve exact order');
select pg_temp.eq((select detail->>'target_enrollment_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='renewed'
    and detail->>'target_renewal_id'='00000000-0000-0000-0000-000000000301'), :'managed_enrollment',
  'the enrollment-renewal audit names its target enrollment');
select pg_temp.eq((select detail->>'evidence_renewal_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='renewed'
    and detail->>'target_renewal_id'='00000000-0000-0000-0000-000000000301'),
  '00000000-0000-0000-0000-000000000301',
  'the enrollment-renewal audit references its durable renewal');
select pg_temp.eq((select detail->>'evidence_recorded_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='renewed'
    and detail->>'target_renewal_id'='00000000-0000-0000-0000-000000000301'),
  (select recorded_at::text from public.sentinel_managed_enrollment_renewals
   where organization_id=:'maple' and id='00000000-0000-0000-0000-000000000301'),
  'the enrollment-renewal audit carries the exact recording timestamp');
select pg_temp.eq((select detail->>'evidence_renewed_through'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='already_renewed'
    and detail->>'target_renewal_id'='00000000-0000-0000-0000-000000000301' order by sequence limit 1),
  (select renewed_through::text from public.sentinel_managed_enrollment_renewals
   where organization_id=:'maple' and id='00000000-0000-0000-0000-000000000301'),
  'the exact renewal retry preserves the original renewed-through evidence');
select pg_temp.eq((select detail->>'provided_device_key_fingerprint'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='renewed'
    and detail->>'target_renewal_id'='00000000-0000-0000-0000-000000000301'),
  :'renewal_device_key_fingerprint',
  'the enrollment-renewal audit carries the device-key fingerprint');
select pg_temp.eq((select detail->>'renewal_digest'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='renewed'
    and detail->>'target_renewal_id'='00000000-0000-0000-0000-000000000301'), repeat('1',64),
  'the enrollment-renewal audit carries the proof digest');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment'
    and (detail ? 'signature_hex' or detail ? 'old_signature_hex' or detail ? 'new_signature_hex')), 0,
  'enrollment-renewal audit detail never duplicates signature bytes');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='refused'
    and detail ? 'evidence_renewal_id'), 0,
  'refused enrollment renewals do not invent renewal evidence');
select pg_temp.eq((select detail->>'evidence_renewed_through'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='renew_enrollment' and outcome='renewed'
    and detail->>'target_renewal_id'='00000000-0000-0000-0000-000000000304'),
  :'protected_renewal_expiry',
  'the no-shortening renewal audit preserves the longer existing lifetime');
set role sentinel_enrollment_verifier;
select pg_temp.eq(public.sentinel_managed_rotate_enrollment_key(:'maple',:'host',:'managed_enrollment',
  :'rotation_invitation','00000000-0000-0000-0000-000000000501',
  :'rotation_old_key_fingerprint',:'rotation_new_key_fingerprint',repeat('a',3968),repeat('b',3968),
  repeat('1',64),:'rotation_token_digest',repeat('2',6746),repeat('3',6746),
  :'rotation_issued_at'::timestamptz,:'rotation_expires_at'::timestamptz),
  (:'managed_rotation_result')::jsonb,
  'an already recorded rotation still reconciles after enrollment withdrawal');
reset role;
select pg_temp.as_user('');

-- Rotation proof admission is protected evidence only. It records the narrow
-- verifier decision without copying keys, signatures or invitation-secret
-- material into immutable detail.
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='rotated'), 1,
  'the accepted enrollment-key rotation is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='already_rotated'), 3,
  'exact enrollment-key rotation retries are audited as already rotated');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='refused'), 7,
  'every refused enrollment-key rotation is audited');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key'
    and actor_role='sentinel_enrollment_verifier'), 11,
  'rotation audit rows name the narrow enrollment-verifier actor');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key'),
  'refused>refused>refused>rotated>already_rotated>refused>refused>refused>already_rotated>refused>already_rotated',
  'rotation audit outcomes preserve exact retry, refusal and withdrawal order');
select pg_temp.eq((select detail->>'target_enrollment_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='rotated'
    and detail->>'target_rotation_id'='00000000-0000-0000-0000-000000000501'), :'managed_enrollment',
  'the rotation audit names its target enrollment');
select pg_temp.eq((select detail->>'target_invitation_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='rotated'
    and detail->>'target_rotation_id'='00000000-0000-0000-0000-000000000501'), :'rotation_invitation',
  'the rotation audit names its target invitation');
select pg_temp.eq((select detail->>'evidence_rotation_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='rotated'
    and detail->>'target_rotation_id'='00000000-0000-0000-0000-000000000501'),
  '00000000-0000-0000-0000-000000000501',
  'the rotation audit references its durable evidence row');
select pg_temp.eq((select detail->>'evidence_rotated_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='rotated'
    and detail->>'target_rotation_id'='00000000-0000-0000-0000-000000000501'),
  (select rotated_at::text from public.sentinel_managed_enrollment_key_rotations
   where organization_id=:'maple' and id='00000000-0000-0000-0000-000000000501'),
  'the rotation audit carries the exact rotation timestamp');
select pg_temp.eq((select detail->>'evidence_new_key_fingerprint'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='already_rotated'
    and detail->>'target_rotation_id'='00000000-0000-0000-0000-000000000501' order by sequence limit 1),
  :'rotation_new_key_fingerprint',
  'the exact rotation retry preserves the installed-key fingerprint evidence');
select pg_temp.eq((select detail->>'old_key_fingerprint'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='rotated'
    and detail->>'target_rotation_id'='00000000-0000-0000-0000-000000000501'),
  :'rotation_old_key_fingerprint',
  'the rotation audit carries the replaced-key fingerprint');
select pg_temp.eq((select detail->>'rotation_digest'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='rotated'
    and detail->>'target_rotation_id'='00000000-0000-0000-0000-000000000501'), repeat('1',64),
  'the rotation audit carries the proof digest');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key'
    and (detail ? 'signature_hex' or detail ? 'old_signature_hex' or detail ? 'new_signature_hex'
      or detail ? 'public_key_hex' or detail ? 'old_public_key_hex' or detail ? 'new_public_key_hex'
      or detail ? 'token' or detail ? 'token_digest')), 0,
  'rotation audit detail never duplicates keys, signatures, secrets or token digests');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='refused'
    and detail ? 'evidence_rotation_id'), 0,
  'refused enrollment-key rotations do not invent rotation evidence');
select pg_temp.eq((select detail->>'target_rotation_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='rotate_enrollment_key' and outcome='already_rotated'
    order by sequence desc limit 1), '00000000-0000-0000-0000-000000000501',
  'the post-withdrawal exact rotation retry preserves the original evidence reference');
select pg_temp.eq((select withdrawn_at is not null and withdrawn_by=:'ada'
    from public.sentinel_managed_rotation_invitations
  where id=:'rotation_back_invitation'), true,
  'enrollment withdrawal withdraws outstanding rotation invitations and preserves its actor');

-- Dispatcher and execution-recheck audit evidence is append-only, tenant-scoped and hash-chained.
-- The rows prove only which database boundary outcomes were recorded; they do
-- not prove network dispatch or execution.
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple'), 229,
  'every dispatcher, execution-recheck, grant-administration, plan-administration and enrollment-lifecycle outcome in the regression is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'), 1,
  'the accepted grant issuance is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='refused'), 8,
  'every refused grant issuance is audited');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_grant' and outcome='revoked'), 1,
  'the first grant revocation is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_grant' and outcome='already_revoked'), 1,
  'the exact revocation retry is audited as already revoked');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_grant' and outcome='refused'), 1,
  'the foreign grant revocation refusal is audited');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_grant','revoke_grant')
    and actor_role='tenant_admin'), 9,
  'grant audit rows performed by owners or admins name the tenant-admin actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_grant','revoke_grant')
    and actor_role='tenant_member'), 1,
  'an ordinary-member grant refusal names the tenant-member actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action in ('issue_grant','revoke_grant')
    and actor_role='authenticated_caller'), 2,
  'foreign grant refusals name only the authenticated-caller actor class');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_grant'),
  'refused>revoked>already_revoked',
  'grant revocation audit outcomes preserve their exact order');
select pg_temp.eq((select detail->>'evidence_grant_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'), :'managed_grant',
  'the issued-grant audit references its durable authority row');
select pg_temp.eq((select detail->>'target_asset_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'), :'host',
  'the issued-grant audit names its target asset');
select pg_temp.eq((select detail->>'target_enrollment_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'), :'managed_enrollment',
  'the issued-grant audit names its target enrollment');
select pg_temp.eq((select detail->>'policy_capability' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'), 'host_firewall',
  'the issued-grant audit names its policy capability');
select pg_temp.eq((select (detail->>'policy_version')::bigint from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'), 1::bigint,
  'the issued-grant audit names its policy version');
select pg_temp.eq((select detail->>'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the issued-grant audit attributes the caller by membership evidence rather than auth user id');
select pg_temp.eq((select detail->>'subject_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the issued-grant audit attributes its subject by membership evidence rather than auth user id');
select pg_temp.eq((select detail ? 'actor_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'), false,
  'the issued-grant audit does not duplicate a direct actor user field');
select pg_temp.eq((select detail::text like '%'||:'ada'||'%' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='issue_grant' and outcome='issued'), false,
  'the issued-grant audit does not embed the caller auth user id');
select pg_temp.eq((select detail ? 'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_grant' and outcome='refused'), false,
  'a foreign caller refusal has no tenant membership attribution');
select pg_temp.eq((select detail->>'evidence_grant_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_grant' and outcome='revoked'), :'managed_grant',
  'the grant-revocation audit references its durable authority evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'), 11,
  'every accepted managed plan creation is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='already_created'), 1,
  'the exact managed plan creation retry is audited as already created');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='refused'), 18,
  'every refused managed plan creation is audited');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and actor_role='tenant_admin'), 28,
  'plan-creation audit rows performed by owners or admins name the tenant-admin actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and actor_role='tenant_member'), 1,
  'an ordinary-member plan-creation refusal names the tenant-member actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and actor_role='authenticated_caller'), 1,
  'a foreign plan-creation refusal names only the authenticated-caller actor class');
select pg_temp.eq((select detail->>'evidence_plan_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_plan',
  'the plan-creation audit references its durable plan row');
select pg_temp.eq((select detail->>'evidence_plan_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='already_created'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_plan',
  'the plan-creation retry audit references the same durable plan row');
select pg_temp.eq((select detail->>'target_asset_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'), :'host',
  'the plan-creation audit names its target asset');
select pg_temp.eq((select detail->>'target_enrollment_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_enrollment',
  'the plan-creation audit names its target enrollment');
select pg_temp.eq((select detail->>'target_grant_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_grant',
  'the plan-creation audit names its target grant');
select pg_temp.eq((select detail->>'parameters_digest' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_parameters_digest',
  'the plan-creation audit names the exact parameter digest');
select pg_temp.eq((select detail->>'policy_capability' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'), 'host_firewall',
  'the plan-creation audit names its policy capability');
select pg_temp.eq((select (detail->>'policy_version')::bigint from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'), 1::bigint,
  'the plan-creation audit names its policy version');
select pg_temp.eq((select detail->>'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the plan-creation audit attributes the caller by membership evidence');
select pg_temp.eq((select detail->>'subject_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the plan-creation audit attributes its actor-subject by membership evidence');
select pg_temp.eq((select detail::text like '%'||:'ada'||'%' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='created'
    and detail->>'target_plan_id'=:'managed_plan'), false,
  'the plan-creation audit does not embed the caller auth user id');
select pg_temp.eq((select detail ? 'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='refused'
    and actor_role='authenticated_caller'), false,
  'a foreign plan-creation refusal has no tenant membership attribution');
select pg_temp.eq((select detail->>'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='create_plan' and outcome='refused'
    and actor_role='tenant_member'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'mia'),
  'an ordinary-member plan-creation refusal attributes membership evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'), 8,
  'every first command admission is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='already_admitted'), 1,
  'the exact command-admission retry is audited as already admitted');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='refused'), 19,
  'every refused command admission is audited');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence) from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command'),
  'refused>refused>refused>refused>refused>refused>admitted>already_admitted>refused>refused>refused>refused>refused>refused>refused>refused>refused>refused>refused>admitted>admitted>admitted>refused>admitted>admitted>admitted>admitted>refused',
  'command-admission audit outcomes preserve their exact order');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and actor_role='sentinel_command_verifier'), 28,
  'command-admission audit rows truthfully name the narrow verifier boundary');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and command_id is not null), 28,
  'command-admission audit rows populate their command evidence reference');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and detail ? 'actor_membership_id'), 0,
  'command-admission audit rows do not invent a human actor for machine admission');
select pg_temp.eq((select detail->>'target_command_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_command',
  'the command-admission audit names its target command');
select pg_temp.eq((select detail->>'target_asset_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'), :'host',
  'the command-admission audit names its target asset');
select pg_temp.eq((select detail->>'target_enrollment_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'), :'managed_enrollment',
  'the command-admission audit names its target enrollment');
select pg_temp.eq((select detail->>'target_grant_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'), :'managed_grant',
  'the command-admission audit names its target grant');
select pg_temp.eq((select detail->>'target_approval_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'), :'managed_approval',
  'the command-admission audit names its target approval');
select pg_temp.eq((select detail->>'subject_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the command-admission audit attributes its plan subject by membership evidence');
select pg_temp.eq((select detail::text like '%'||:'ada'||'%' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'), false,
  'the command-admission audit does not embed the plan actor auth user id');
select pg_temp.eq((select detail->>'command_digest' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'), repeat('2',64),
  'the command-admission audit preserves the command digest');
select pg_temp.eq((select detail->>'signer_key_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'), 'fixture-release-signer',
  'the command-admission audit preserves the signer key identity');
select pg_temp.eq((select detail->>'evidence_admitted_at' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'),
  (select admitted_at::text from public.sentinel_managed_commands
   where organization_id=:'maple' and id=:'managed_command'),
  'the command-admission audit carries exact admission evidence');
select pg_temp.eq((select detail->>'evidence_admitted_at' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='already_admitted'
    and detail->>'target_command_id'=:'managed_command'),
  (select admitted_at::text from public.sentinel_managed_commands
   where organization_id=:'maple' and id=:'managed_command'),
  'the exact command-admission retry preserves the first admission evidence');
select pg_temp.eq((select detail ? 'signature_hex' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='admitted'
    and detail->>'target_command_id'=:'managed_command'), false,
  'the command-admission audit does not duplicate signature bytes');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command' and outcome='refused'
    and detail->>'target_command_id'=:'managed_command'
    and detail ? 'evidence_command_id'), 0,
  'refused command-admission attempts do not invent admission evidence');
select pg_temp.eq((select outcome from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='admit_command'
    and detail->>'target_command_id'=:'managed_command'
    order by sequence desc limit 1), 'refused',
  'revocation still supersedes even an exact command-admission retry');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'), 6,
  'every first device-receipt recording is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='already_recorded'), 5,
  'every exact device-receipt retry is audited as already recorded');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='refused'), 7,
  'every refused device-receipt recording is audited');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence) from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt'),
  'refused>recorded>already_recorded>refused>refused>recorded>already_recorded>recorded>recorded>refused>recorded>recorded>already_recorded>refused>already_recorded>refused>already_recorded>refused',
  'device-receipt audit outcomes preserve their exact order');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and actor_role='sentinel_receipt_verifier'), 18,
  'device-receipt audit rows truthfully name the narrow verifier boundary');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and command_id is not null), 18,
  'device-receipt audit rows populate their command evidence reference');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and detail ? 'actor_membership_id'), 0,
  'device-receipt audit rows do not invent tenant-member actors for machine evidence');
select pg_temp.eq((select detail->>'target_command_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'), :'managed_command',
  'the receipt audit names its target command');
select pg_temp.eq((select detail->>'target_asset_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'), :'host',
  'the receipt audit names its target asset');
select pg_temp.eq((select detail->>'target_enrollment_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'), :'managed_enrollment',
  'the receipt audit names its target enrollment');
select pg_temp.eq((select detail->>'target_plan_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'), :'managed_plan',
  'the receipt audit names its target plan');
select pg_temp.eq((select detail->>'evidence_approval_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'), :'managed_approval',
  'the receipt audit references its approval evidence');
select pg_temp.eq((select detail->>'receipt_outcome' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'), 'partial',
  'the receipt audit preserves the device-claimed outcome');
select pg_temp.eq((select detail->>'target_device_key_fingerprint' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'), :'managed_key_fingerprint',
  'the receipt audit names the enrolled device key fingerprint');
select pg_temp.eq((select detail->>'evidence_recorded_at' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'),
  (select recorded_at::text from public.sentinel_managed_command_receipts
   where organization_id=:'maple' and command_id=:'managed_command' and id=:'progress_receipt'),
  'the receipt audit carries exact database recording evidence');
select pg_temp.eq((select detail->>'evidence_recorded_at' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='already_recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'),
  (select recorded_at::text from public.sentinel_managed_command_receipts
   where organization_id=:'maple' and command_id=:'managed_command' and id=:'progress_receipt'),
  'the exact receipt retry preserves the first database recording evidence');
select pg_temp.eq((select detail ? 'signature_hex' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='recorded'
    and detail->>'target_receipt_id'=:'progress_receipt'), false,
  'the receipt audit does not duplicate signature bytes');
select pg_temp.eq((select detail->>'provided_device_key_fingerprint' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='refused'
    order by sequence limit 1), repeat('b',64),
  'the wrong-key receipt refusal preserves the provided fingerprint as attempt evidence');
select pg_temp.eq((select detail ? 'target_device_key_fingerprint' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='refused'
    order by sequence limit 1), false,
  'the wrong-key receipt refusal does not claim the enrolled fingerprint matched');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='record_receipt' and outcome='refused'
    and detail->>'target_receipt_id'=:'conflicting_receipt'
    and detail->>'target_command_id'=:'managed_command'
    and detail ? 'evidence_receipt_id'), 0,
  'a refused conflicting receipt does not invent receipt evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='cancelled'), 3,
  'every first managed-command cancellation is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='already_cancelled'), 1,
  'the exact command-cancellation retry is audited as already cancelled');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='refused'), 3,
  'foreign, ordinary-member and terminal-outcome command-cancellation refusals are audited');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence) from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command'),
  'refused>refused>cancelled>already_cancelled>cancelled>cancelled>refused',
  'command-cancellation audit outcomes preserve their exact order');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and actor_role='tenant_admin'), 5,
  'administrator command-cancellation audit rows name the tenant-admin actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and actor_role='tenant_member'), 1,
  'the ordinary-member command-cancellation refusal names the tenant-member actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and actor_role='authenticated_caller'), 1,
  'the foreign command-cancellation refusal names only the authenticated-caller actor class');
select pg_temp.eq((select detail->>'target_command_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='cancelled'
    order by sequence limit 1), :'managed_command',
  'the command-cancellation audit names its target command');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and command_id=:'managed_command'), 4,
  'command-cancellation audit rows populate their command evidence reference');
select pg_temp.eq((select detail->>'target_asset_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='cancelled'
    and detail->>'target_command_id'=:'managed_command'), :'host',
  'the command-cancellation audit names its target asset');
select pg_temp.eq((select detail->>'target_enrollment_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='cancelled'
    and detail->>'target_command_id'=:'managed_command'), :'managed_enrollment',
  'the command-cancellation audit names its target enrollment');
select pg_temp.eq((select detail->>'target_plan_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='cancelled'
    and detail->>'target_command_id'=:'managed_command'), :'managed_plan',
  'the command-cancellation audit names its target plan');
select pg_temp.eq((select detail->>'evidence_approval_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='cancelled'
    and detail->>'target_command_id'=:'managed_command'), :'managed_approval',
  'the command-cancellation audit references its approval evidence');
select pg_temp.eq((select detail->>'evidence_cancelled_at' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='cancelled'
    and detail->>'target_command_id'=:'managed_command'),
  (select cancelled_at::text from public.sentinel_managed_command_cancellations
   where organization_id=:'maple' and command_id=:'managed_command'),
  'the command-cancellation audit carries the exact first cancellation timestamp');
select pg_temp.eq((select detail->>'evidence_cancelled_at' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='already_cancelled'
    and detail->>'target_command_id'=:'managed_command'),
  (select cancelled_at::text from public.sentinel_managed_command_cancellations
   where organization_id=:'maple' and command_id=:'managed_command'),
  'the cancellation retry audit preserves the first cancellation timestamp');
select pg_temp.eq((select detail->>'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='cancelled'
    and detail->>'target_command_id'=:'managed_command'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the command-cancellation audit attributes the caller by membership evidence');
select pg_temp.eq((select detail::text like '%'||:'ada'||'%' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='cancelled'
    and detail->>'target_command_id'=:'managed_command'), false,
  'the command-cancellation audit does not embed the caller auth user id');
select pg_temp.eq((select detail ? 'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and actor_role='authenticated_caller'), false,
  'a foreign command-cancellation refusal has no tenant membership attribution');
select pg_temp.eq((select detail ? 'evidence_cancelled_at' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='cancel_command' and outcome='refused'
    and detail->>'target_command_id'=:'post_receipt_command'), false,
  'a terminal-outcome cancellation refusal does not invent cancellation evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='paused'), 3,
  'every first emergency pause is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='already_paused'), 1,
  'the idempotent pause retry is audited as already paused');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='resumed'), 3,
  'every first emergency resume is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='already_resumed'), 1,
  'the idempotent resume retry is audited as already resumed');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='refused'), 2,
  'foreign and ordinary-member emergency-pause refusals are audited');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence) from (
    select outcome,sequence from public.sentinel_managed_audit_events
     where organization_id=:'maple' and action='set_execution_paused'
     order by sequence limit 6) first_six),
  'refused>refused>paused>already_paused>resumed>already_resumed',
  'initial emergency-pause audit outcomes preserve their exact order');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and actor_role='tenant_admin'), 8,
  'emergency-pause audit rows performed by owners or admins name the tenant-admin actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and actor_role='tenant_member'), 1,
  'an ordinary-member emergency-pause refusal names the tenant-member actor class');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and actor_role='authenticated_caller'), 1,
  'a foreign emergency-pause refusal names only the authenticated-caller actor class');
select pg_temp.eq((select detail->>'target_organization_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='paused'
    order by sequence limit 1), :'maple',
  'the emergency-pause audit names its target organization');
select pg_temp.eq((select detail->>'requested_paused' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='paused'
    order by sequence limit 1), 'true',
  'the emergency-pause audit records the requested pause state');
select pg_temp.eq((select detail->>'evidence_paused_at' is not null from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='paused'
    order by sequence limit 1), true,
  'the first emergency-pause audit carries its durable paused-at evidence');
select pg_temp.eq((select count(*)::int from (
    select outcome,detail,lag(detail) over (order by sequence) prior_detail
      from public.sentinel_managed_audit_events
     where organization_id=:'maple' and action='set_execution_paused'
  ) rows where outcome='already_paused'
    and detail->>'evidence_paused_at'=prior_detail->>'evidence_paused_at'), 1,
  'the idempotent pause retry preserves the original paused-at evidence');
select pg_temp.eq((select detail->>'evidence_paused_at' is null and detail->>'previous_paused_at' is not null
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='resumed'
    order by sequence limit 1), true,
  'the emergency-resume audit preserves prior paused-at evidence without inventing a current pause');
select pg_temp.eq((select detail->>'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='paused'
    order by sequence limit 1),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the emergency-pause audit attributes the caller by membership evidence');
select pg_temp.eq((select detail::text like '%'||:'ada'||'%' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and outcome='paused'
    order by sequence limit 1), false,
  'the emergency-pause audit does not embed the caller auth user id');
select pg_temp.eq((select detail ? 'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='set_execution_paused' and actor_role='authenticated_caller'), false,
  'a foreign emergency-pause refusal has no tenant membership attribution');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='reserved_for_review'), 9,
  'every accepted review reservation is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='already_reserved'), 2,
  'the exact review-reservation retry is audited as already reserved');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='refused'), 5,
  'every refused review reservation is audited');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and actor_role='service_role'), 11,
  'review-reservation audit rows truthfully name the current broad service principal');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review'
    and detail->>'target_plan_id'=:'managed_plan'),
  'reserved_for_review>already_reserved>refused',
  'review-reservation audit outcomes preserve exact retry and revocation order');
select pg_temp.eq((select detail->>'evidence_approval_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='reserved_for_review'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_approval',
  'the review-reservation audit references its approval evidence');
select pg_temp.eq((select detail->>'evidence_reservation_plan_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='reserved_for_review'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_plan',
  'the review-reservation audit references its durable reservation key');
select pg_temp.eq((select detail->>'target_asset_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='reserved_for_review'
    and detail->>'target_plan_id'=:'managed_plan'), :'host',
  'the review-reservation audit names its target asset');
select pg_temp.eq((select detail->>'policy_capability' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='reserved_for_review'
    and detail->>'target_plan_id'=:'managed_plan'), 'host_firewall',
  'the review-reservation audit names its policy capability');
select pg_temp.eq((select detail->>'subject_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='reserved_for_review'
    and detail->>'target_plan_id'=:'managed_plan'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the review-reservation audit attributes the plan actor by membership evidence');
select pg_temp.eq((select detail ? 'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='reserved_for_review'
    and detail->>'target_plan_id'=:'managed_plan'), false,
  'the machine review reservation has no tenant-member actor attribution');
select pg_temp.eq((select detail::text like '%'||:'ada'||'%' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='reserve_review' and outcome='reserved_for_review'
    and detail->>'target_plan_id'=:'managed_plan'), false,
  'the review-reservation audit does not embed the plan actor auth user id');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan' and outcome='approved'), 10,
  'every accepted plan approval is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan' and outcome='already_approved'), 2,
  'the exact approval retry is audited as already approved');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan' and outcome='refused'), 3,
  'every refused plan approval is audited');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence) from (
    select outcome,sequence from public.sentinel_managed_audit_events
     where organization_id=:'maple' and action='approve_plan'
     order by sequence limit 5) first_five),
  'refused>refused>approved>already_approved>refused',
  'initial plan-approval audit outcomes preserve their exact order');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_approval' and outcome='withdrawn'), 1,
  'the first approval withdrawal is audited once');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_approval' and outcome='already_withdrawn'), 1,
  'the exact withdrawal retry is audited as already withdrawn');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_approval' and outcome='refused'), 2,
  'foreign and ordinary-member approval-withdrawal refusals are audited');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_approval'),
  'refused>refused>withdrawn>already_withdrawn',
  'approval-withdrawal audit outcomes preserve their exact order');
select pg_temp.eq((select detail->>'evidence_approval_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan' and outcome='approved'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_approval',
  'the approval audit references its durable approval row');
select pg_temp.eq((select detail->>'evidence_approval_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan' and outcome='already_approved'
    and detail->>'target_plan_id'=:'managed_plan'), :'managed_approval',
  'the approval retry audit references the same durable approval row');
select pg_temp.eq((select detail->>'actor_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan' and outcome='approved'
    and detail->>'target_plan_id'=:'managed_plan'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'adam'),
  'the approval audit attributes the approver by membership evidence');
select pg_temp.eq((select detail->>'subject_membership_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan' and outcome='approved'
    and detail->>'target_plan_id'=:'managed_plan'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the approval audit attributes the plan actor by membership evidence');
select pg_temp.eq((select detail::text like '%'||:'adam'||'%' or detail::text like '%'||:'ada'||'%'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan' and outcome='approved'
    and detail->>'target_plan_id'=:'managed_plan'), false,
  'the approval audit does not embed actor or subject auth user ids');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan'
    and detail->>'target_plan_id'=:'withdrawn_plan'),
  'approved>already_approved',
  'the post-withdrawal exact approval retry preserves truthful outcome order');
select pg_temp.eq((select detail->>'evidence_approval_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='approve_plan' and outcome='already_approved'
    and detail->>'target_plan_id'=:'withdrawn_plan'), :'withdrawn_approval',
  'the post-withdrawal approval retry references the original approval evidence');
select pg_temp.eq((select detail->>'evidence_approval_id' from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_approval' and outcome='withdrawn'), :'withdrawn_approval',
  'the withdrawal audit references its withdrawn approval evidence');
select pg_temp.eq((select string_agg(action||':'||outcome,' ' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and command_id=:'rotation_command'
    and action in ('begin_dispatch','recheck_execution','dispatch_work')),
  'recheck_execution:refused dispatch_work:refused recheck_execution:refused begin_dispatch:refused begin_dispatch:claimed begin_dispatch:already_claimed recheck_execution:ready dispatch_work:returned recheck_execution:refused dispatch_work:refused recheck_execution:ready begin_dispatch:already_claimed recheck_execution:refused dispatch_work:refused',
  'the claimed command audit preserves exact dispatcher/execution action order and outcomes');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and actor_role='sentinel_dispatcher'), 26,
  'dispatcher audit rows name only the machine boundary principal');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and actor_role='sentinel_execution_verifier'), 3,
  'execution-recheck audit rows name the separate machine boundary principal');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and command_id=:'dispatch_claimed_cancel_command'
    and actor_role='sentinel_execution_verifier'),
  'ready>refused',
  'the separate execution recheck audit preserves cancellation before-and-after outcomes');
select pg_temp.eq((select count(*)::int from (
    select lag(row_hash) over (order by sequence) as expected, previous_hash
      from public.sentinel_managed_audit_events
     where organization_id=:'maple'
  ) links where coalesce(expected,'') is distinct from coalesce(previous_hash,'')), 0,
  'every managed audit row links to the preceding row hash');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events e
  where e.organization_id=:'maple' and e.row_hash is distinct from
    pg_catalog.encode(extensions.digest(pg_catalog.convert_to(
      'DUTIVA-SENTINEL-MANAGED-AUDIT-V1' || chr(10)
      || e.organization_id::text || chr(10)
      || coalesce(e.command_id::text,'') || chr(10)
      || e.action || chr(10)
      || e.outcome || chr(10)
      || e.actor_role || chr(10)
      || e.detail::text || chr(10)
      || (pg_catalog.floor(extract(epoch from e.created_at) * 1000000)::bigint)::text || chr(10)
      || coalesce(e.previous_hash,'')
    ,'UTF8'),'sha256'),'hex')), 0,
  'every managed audit row hash is canonical and reproducible');
select pg_temp.eq(pg_temp.refused($$update public.sentinel_managed_audit_events set outcome='refused'$$,
  'managed audit events are immutable'), 'refused', 'managed audit rows cannot be rewritten');
select pg_temp.eq(pg_temp.refused($$delete from public.sentinel_managed_audit_events$$,
  'managed audit events are immutable'), 'refused', 'managed audit rows cannot be deleted');
select pg_temp.eq(pg_temp.refused($$truncate public.sentinel_managed_audit_events$$,
  'managed audit events are immutable'), 'refused', 'managed audit rows cannot be truncated');

-- Tenant owners/admins and the dedicated audit exporter can page the same
-- immutable evidence without table access. Ordinary members, foreign members,
-- the dispatcher and broad service role cannot. Exporting is read-only and
-- therefore does not append another audit event.
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_audit_export(:'maple',null,1), null::jsonb,
  'an ordinary member cannot export managed audit evidence');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_audit_export(:'maple',null,1), null::jsonb,
  'a foreign member cannot export managed audit evidence');
select pg_temp.as_user(:'ada');
select public.sentinel_managed_audit_export(:'maple',null,1) as audit_owner_page1 \gset
select pg_temp.eq((:'audit_owner_page1')::jsonb is not null, true,
  'an owner can export the first bounded audit page');
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.sentinel_managed_audit_export(:'maple',null,1), (:'audit_owner_page1')::jsonb,
  'an admin exports the same first audit page as an owner');
select pg_temp.eq(public.sentinel_managed_audit_export(:'maple',-1,1), null::jsonb,
  'a negative audit export cursor is refused');
select pg_temp.eq(public.sentinel_managed_audit_export(:'maple',null,0), null::jsonb,
  'a zero audit export limit is refused');
select pg_temp.eq(public.sentinel_managed_audit_export(:'maple',null,101), null::jsonb,
  'an audit export over the defensive page ceiling is refused');
reset role;
select pg_temp.as_user('');

set role sentinel_audit_exporter;
select public.sentinel_managed_audit_service_export(:'maple',null,1) as audit_exporter_page1 \gset
reset role;
select pg_temp.eq((:'audit_exporter_page1')::jsonb, (:'audit_owner_page1')::jsonb,
  'the dedicated audit exporter reads the same first evidence without membership');
select pg_temp.eq((:'audit_owner_page1')::jsonb->>'export_version', '1',
  'the audit export names its version');
select pg_temp.eq((:'audit_owner_page1')::jsonb->>'hash_domain', 'DUTIVA-SENTINEL-MANAGED-AUDIT-V1',
  'the audit export names the independent hash domain');
select pg_temp.eq((:'audit_owner_page1')::jsonb->>'organization_id', :'maple',
  'the audit export is scoped to the requested tenant');
select pg_temp.eq((:'audit_owner_page1')::jsonb->>'after_sequence', '0',
  'a null audit export cursor starts at the beginning');
select pg_temp.eq((:'audit_owner_page1')::jsonb->>'limit', '1',
  'the audit export reports its exact page bound');
select pg_temp.eq(pg_catalog.jsonb_array_length((:'audit_owner_page1')::jsonb->'rows'), 1,
  'the audit export honors its page bound');
select pg_temp.eq((:'audit_owner_page1')::jsonb->>'has_more', 'true',
  'the first audit export page reports more evidence');
select pg_temp.eq((:'audit_owner_page1')::jsonb->>'next_after_sequence',
  (select pg_catalog.min(sequence)::text from public.sentinel_managed_audit_events where organization_id=:'maple'),
  'the audit export cursor is the exported sequence');
select pg_temp.eq(((:'audit_owner_page1')::jsonb->'rows'->0->>'sequence'),
  (select pg_catalog.min(sequence)::text from public.sentinel_managed_audit_events where organization_id=:'maple'),
  'the first audit export row is the first chain row');
select pg_temp.eq((select string_agg(key,' ' order by key)
  from pg_catalog.jsonb_object_keys(((:'audit_owner_page1')::jsonb->'rows')->0) as keys(key)),
  'action actor_role command_id created_at_epoch_microseconds detail detail_text id organization_id outcome previous_hash row_hash sequence',
  'each audit export row carries exactly the independent verification fields');
select pg_temp.eq((:'audit_owner_page1')::jsonb->'rows'->0->>'detail_text',
  (select detail::text from public.sentinel_managed_audit_events
    where organization_id=:'maple' order by sequence limit 1),
  'the audit export preserves the exact canonical detail text');
set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_audit_export(:'maple',
  ((:'audit_owner_page1')::jsonb->>'next_after_sequence')::bigint,1) as audit_owner_page2 \gset
reset role;
select pg_temp.as_user('');
select pg_temp.eq(((:'audit_owner_page2')::jsonb->'rows'->0->>'sequence'),
  (select ordered.sequence::text from (
     select sequence from public.sentinel_managed_audit_events
      where organization_id=:'maple' order by sequence offset 1 limit 1
   ) ordered),
  'the audit export cursor resumes at the next chain row');
select pg_temp.eq(((:'audit_owner_page2')::jsonb->'rows'->0->>'previous_hash'),
  ((:'audit_owner_page1')::jsonb->'rows'->0->>'row_hash'),
  'sequential exported audit rows preserve the hash-chain link');
set role sentinel_audit_exporter;
select public.sentinel_managed_audit_service_export(:'maple',900000000,100) as audit_empty_page \gset
reset role;
select pg_temp.eq(pg_catalog.jsonb_array_length((:'audit_empty_page')::jsonb->'rows'), 0,
  'an audit export beyond the chain is empty');
select pg_temp.eq((:'audit_empty_page')::jsonb->>'has_more', 'false',
  'an audit export beyond the chain is complete');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple'), 229,
  'audit export does not append or remove evidence');

-- A completeness anchor is the only audit row the machine exporter may write.
-- It is retry-safe while it is still the chain head; once newer evidence
-- exists, another anchor is required so the new head is covered.
set role sentinel_audit_exporter;
select public.sentinel_managed_audit_anchor_export(:'maple') as audit_anchor_first \gset
select public.sentinel_managed_audit_anchor_export(:'maple') as audit_anchor_retry \gset
reset role;
select pg_temp.eq((:'audit_anchor_first')::jsonb->>'anchor_version', '1',
  'the audit anchor names its version');
select pg_temp.eq((:'audit_anchor_first')::jsonb->>'organization_id', :'maple',
  'the audit anchor is scoped to the requested tenant');
select pg_temp.eq((:'audit_anchor_first')::jsonb->>'appended', 'true',
  'the first audit anchor appends a chain row');
select pg_temp.eq((:'audit_anchor_retry')::jsonb->>'appended', 'false',
  'an exact audit-anchor retry does not duplicate the chain head');
select pg_temp.eq((:'audit_anchor_retry')::jsonb->>'sequence',
  (:'audit_anchor_first')::jsonb->>'sequence',
  'an exact audit-anchor retry returns the original anchor sequence');
select pg_temp.eq((:'audit_anchor_retry')::jsonb->>'row_hash',
  (:'audit_anchor_first')::jsonb->>'row_hash',
  'an exact audit-anchor retry returns the original anchor hash');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple'), 230,
  'the retry-safe audit anchor appends exactly one row');
select pg_temp.eq((select string_agg(key,' ' order by key)
  from pg_catalog.jsonb_object_keys((:'audit_anchor_first')::jsonb) as keys(key)),
  'anchor_version appended id organization_id row_hash sequence',
  'the audit anchor result carries exactly its bounded transport fields');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple'
    and sequence=((:'audit_anchor_first')::jsonb->>'sequence')::bigint
    and command_id is null
    and action='anchor_export'
    and outcome='anchored'
    and actor_role='sentinel_audit_exporter'
    and detail=pg_catalog.jsonb_build_object(
      'target_organization_id',:'maple','anchor_version',1)), 1,
  'the audit anchor row is privacy-minimized machine evidence');
select pg_temp.eq((select string_agg(key,' ' order by key)
  from public.sentinel_managed_audit_events e,
       lateral pg_catalog.jsonb_object_keys(e.detail) as keys(key)
  where e.organization_id=:'maple'
    and e.sequence=((:'audit_anchor_first')::jsonb->>'sequence')::bigint
  group by e.sequence),
  'anchor_version target_organization_id',
  'the audit anchor detail contains no actor, secret, key or member identifier');
select pg_temp.eq((select e.previous_hash=(select prior.row_hash
    from public.sentinel_managed_audit_events prior
   where prior.organization_id=:'maple' and prior.sequence<e.sequence
   order by prior.sequence desc limit 1)
  from public.sentinel_managed_audit_events e
  where e.organization_id=:'maple'
    and e.sequence=((:'audit_anchor_first')::jsonb->>'sequence')::bigint), true,
  'the audit anchor links over every prior chain row');

select sentinel_private.sentinel_managed_audit_append(
  :'maple',null,'recheck_execution','refused','sentinel_dispatcher','{}'::jsonb);
set role sentinel_audit_exporter;
select public.sentinel_managed_audit_anchor_export(:'maple') as audit_anchor_newer \gset
reset role;
select pg_temp.eq((:'audit_anchor_newer')::jsonb->>'appended', 'true',
  'newer evidence requires and receives another audit anchor');
select pg_temp.eq((:'audit_anchor_newer')::jsonb->>'sequence' <> (:'audit_anchor_first')::jsonb->>'sequence',
  true, 'the newer audit anchor is a new chain row');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple'), 232,
  'the newer audit anchor appends one row after the intervening evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events e
  join public.sentinel_managed_audit_events prior
    on prior.organization_id=e.organization_id and prior.sequence<e.sequence
  where e.organization_id=:'maple'
    and e.sequence=((:'audit_anchor_newer')::jsonb->>'sequence')::bigint
    and prior.action='recheck_execution'
    and e.previous_hash=prior.row_hash), 1,
  'the newer audit anchor links through the intervening evidence');

-- Audit evidence is intentionally independent of estate cascade deletion. The
-- service exporter can still preserve the row after the organization row is
-- gone; tenant access naturally ends with membership authority.
select '00000000-0000-0000-0000-000000000801'::uuid as audit_orphan_org \gset
insert into public.organizations(id,name) values (:'audit_orphan_org','Audit deletion fixture');
insert into public.organization_members(organization_id,user_id,role)
  values (:'audit_orphan_org',:'ada','owner');
select sentinel_private.sentinel_managed_audit_append(
  :'audit_orphan_org',null,'recheck_execution','refused','sentinel_dispatcher','{}'::jsonb);
delete from public.organizations where id=:'audit_orphan_org';
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_audit_export(:'audit_orphan_org',null,10), null::jsonb,
  'tenant audit export closes when estate deletion removes membership authority');
reset role;
select pg_temp.as_user('');
set role sentinel_audit_exporter;
select public.sentinel_managed_audit_service_export(:'audit_orphan_org',null,10) as audit_orphan_page \gset
reset role;
select pg_temp.eq(pg_catalog.jsonb_array_length((:'audit_orphan_page')::jsonb->'rows'), 1,
  'audit evidence survives estate cascade deletion for independent service export');
select pg_temp.eq(((:'audit_orphan_page')::jsonb->'rows'->0->>'previous_hash') is null, true,
  'the deleted-estate audit fixture starts its own hash chain');

-- A malformed anchor-like head cannot suppress a valid completeness anchor.
-- Direct fixture insertion is artificial strict-schema hardening; legitimate
-- RPC callers cannot write audit rows directly.
select sentinel_private.sentinel_managed_audit_append(
  :'audit_orphan_org',null,'anchor_export','anchored','sentinel_audit_exporter','{}'::jsonb);
set role sentinel_audit_exporter;
select public.sentinel_managed_audit_anchor_export(:'audit_orphan_org') as audit_anchor_repair \gset
select public.sentinel_managed_audit_anchor_export(:'audit_orphan_org') as audit_anchor_repair_retry \gset
reset role;
select pg_temp.eq((:'audit_anchor_repair')::jsonb->>'appended', 'true',
  'a malformed anchor-like chain head is not accepted as completeness evidence');
select pg_temp.eq((:'audit_anchor_repair_retry')::jsonb->>'appended', 'false',
  'the repaired audit anchor is itself retry-safe');
select pg_temp.eq((:'audit_anchor_repair_retry')::jsonb->>'row_hash',
  (:'audit_anchor_repair')::jsonb->>'row_hash',
  'the repaired audit-anchor retry returns the same row');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'audit_orphan_org'
    and action='anchor_export'
    and detail=pg_catalog.jsonb_build_object(
      'target_organization_id',:'audit_orphan_org','anchor_version',1)), 1,
  'the malformed anchor-like row is covered by exactly one valid anchor');

-- Explicit managed-asset offboarding is terminal database authority reduction:
-- it archives the asset, withdraws outstanding invitations and revokes active
-- enrollments atomically. It remains evidence only, not proof of uninstall,
-- recovery, delivery, stop/rollback or execution.
select pg_temp.eq(has_table_privilege('authenticated','public.sentinel_managed_asset_offboardings','SELECT,INSERT,UPDATE,DELETE'),
  false, 'members have no direct offboarding-evidence table privilege');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_asset_offboardings','SELECT,INSERT,UPDATE,DELETE'),
  false, 'the broad service role has no direct offboarding-evidence table privilege');
set role service_role;
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'maple','host','198.51.100.183',:'ada') returning id as audit_atomic_offboard_host \gset
reset role;
select pg_temp.as_user('');
create trigger sentinel_managed_audit_events_test_block
  before insert on public.sentinel_managed_audit_events
  for each row execute function sentinel_private.sentinel_managed_audit_immutable();
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_managed_offboard_asset(%L,%L)',
  :'maple', :'audit_atomic_offboard_host'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses managed-asset offboarding');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_asset_offboardings
  where organization_id=:'maple' and asset_id=:'audit_atomic_offboard_host'), 0,
  'an audit-writer failure rolls back offboarding evidence');
select pg_temp.eq((select archived_at is null from public.sentinel_assets
  where organization_id=:'maple' and id=:'audit_atomic_offboard_host'), true,
  'an audit-writer failure rolls back offboarding archival');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='offboard_asset'
    and detail->>'target_asset_id'=:'audit_atomic_offboard_host'), 0,
  'an audit-writer failure leaves no partial offboarding audit row');
drop trigger sentinel_managed_audit_events_test_block on public.sentinel_managed_audit_events;

set role service_role;
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'maple','host','198.51.100.184',:'ada') returning id as offboard_host \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select (i->>'invitation') as offboard_invitation,
  encode(extensions.digest(convert_to(i->>'token','UTF8'),'sha256'),'hex') as offboard_token_digest
  from (select public.sentinel_managed_invite(:'maple',:'offboard_host') i) s \gset
reset role;
select pg_temp.as_user('');
select public.sentinel_managed_consume_invite(:'maple',:'offboard_host',:'offboard_invitation',
  :'offboard_token_digest',repeat('f0',1984)) as offboard_enrollment \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select (i->>'invitation') as offboard_open_invitation
  from (select public.sentinel_managed_invite(:'maple',:'offboard_host') i) s \gset
select (i->>'invitation') as offboard_rotation_invitation
  from (select public.sentinel_managed_invite_rotation(:'maple',:'offboard_host',:'offboard_enrollment') i) s \gset
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_offboard_asset(:'maple',:'offboard_host'),
  false, 'an ordinary member cannot offboard a managed asset');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_offboard_asset(:'maple',:'offboard_host'),
  false, 'a foreign caller cannot offboard a managed asset');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_offboard_asset(:'maple',:'offboard_host'),
  true, 'an owner offboards a managed asset');
reset role;
select pg_temp.as_user('');
select created_at as offboard_first_at from public.sentinel_managed_asset_offboardings
  where organization_id=:'maple' and asset_id=:'offboard_host' \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_offboard_asset(:'maple',:'offboard_host'),
  true, 'managed-asset offboarding is retry-safe');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_asset_offboardings
  where organization_id=:'maple' and asset_id=:'offboard_host'), 1,
  'offboarding preserves one immutable evidence row');
select pg_temp.eq((select created_at=:'offboard_first_at'::timestamptz
  from public.sentinel_managed_asset_offboardings
  where organization_id=:'maple' and asset_id=:'offboard_host'), true,
  'the offboarding retry preserves the first timestamp');
select pg_temp.eq((select offboarded_by_membership::text from public.sentinel_managed_asset_offboardings
  where organization_id=:'maple' and asset_id=:'offboard_host'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'offboarding evidence attributes the administrator by membership row');
select pg_temp.eq((select archived_at is not null from public.sentinel_assets
  where organization_id=:'maple' and id=:'offboard_host'), true,
  'offboarding archives the managed asset');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'offboard_host'))->>'offboarded',
  'true', 'managed status reports terminal offboarding');
select pg_temp.eq((public.sentinel_managed_enrollment_status(:'maple',:'offboard_host'))->>'enrollable',
  'false', 'an offboarded asset is not enrollable');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_revocations
  where organization_id=:'maple' and asset_id=:'offboard_host'
    and enrollment_id=:'offboard_enrollment'), 1,
  'offboarding revokes the asset enrollment once');
select pg_temp.eq((select withdrawn_at is not null and withdrawn_by=:'ada'
  from public.sentinel_managed_invitations where id=:'offboard_open_invitation'), true,
  'offboarding withdraws the outstanding enrollment invitation');
select pg_temp.eq((select withdrawn_at is not null and withdrawn_by=:'ada'
  from public.sentinel_managed_rotation_invitations where id=:'offboard_rotation_invitation'), true,
  'offboarding withdraws the outstanding rotation invitation');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_assets set archived_at=null where organization_id=%L and id=%L',
  :'maple',:'offboard_host'), '23514'), 'refused',
  'an offboarded managed asset cannot be unarchived');
select pg_temp.eq((select archived_at is not null from public.sentinel_assets
  where organization_id=:'maple' and id=:'offboard_host'), true,
  'the terminal offboarding archive marker remains');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_invite(:'maple',:'offboard_host'), null::jsonb,
  'an offboarded asset cannot receive another enrollment invitation');
select pg_temp.eq(public.sentinel_managed_invite_rotation(:'maple',:'offboard_host',:'offboard_enrollment'),
  null::jsonb, 'an offboarded enrollment cannot receive another rotation invitation');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select string_agg(outcome,'>' order by sequence)
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='offboard_asset'
    and detail->>'target_asset_id'=:'offboard_host'),
  'refused>refused>offboarded>already_offboarded',
  'offboarding audit outcomes preserve exact order');
select pg_temp.eq((select detail->>'evidence_offboarded_at'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='offboard_asset' and outcome='offboarded'
    and detail->>'target_asset_id'=:'offboard_host'),
  :'offboard_first_at',
  'the offboarding audit carries the exact evidence timestamp');
select pg_temp.eq((select detail->>'actor_membership_id'
  from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='offboard_asset' and outcome='offboarded'
    and detail->>'target_asset_id'=:'offboard_host'),
  (select id::text from public.organization_members where organization_id=:'maple' and user_id=:'ada'),
  'the offboarding audit attributes the administrator by membership evidence');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='offboard_asset'
    and detail::text like '%'||:'ada'||'%'), 0,
  'offboarding audit detail never embeds administrator auth user ids');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='revoke_enrollment' and outcome='revoked'
    and detail->>'target_enrollment_id'=:'offboard_enrollment'
    and detail->>'offboarded_asset_id'=:'offboard_host'), 1,
  'offboarding audits its enrollment-revocation side effect');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'offboard_open_invitation'
    and detail->>'offboarded_asset_id'=:'offboard_host'), 1,
  'offboarding audits its enrollment-invitation withdrawal side effect');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'maple' and action='withdraw_rotation_invitation' and outcome='withdrawn'
    and detail->>'target_invitation_id'=:'offboard_rotation_invitation'
    and detail->>'offboarded_asset_id'=:'offboard_host'), 1,
  'offboarding audits its rotation-invitation withdrawal side effect');
