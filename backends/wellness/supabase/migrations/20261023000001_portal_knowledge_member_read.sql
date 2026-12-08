-- Local-first parity: portal_knowledge is curated product content —
-- the same trust class as portal_exercises (members read, staff write).
-- The mira migration's own header said "members read", but the select
-- policy never landed; server-side assembly didn't need it. Local-mode
-- context assembly does — grant authenticated read like exercises.

create policy portal_knowledge_select_member
  on public.portal_knowledge for select to authenticated
  using (true);
