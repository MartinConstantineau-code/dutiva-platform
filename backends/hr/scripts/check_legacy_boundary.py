#!/usr/bin/env python3
"""Static boundary regression check for the HR backend.

The 44 invest_*, health_* and pr_* tables below are the known legacy residue
inventoried after migration 0263. No new table with those product prefixes
may be added to the HR schema: new product data belongs in that product's own
Supabase project. Exits 1 and names the offending migration when one appears.
"""

from pathlib import Path
import re
import sys

KNOWN = set("""health_chat_messages\ninvest_theses\npr_feeds\npr_connections\nhealth_habits\nhealth_habit_logs\ninvest_benchmark_marks\npr_chat_messages\npr_geo_prompts\ninvest_memories\ninvest_goals\ninvest_scan_items\ninvest_order_fills\ninvest_stress_scenarios\ninvest_recurring_contributions\ninvest_chat_threads\nhealth_chat_threads\npr_chat_threads\ninvest_chat_messages\ninvest_watchlist\ninvest_market_news\ninvest_book_snapshots\ninvest_cash_events\ninvest_access\ninvest_accounts\ninvest_positions\ninvest_market_snapshots\ninvest_strategies\ninvest_signals\ninvest_orders\ninvest_bot_runs\ninvest_user_profile\nhealth_memories\npr_access\npr_campaigns\npr_content_items\npr_media_contacts\npr_keywords\npr_mentions\nhealth_access\nhealth_checkins\nhealth_journal_entries\ninvest_notification_prefs\ninvest_news_source_mutes""".splitlines())

ROOT = Path(__file__).resolve().parents[1]
PATTERN = re.compile(
    r"create\s+table\s+(?:if\s+not\s+exists\s+)?(?:public\.)?((?:invest|health|pr)_[a-zA-Z0-9_]+)",
    re.IGNORECASE,
)

offenders = []
for migration in sorted((ROOT / "supabase" / "migrations").glob("*.sql")):
    text = migration.read_text(errors="ignore")
    for match in PATTERN.finditer(text):
        table = match.group(1).lower()
        if table not in KNOWN:
            offenders.append(f"{migration.name}: {table}")

if offenders:
    print("new cross-product tables in HR migrations:", file=sys.stderr)
    for offender in offenders:
        print(f"  {offender}", file=sys.stderr)
    sys.exit(1)

print(f"legacy boundary: {len(KNOWN)} known residue tables, no new cross-product tables")
