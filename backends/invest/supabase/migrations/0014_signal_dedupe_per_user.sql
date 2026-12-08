-- 0014_signal_dedupe_per_user — signal dedupe keys are unique per holder,
-- not globally. The 0002 index keyed dedupe_key alone and the engine
-- upserts on it, so two holders minting the same key would collide and
-- the upsert would rewrite the existing row's user_id onto the other
-- holder. Keys are stable identities within one book; the index now says so.
--
-- The old index guaranteed global uniqueness, so every stored row already
-- satisfies the narrower (user_id, dedupe_key) constraint.

begin;

create unique index if not exists invest_signals_user_dedupe_idx
  on public.invest_signals (user_id, dedupe_key);

drop index if exists public.invest_signals_dedupe_idx;

commit;
