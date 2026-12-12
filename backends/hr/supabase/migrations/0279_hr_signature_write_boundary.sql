/* 0279_hr_signature_write_boundary.sql
   The signature envelope is one server transaction. Migration 0270 added the
   transactional RPC, but the older direct insert/update policies still let a
   signed-in client write half an envelope around it. The canonical product
   sends through the RPC and voids through void_hr_document_signature; service
   functions act as service_role, and the public token RPCs are security
   definer. Direct client writes are therefore compatibility surface, not
   product need, and they are closed while reads remain org-scoped. */

alter table public.hr_document_signatures enable row level security;
alter table public.hr_document_recipients enable row level security;

drop policy if exists "Org admins can insert document signatures"
  on public.hr_document_signatures;
drop policy if exists "Org can update document signatures"
  on public.hr_document_signatures;
drop policy if exists "Org admins can insert document recipients"
  on public.hr_document_recipients;
drop policy if exists "Org can update document recipients"
  on public.hr_document_recipients;
