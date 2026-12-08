-- Break glass (docs/CHARTER.md A8.4, D38): a guardrail pass logs its own
-- invest_decisions row — kind 'override' like the out-of-plan one, with
-- the guardrail's key on the row so the log, CH18 and the monthly cap can
-- tell a guardrail pass from a plan override.
--
-- The pair (user_id, order_id, guardrail) is unique where order_id is
-- set: a retried execute can't write the same pass twice, and a monthly
-- cap can't be consumed twice by one trade.
--
-- 'override' rows without a guardrail keep guardrail = null: one column
-- reads "what kind of pass this was", null = the plan itself.

alter table public.invest_decisions
  add column if not exists guardrail text;

comment on column public.invest_decisions.guardrail is
  'A8.4 break-glass pass: the guardrail key (monthly_limit | momentum | momentum_unknown | headline | quiet_hours). Null on a plain out-of-plan override or a review row.';

create unique index if not exists invest_decisions_order_guardrail_uq
  on public.invest_decisions (user_id, order_id, coalesce(guardrail, ''))
  where order_id is not null;
