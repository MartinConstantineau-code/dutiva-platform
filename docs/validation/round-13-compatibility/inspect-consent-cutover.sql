-- Read-only schema inventory, not an activation script. Run only with
-- authorized access to a disposable migrated database or approved catalog
-- inspection. No member rows or credential values are selected.
begin read only;
-- Relevant tables, RLS, and owners.
select n.nspname as schema_name,c.relname,c.relrowsecurity,c.relforcerowsecurity,
       pg_get_userbyid(c.relowner) as owner_role
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public'
  and c.relname in ('invest_memory_items','portal_memory_items','invest_memories','portal_mira_memories',
    'invest_memory_consent_epoch','portal_memory_consent_epoch',
    'invest_memory_consent_receipts','portal_memory_consent_receipts')
order by c.relname;

-- Effective table and column grants, including inherited/PUBLIC privileges.
select r.rolname,c.relname,
       has_table_privilege(r.oid,c.oid,'INSERT') as can_insert,
       has_table_privilege(r.oid,c.oid,'UPDATE') as can_update,
       has_table_privilege(r.oid,c.oid,'DELETE') as can_delete
from pg_roles r cross join pg_class c join pg_namespace n on n.oid=c.relnamespace
where r.rolname in ('anon','authenticated','service_role') and n.nspname='public'
  and c.relname in ('invest_memory_items','portal_memory_items','invest_memories','portal_mira_memories',
    'invest_memory_consent_epoch','portal_memory_consent_epoch',
    'invest_memory_consent_receipts','portal_memory_consent_receipts')
order by c.relname,r.rolname;
select r.rolname,c.relname,a.attname,
       has_column_privilege(r.oid,c.oid,a.attnum,'INSERT') as can_insert,
       has_column_privilege(r.oid,c.oid,a.attnum,'UPDATE') as can_update
from pg_roles r cross join pg_class c join pg_namespace n on n.oid=c.relnamespace
join pg_attribute a on a.attrelid=c.oid
where r.rolname in ('anon','authenticated','service_role') and n.nspname='public'
  and c.relname in ('invest_memory_items','portal_memory_items','invest_memories','portal_mira_memories')
  and a.attnum>0 and not a.attisdropped
order by c.relname,r.rolname,a.attnum;

-- Policies and active triggers, including legacy mirror dependencies.
select schemaname,tablename,policyname,roles,cmd,qual,with_check
from pg_policies where schemaname='public'
  and tablename in ('invest_memory_items','portal_memory_items','invest_memories','portal_mira_memories',
    'invest_memory_consent_epoch','portal_memory_consent_epoch',
    'invest_memory_consent_receipts','portal_memory_consent_receipts')
order by tablename,policyname;
select c.relname,t.tgname,t.tgenabled,p.proname as function_name,p.prosecdef,
       pg_get_triggerdef(t.oid) as trigger_definition
from pg_trigger t join pg_class c on c.oid=t.tgrelid
join pg_namespace n on n.oid=c.relnamespace join pg_proc p on p.oid=t.tgfoid
where n.nspname='public' and not t.tgisinternal
  and c.relname in ('invest_memory_items','portal_memory_items','invest_memories','portal_mira_memories')
order by c.relname,t.tgname;

-- Identify RPC overloads, security-definer properties and actual execution
-- privileges, including PUBLIC-derived grants. No function body is printed.
select p.proname,pg_get_function_identity_arguments(p.oid) as arguments,p.prosecdef,
       r.rolname,has_function_privilege(r.oid,p.oid,'EXECUTE') as can_execute
from pg_proc p join pg_namespace n on n.oid=p.pronamespace cross join pg_roles r
where n.nspname='public' and r.rolname in ('anon','authenticated','service_role')
  and (p.proname like 'invest_memory_%' or p.proname like 'portal_memory_%'
       or p.proname like 'invest_memories_mirror%' or p.proname like 'portal_mira_memories_mirror%')
order by p.proname,arguments,r.rolname;
rollback;
