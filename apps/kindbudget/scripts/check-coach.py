"""Static checks for the Calm Coach resource and interaction contract."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
MAIN = ROOT / "app/src/main"
paths = [MAIN / "res" / directory / "coach.xml" for directory in ("values", "values-fr-rCA")]

def inventory(path):
    return {(node.tag, node.attrib["name"]): node for node in ET.parse(path).getroot()}

en, fr = map(inventory, paths)
assert en.keys() == fr.keys()
for name, node in en.items():
    if name[0] == "plurals":
        assert {"one", "other"} == {item.attrib["quantity"] for item in node}
        fr_items = {item.attrib["quantity"]: item for item in fr[name]}
        assert "other" in fr_items, name
        for item in node:
            # Extra CLDR quantities (for example French "many") are valid translations;
            # compare each English quantity with its counterpart, falling back to "other".
            fr_item = fr_items.get(item.attrib["quantity"], fr_items["other"])
            assert sorted(re.findall(r"%\d*\$?[ds]", ET.tostring(item, encoding="unicode"))) == sorted(
                re.findall(r"%\d*\$?[ds]", ET.tostring(fr_item, encoding="unicode"))
            ), name
    else:
        assert sorted(re.findall(r"%\d*\$?[ds]", ET.tostring(node, encoding="unicode"))) == sorted(
            re.findall(r"%\d*\$?[ds]", ET.tostring(fr[name], encoding="unicode"))
        ), name

files = [MAIN / "java/com/example/ui/screens/CalmCoachChatScreen.kt",
         MAIN / "java/com/example/ui/components/CoachContextComponents.kt"]
for directory in ("values", "values-fr-rCA"):
    keys = []
    for path in (MAIN / "res" / directory).glob("*.xml"):
        keys += [(n.tag, n.get("name")) for n in ET.parse(path).getroot()
                 if (n.get("name") or "").startswith("coach_")]
    assert len(keys) == len(set(keys)), f"Duplicate Coach resource keys in {directory}"
for path in [MAIN / "java/com/example/ui/KindBudgetViewModel.kt",
             MAIN / "java/com/example/coach/ScreenGlanceService.kt"]:
    for kind, name in re.findall(r"R\.(string|plurals)\.(coach_\w+)", path.read_text()):
        assert (kind, name) in en, (path, kind, name)

for path in files:
    content = path.read_text()
    for kind, name in re.findall(r"R\.(string|plurals)\.(coach_\w+)", content):
        assert (kind, name) in en, (path, kind, name)
    assert not re.search(r"Color\(0x|Color\.White|Color\.Black", content), path
print(f"Calm Coach: {len(en)} matched bilingual resources; role-based theme colors verified.")
