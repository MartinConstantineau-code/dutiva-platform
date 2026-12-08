-- 0022_rls_once_per_query — the same rules, checked once per query.
--
-- Written bare, auth.uid() and invest_has_access() run again for every row a
-- query looks at, and the access check is a lookup of its own. Wrapped in a
-- select, Postgres runs each once and reuses the answer. Who may read or write
-- what doesn't change: every expression below is the live policy's, wrapped.
--
-- The indexes cover foreign keys with none. They help the user_id filter every
-- personal read makes, and deleting an account or a thread.

begin;

alter policy agent_suggestions_self on public.agent_suggestions
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy fx_rates_read on public.fx_rates
  using ((select invest_has_access()));
alter policy invest_access_self on public.invest_access
  using ((select auth.uid()) = user_id);
alter policy invest_accounts_self on public.invest_accounts
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy benchmark_marks_read on public.invest_benchmark_marks
  using ((select invest_has_access()));
alter policy invest_book_snapshots_self on public.invest_book_snapshots
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_bot_runs_self on public.invest_bot_runs
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_cash_events_self on public.invest_cash_events
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_chat_attachments_self on public.invest_chat_attachments
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_chat_messages_self on public.invest_chat_messages
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_chat_threads_self on public.invest_chat_threads
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_check_answers_self on public.invest_check_answers
  using (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_goals_self on public.invest_goals
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy market_news_read on public.invest_market_news
  using ((select invest_has_access()));
alter policy snapshots_manual_delete on public.invest_market_snapshots
  using ((source = 'manual'::text) AND ((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy snapshots_manual_insert on public.invest_market_snapshots
  with check ((source = 'manual'::text) AND ((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy snapshots_manual_update on public.invest_market_snapshots
  using ((source = 'manual'::text) AND ((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check ((source = 'manual'::text) AND ((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy snapshots_read on public.invest_market_snapshots
  using ((select invest_has_access()) AND ((source <> 'manual'::text) OR ((select auth.uid()) = user_id)));
alter policy invest_memories_self on public.invest_memories
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_news_source_mutes_self on public.invest_news_source_mutes
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_order_fills_self on public.invest_order_fills
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_orders_self on public.invest_orders
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_positions_self on public.invest_positions
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_recurring_contributions_self on public.invest_recurring_contributions
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_scan_items_self on public.invest_scan_items
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_signals_self on public.invest_signals
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_strategies_self on public.invest_strategies
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_stress_scenarios_self on public.invest_stress_scenarios
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_theses_self on public.invest_theses
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_thesis_events_self on public.invest_thesis_events
  using (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_user_profile_self on public.invest_user_profile
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy invest_watchlist_self on public.invest_watchlist
  using (((select auth.uid()) = user_id) AND (select invest_has_access()))
  with check (((select auth.uid()) = user_id) AND (select invest_has_access()));
alter policy profiles_self on public.profiles
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create index if not exists ai_model_routes_provider_idx on public.ai_model_routes (provider_id);
create index if not exists invest_accounts_user_idx on public.invest_accounts (user_id);
create index if not exists invest_book_snapshots_account_idx on public.invest_book_snapshots (account_id);
create index if not exists invest_cash_events_account_idx on public.invest_cash_events (account_id);
create index if not exists invest_cash_events_user_idx on public.invest_cash_events (user_id);
create index if not exists invest_chat_attachments_message_idx on public.invest_chat_attachments (message_id);
create index if not exists invest_chat_attachments_user_idx on public.invest_chat_attachments (user_id);
create index if not exists invest_chat_messages_user_idx on public.invest_chat_messages (user_id);
create index if not exists invest_chat_threads_user_idx on public.invest_chat_threads (user_id);
create index if not exists invest_goals_user_idx on public.invest_goals (user_id);
create index if not exists invest_memories_user_idx on public.invest_memories (user_id);
create index if not exists invest_order_fills_user_idx on public.invest_order_fills (user_id);
create index if not exists invest_orders_account_idx on public.invest_orders (account_id);
create index if not exists invest_positions_user_idx on public.invest_positions (user_id);
create index if not exists invest_recurring_contributions_account_idx on public.invest_recurring_contributions (account_id);
create index if not exists invest_recurring_contributions_user_idx on public.invest_recurring_contributions (user_id);
create index if not exists invest_scan_items_user_idx on public.invest_scan_items (user_id);
create index if not exists invest_signals_strategy_idx on public.invest_signals (strategy_id);
create index if not exists invest_strategies_user_idx on public.invest_strategies (user_id);
create index if not exists invest_stress_scenarios_user_idx on public.invest_stress_scenarios (user_id);

commit;
