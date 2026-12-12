-- Close the retired Invest, Wellness and PR portal residue to product
-- members. Those portals now live in separate Supabase projects and their
-- jobs/functions in this project were retired by 0263, yet every signup
-- still wrote access rows here through auth triggers and any signed-in HR
-- member who knew the old table names could query their own cross-product
-- rows through this project's REST API. That is precisely the boundary the
-- platform forbids.
--
-- This migration is deliberately non-destructive: rows remain available to
-- the service role for a separately approved inventory, archive and erasure
-- plan. It removes the members' API path and stops new residue from being
-- written. Dropping the tables themselves requires the row-count/retention
-- decision recorded in the platform audit and is not safe to infer from
-- source alone.
--
-- Rollback: restore the three auth triggers from 0181/0193/0194 and the
-- per-table authenticated grants from the legacy portal migrations.

drop trigger if exists invest_access_owner_signup on auth.users;
drop trigger if exists health_access_dutiva_staff on auth.users;
drop trigger if exists pr_access_dutiva_staff on auth.users;
drop function if exists public._invest_grant_owner_access();
drop function if exists public._health_grant_dutiva_staff();
drop function if exists public._pr_grant_dutiva_staff();

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'health_access',
    'health_chat_messages',
    'health_chat_threads',
    'health_checkins',
    'health_habit_logs',
    'health_habits',
    'health_journal_entries',
    'health_memories',
    'invest_access',
    'invest_accounts',
    'invest_benchmark_marks',
    'invest_book_snapshots',
    'invest_bot_runs',
    'invest_cash_events',
    'invest_chat_messages',
    'invest_chat_threads',
    'invest_goals',
    'invest_market_news',
    'invest_market_snapshots',
    'invest_memories',
    'invest_news_source_mutes',
    'invest_notification_prefs',
    'invest_order_fills',
    'invest_orders',
    'invest_positions',
    'invest_recurring_contributions',
    'invest_scan_items',
    'invest_signals',
    'invest_strategies',
    'invest_stress_scenarios',
    'invest_theses',
    'invest_user_profile',
    'invest_watchlist',
    'pr_access',
    'pr_campaigns',
    'pr_chat_messages',
    'pr_chat_threads',
    'pr_connections',
    'pr_content_items',
    'pr_feeds',
    'pr_geo_prompts',
    'pr_keywords',
    'pr_media_contacts',
    'pr_mentions'
  ] loop
    execute format(
      'revoke all on table public.%I from anon, authenticated',
      v_table
    );
    execute format(
      'grant all on table public.%I to service_role',
      v_table
    );
  end loop;
end $$;

revoke all on function public.invest_wipe_account() from public, anon, authenticated;
revoke all on function public.pr_keyword_check(uuid, integer) from public, anon, authenticated;
