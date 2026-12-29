#!/usr/bin/env python3
"""Static boundary regression check for the HR backend.

The invest_*, health_* and pr_* tables below are the known legacy residue
inventoried after migration 0263, plus the unprefixed notification-preference
table and notification log whose constraints serve only those retired portals
(pr_coverage, pr_coverage_alert, health_streak_risk and
health_checkin_reminder are the only notification kinds ever permitted -
0196/0198/0227 - and no HR edge function or client references either table). No new table
with those product prefixes may be added to the HR schema: new product data
belongs in that product's own Supabase project. The retired portals also stay
unscheduled: no post-0263 migration may reintroduce their cron jobs, trigger
helpers or edge endpoints, and their edge-function directories may not return.
Exits 1 and names the offending migration or directory when one appears.
"""

from pathlib import Path
import re
import sys

KNOWN = set("""health_chat_messages\ninvest_theses\npr_feeds\npr_connections\nhealth_habits\nhealth_habit_logs\ninvest_benchmark_marks\npr_chat_messages\npr_geo_prompts\ninvest_memories\ninvest_goals\ninvest_scan_items\ninvest_order_fills\ninvest_stress_scenarios\ninvest_recurring_contributions\ninvest_chat_threads\nhealth_chat_threads\npr_chat_threads\ninvest_chat_messages\ninvest_watchlist\ninvest_market_news\ninvest_book_snapshots\ninvest_cash_events\ninvest_access\ninvest_accounts\ninvest_positions\ninvest_market_snapshots\ninvest_strategies\ninvest_signals\ninvest_orders\ninvest_bot_runs\ninvest_user_profile\nhealth_memories\npr_access\npr_campaigns\npr_content_items\npr_media_contacts\npr_keywords\npr_mentions\nhealth_access\nhealth_checkins\nhealth_journal_entries\ninvest_notification_prefs\ninvest_news_source_mutes\nportal_notification_prefs\nnotification_log""".splitlines())

ROOT = Path(__file__).resolve().parents[1]
PATTERN = re.compile(
    r"create\s+table\s+(?:if\s+not\s+exists\s+)?(?:public\.)?((?:invest|health|pr)_[a-zA-Z0-9_]+)",
    re.IGNORECASE,
)
RETIREMENT_MIGRATION = 263
LEGACY_JOBS = {
    "invest-bot-daily",
    "invest-bot-midday",
    "invest-market-sync-daily",
    "invest-market-sync-hour-news",
    "invest-market-sync-quarter-hour",
    "health-streak-notify",
    "pr-mentions-sync",
    "pr-geo-check",
}
LEGACY_TRIGGER_HELPERS = {
    "trigger_invest_bot",
    "trigger_invest_market_sync",
    "trigger_health_streak_notify",
    "trigger_pr_mentions_sync",
    "trigger_pr_geo_check",
}
LEGACY_ENDPOINTS = {
    "invest-bot",
    "invest-market-sync",
    "health-habit-notify",
    "pr-mentions-feed",
    "pr-geo-check",
}
LEGACY_MARKERS = LEGACY_JOBS | LEGACY_TRIGGER_HELPERS | LEGACY_ENDPOINTS


def migration_number(path: Path) -> int | None:
    try:
        return int(path.name.split("_", 1)[0])
    except (IndexError, ValueError):
        return None


def scan():
    offenders = []
    for migration in sorted((ROOT / "supabase" / "migrations").glob("*.sql")):
        text = migration.read_text(errors="ignore")
        for match in PATTERN.finditer(text):
            table = match.group(1).lower()
            if table not in KNOWN:
                offenders.append(f"table {migration.name}: {table}")
        number = migration_number(migration)
        if number is not None and number > RETIREMENT_MIGRATION:
            for marker in sorted(LEGACY_MARKERS):
                if marker in text:
                    offenders.append(f"retired scheduling/execution marker {migration.name}: {marker}")

    functions = ROOT / "supabase" / "functions"
    if functions.is_dir():
        for child in sorted(functions.iterdir()):
            if child.is_dir() and child.name in LEGACY_ENDPOINTS:
                offenders.append(f"retired edge function returned: functions/{child.name}")
    return offenders


def main():
    offenders = scan()
    if offenders:
        print("new cross-product surface in HR backend:", file=sys.stderr)
        for offender in offenders:
            print(f"  {offender}", file=sys.stderr)
        return 1

    print(
        f"legacy boundary: {len(KNOWN)} known residue tables, "
        "no new tables, jobs, trigger helpers or edge endpoints"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
