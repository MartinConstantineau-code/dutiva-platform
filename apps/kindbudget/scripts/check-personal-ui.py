#!/usr/bin/env python3
"""Static contrast and bilingual resource checks; does not replace device testing."""
from pathlib import Path
import re
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
JAVA = ROOT / "app/src/main/java/com/example"
roles = {}
for name, value in re.findall(r"val (\w+) = Color\(0xFF([0-9A-Fa-f]{6})\)", (JAVA / "ui/theme/Color.kt").read_text()):
    roles[name] = value
roles["Color.White"] = "FFFFFF"
roles["Color.Black"] = "000000"

def rgb(expression):
    if expression in roles:
        return roles[expression]
    return re.fullmatch(r"Color\(0xFF([0-9A-Fa-f]{6})\)", expression).group(1)

def luminance(value):
    channels = [int(value[i:i+2], 16) / 255 for i in (0, 2, 4)]
    linear = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in channels]
    return sum(v * k for v, k in zip(linear, (0.2126, 0.7152, 0.0722)))

def ratio(a, b):
    x, y = sorted([luminance(rgb(a)), luminance(rgb(b))])
    return (y + 0.05) / (x + 0.05)

theme = (JAVA / "ui/theme/Theme.kt").read_text()
pairs = [("primary","onPrimary"), ("primaryContainer","onPrimaryContainer"),
         ("secondary","onSecondary"), ("secondaryContainer","onSecondaryContainer"),
         ("tertiary","onTertiary"), ("tertiaryContainer","onTertiaryContainer"),
         ("background","onBackground"), ("surface","onSurface"), ("surfaceVariant","onSurfaceVariant"),
         ("error","onError"), ("errorContainer","onErrorContainer"),
         ("surface","primary"), ("surface","onSurfaceVariant")]
checks = []
for name, content in re.findall(r"private val (\w+ColorScheme) = (?:dark|light)ColorScheme\((.*?)\n\)", theme, re.S):
    colors = dict(re.findall(r"(\w+)\s*=\s*(Color\(0xFF[0-9A-Fa-f]{6}\)|[\w.]+)", content))
    for a, b in pairs:
        value = ratio(colors[a], colors[b])
        assert value >= 4.5, f"{name}: {a}/{b} {value:.2f}"
        checks.append(value)
    assert ratio(colors["surface"], colors["outline"]) >= 3, name + " outline"
assert len(checks) == 14 * len(pairs)
print(f"PASS: {len(checks)} text-role contrasts, minimum {min(checks):.2f}:1; 14 outline contrasts >=3:1")
res = ROOT / "app/src/main/res"
en = dict((el.attrib["name"], "".join(el.itertext())) for el in ET.parse(res / "values/personal_ui.xml").getroot())
fr = dict((el.attrib["name"], "".join(el.itertext())) for el in ET.parse(res / "values-fr-rCA/personal_ui.xml").getroot())
assert set(en) == set(fr)
for key in en:
    assert sorted(set(re.findall(r"%\d+\$[sd]", en[key]))) == sorted(set(re.findall(r"%\d+\$[sd]", fr[key]))), key
referenced = set()
for path in JAVA.rglob("*.kt"):
    referenced.update(re.findall(r"R\.(?:string|plurals)\.(personal_\w+)", path.read_text()))
assert referenced <= set(en), referenced - set(en)
print(f"PASS: {len(en)} English/French Canadian resources; {len(referenced)} unique referenced keys and matching format placeholders")
