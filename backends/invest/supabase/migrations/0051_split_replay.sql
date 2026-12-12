-- 0051_split_replay — a split retry is a receipt, never a second split.
-- A split has no ledger row of its own. The position carries the operation
-- key that last moved it; invest-bot derives that key from the split's
-- account, symbol, ratio and recording day when the caller does not supply
-- one. Seeing the same key means the first write already landed.
begin;

alter table public.invest_positions
  add column if not exists last_split_op_id uuid;

commit;
