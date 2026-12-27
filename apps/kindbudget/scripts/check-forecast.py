#!/usr/bin/env python3
"""Static review only: bilingual parity, owner-scoped schema, and entry-point wiring."""
from pathlib import Path
from xml.etree import ElementTree as ET
import datetime as dt
import json
import re

root = Path(__file__).resolve().parents[1]
res = root / "app/src/main/res"
java = root / "app/src/main/java/com/example"

def strings(folder):
    return {el.attrib["name"]: el.text for el in ET.parse(res / folder / "forecast.xml").getroot()}

en, fr = strings("values"), strings("values-fr-rCA")
assert en.keys() == fr.keys()
for key in en:
    assert en[key] and fr[key]
    assert sorted(re.findall(r"%\d+\$[sd]", en[key])) == sorted(re.findall(r"%\d+\$[sd]", fr[key])), key
refs = {match for source in java.rglob("*.kt") for match in re.findall(r"R.string.(forecast_\w+)", source.read_text())}
assert refs == en.keys(), (refs - en.keys(), en.keys() - refs)
screen = (java / "ui/screens/PersonalForecastScreen.kt").read_text()
all_keys = {el.attrib["name"] for p in (res / "values").glob("*.xml") for el in ET.parse(p).getroot() if el.tag == "string"}
assert set(re.findall(r"R.string.(\w+)", screen)) <= all_keys
rules = (root / "firestore.rules").read_text()
part = rules.split("function isValidForecastEvent(data, userId)", 1)[1].split("// --- USER ROOT", 1)[0]
schema = json.loads((root / "firebase-blueprint.json").read_text())
spec = schema["entities"]["ForecastEvent"]
keys = set(spec["properties"])
assert keys == set(spec["required"]) and spec["additionalProperties"] is False
for check in ("hasAll", "hasOnly"):
    assert set(re.findall(r"'([a-zA-Z]+)'", re.search(check + r"\(\[(.*?)\]\)", part).group(1))) == keys
for date, bound in [(dt.date(2000, 1, 1), "minimum"), (dt.date(2100, 12, 31), "maximum")]:
    assert spec["properties"]["dateDay"][bound] == (date - dt.date(1970, 1, 1)).days
assert spec["properties"]["amountCents"]["maximum"] == 1_000_000_000
domain = (java / "finance/PersonalForecast.kt").read_text()
kinds = set(re.search(r"enum class ForecastKind \{\s*([^;]+);", domain).group(1).replace(" ", "").split(","))
assert kinds == set(spec["properties"]["kind"]["enum"])
assert kinds == set(re.findall(r"'([A-Z_]+)'", re.search(r"data.kind in \[(.*?)\]", part).group(1)))
assert schema["firestore"]["/users/{userId}/plannedEvents/{eventId}"]["schema"]["$ref"] == "#/entities/ForecastEvent"
route = rules.split("match /plannedEvents/{eventId}", 1)[1].split("// Budget Categories", 1)[0]
for requirement in ("isOwner(userId)", "incoming().revision == 1", "incoming().revision == existing().revision + 1", "incoming().editToken != existing().editToken", "incoming().createdAt == existing().createdAt"):
    assert requirement in route
repo = (java / "data/ForecastEventRepository.kt").read_text()
assert re.findall(r'\.collection\("([^"]+)"\)', repo) == ["users", "plannedEvents"]
assert "MetadataChanges.INCLUDE" in repo and "hasPendingWrites()" in repo
assert repo.count("db.runTransaction") == 2 and "expectedToken" in repo and "checkOwner()" in repo
main = (java / "MainActivity.kt").read_text()
home = (java / "ui/screens/TodayHomeScreen.kt").read_text()
assert "PersonalForecastScreen(" in main and "forecastState?.takeIf { it.serverConfirmed }" in main
assert "HomeNextAction.REVIEW_FORECAST -> onReviewForecast()" in home
assert home.index("visible = toolsExpanded") < home.index("R.string.forecast_title")
assert "home_forecast" in home
assert "onOpenForecast = { openForecast() }" in main
print(f"PASS: {len(en)} bilingual forecast strings, placeholders and screen references")
print(f"PASS: {len(keys)} owner-scoped fields with matching schema/rules, date bounds, exact-cent limits and isolated repository")
print("PASS: confirmation-aware navigation, hidden home tool and action-priority wiring")
