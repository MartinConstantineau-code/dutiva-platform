-- journal_sync_race setup — test-only timing instrumentation and rows for
-- real concurrent admissions. The pause trigger changes timing only; it never
-- changes the write's facts.

set client_min_messages = warning;

insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000c1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

insert into public.portal_journal_entries
  (id, user_id, body, created_at, updated_at) values
  ('00000000-0000-4000-8000-000000000313',
   '00000000-0000-4000-8000-0000000000c1',
   'race-initial',
   '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z');

create or replace function public.test_journal_sync_pause()
returns trigger
language plpgsql
as $$
begin
  if (tg_op in ('INSERT', 'UPDATE') and new.body like 'race-%')
    or (tg_op = 'DELETE' and old.body like 'race-%') then
    perform pg_sleep(0.2);
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

drop trigger if exists test_journal_sync_pause on public.portal_journal_entries;
create trigger test_journal_sync_pause
  before insert or update or delete on public.portal_journal_entries
  for each row execute function public.test_journal_sync_pause();
