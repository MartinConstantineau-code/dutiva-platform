-- 0017_thesis_fr — a holder's reason for owning something, in French too
-- (docs/EXPERIENCE.md D11). French readers saw English reasons; Tally now
-- drafts both and accept stores both. Editing the English text clears the
-- French one in the same write, so French never shows a reason the holder
-- has since changed — it falls back to the current English until redrafted.
-- Not audited separately: it is the same reason, and the English edit is
-- already logged.

begin;

alter table public.invest_theses add column if not exists thesis_fr text;

create or replace function public.invest_thesis_fr_follows()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.thesis is distinct from old.thesis
     and new.thesis_fr is not distinct from old.thesis_fr then
    new.thesis_fr := null;
  end if;
  return new;
end $$;

drop trigger if exists invest_theses_fr_follows on public.invest_theses;
create trigger invest_theses_fr_follows
  before update on public.invest_theses
  for each row execute function public.invest_thesis_fr_follows();

commit;
