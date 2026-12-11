-- Read-only inventory of the wrong-product portal residue still present in
-- the HR project after migration 0263. Run with the project's Postgres
-- connection string, never with a client key:
--
--   psql "$SUPABASE_DB_URL" -X -q -A -t -f scripts/legacy_inventory.sql
--
-- The JSON answer drives the archive/export/delete decision; this script
-- changes nothing. Timestamps are best-effort because the legacy tables do
-- not share one audit column shape.

create temporary table if not exists legacy_inventory (
  table_name text primary key,
  present boolean not null,
  row_count bigint,
  oldest_at timestamptz,
  newest_at timestamptz,
  note text
) on commit drop;

do $$
declare
  t text;
  ts_col text;
  n bigint;
  first_at timestamptz;
  last_at timestamptz;
begin
  foreach t in array array[
    'health_chat_messages',
    'invest_theses',
    'pr_feeds',
    'pr_connections',
    'health_habits',
    'health_habit_logs',
    'invest_benchmark_marks',
    'pr_chat_messages',
    'pr_geo_prompts',
    'invest_memories',
    'invest_goals',
    'invest_scan_items',
    'invest_order_fills',
    'invest_stress_scenarios',
    'invest_recurring_contributions',
    'invest_chat_threads',
    'health_chat_threads',
    'pr_chat_threads',
    'invest_chat_messages',
    'invest_watchlist',
    'invest_market_news',
    'invest_book_snapshots',
    'invest_cash_events',
    'invest_access',
    'invest_accounts',
    'invest_positions',
    'invest_market_snapshots',
    'invest_strategies',
    'invest_signals',
    'invest_orders',
    'invest_bot_runs',
    'invest_user_profile',
    'health_memories',
    'pr_access',
    'pr_campaigns',
    'pr_content_items',
    'pr_media_contacts',
    'pr_keywords',
    'pr_mentions',
    'health_access',
    'health_checkins',
    'health_journal_entries',
    'invest_notification_prefs',
    'invest_news_source_mutes'
  ] loop
    if to_regclass('public.' || t) is null then
      insert into legacy_inventory (table_name, present, note)
      values (t, false, 'table absent')
      on conflict (table_name) do nothing;
      continue;
    end if;

    select c.column_name into ts_col
    from information_schema.columns c
    where c.table_schema = 'public'
      and c.table_name = t
      and c.column_name in ('created_at', 'updated_at', 'published_at', 'filled_at', 'mark_date', 'entry_date', 'checkin_date')
    order by case c.column_name
      when 'created_at' then 1
      when 'updated_at' then 2
      when 'published_at' then 3
      when 'filled_at' then 4
      when 'mark_date' then 5
      when 'entry_date' then 6
      when 'checkin_date' then 7
    end
    limit 1;

    execute format('select count(*) from public.%I', t) into n;
    first_at := null;
    last_at := null;
    if ts_col is not null then
      execute format('select min(%I), max(%I) from public.%I', ts_col, ts_col, t)
        into first_at, last_at;
    end if;

    insert into legacy_inventory (table_name, present, row_count, oldest_at, newest_at, note)
    values (t, true, n, first_at, last_at, case when ts_col is null then 'no timestamp column inventoried' else 'timestamp column: ' || ts_col end)
    on conflict (table_name) do nothing;
  end loop;
end
$$;

select jsonb_pretty(jsonb_agg(to_jsonb(i) order by i.table_name))
from legacy_inventory i;
