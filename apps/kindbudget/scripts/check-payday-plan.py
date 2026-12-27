#!/usr/bin/env python3
"""Static parity checks for payday UI strings, domain fields, Firestore rules and schema.
This is not an Android build or a Firestore emulator test."""
from pathlib import Path
from xml.etree import ElementTree as ET
import datetime as dt
import json
import re

root = Path(__file__).resolve().parents[1]
res = root / "app/src/main/res"
java = root / "app/src/main/java/com/example"
en = {x.attrib["name"]: x.text for x in ET.parse(res / "values/payday.xml").getroot()}
fr = {x.attrib["name"]: x.text for x in ET.parse(res / "values-fr-rCA/payday.xml").getroot()}
assert en.keys() == fr.keys()
for key in en:
    assert sorted(re.findall(r"%\d+\$[sd]", en[key])) == sorted(re.findall(r"%\d+\$[sd]", fr[key])), key
refs = set()
for path in java.rglob("*.kt"):
    refs.update(re.findall(r"R.string.(payday_\w+)", path.read_text()))
onboarding_en = {x.attrib["name"]: x.text for x in ET.parse(res / "values/onboarding.xml").getroot()}
onboarding_fr = {x.attrib["name"]: x.text for x in ET.parse(res / "values-fr-rCA/onboarding.xml").getroot()}
payday_onboarding_en = {k: v for k, v in onboarding_en.items() if k.startswith("payday_")}
payday_onboarding_fr = {k: v for k, v in onboarding_fr.items() if k.startswith("payday_")}
assert payday_onboarding_en.keys() == payday_onboarding_fr.keys()
assert not (en.keys() & payday_onboarding_en.keys())
assert refs == (en.keys() | payday_onboarding_en.keys()), (
    refs - (en.keys() | payday_onboarding_en.keys()),
    (en.keys() | payday_onboarding_en.keys()) - refs,
)

domain = (java / "finance/PaydayPlanning.kt").read_text()
fields = set(re.findall(r'\b[A-Z_]+\("([a-z]+[A-Za-z]*Cents)"\)', domain))
assert len(fields) == 10
keys = fields | {"cashCents", "startDay", "throughDay", "revision", "editToken"}
blueprint = json.loads((root / "firebase-blueprint.json").read_text())
spec = blueprint["entities"]["PaydayPlan"]
assert set(spec["properties"]) == keys == set(spec["required"])
assert spec["additionalProperties"] is False
rules = (root / "firestore.rules").read_text()
part = rules.split("function isValidPaydayPlan(data)", 1)[1].split("// --- USER ROOT", 1)[0]
for check in ("hasAll", "hasOnly"):
    allowed = set(re.findall(r"'([a-zA-Z]+)'", re.search(check + r"\(\[(.*?)\]\)", part).group(1)))
    assert allowed == keys
for field in fields | {"cashCents"}:
    assert f"isValidPaydayCents(data.{field})" in part
    assert spec["properties"][field]["minimum"] == 0
    assert spec["properties"][field]["maximum"] == int(re.search(r"MAX_PAYDAY_CENTS = ([\d_]+)L", domain).group(1).replace("_",""))
assert "match /paydayPlans/{planId}" in rules
assert "incoming().editToken != existing().editToken" in rules
for date, key in [(dt.date(2000,1,1),"minimum"), (dt.date(2100,12,31),"maximum")]:
    assert spec["properties"]["startDay"][key] == (date-dt.date(1970,1,1)).days
assert "data.throughDay - data.startDay <= 62" in part
repo = (java / "data/PaydayPlanRepository.kt").read_text()
assert '.collection("paydayPlans").document("current")' in repo
assert all(x not in repo for x in ['.collection("transactions")', '.collection("registeredFinance")', '.collection("budgets")'])
print(f"PASS: {len(en)} bilingual planning strings with matching placeholders and actual Kotlin references")
print(f"PASS: {len(keys)} plan fields match domain, blueprint and Firestore allowlists; planning-only document path")
