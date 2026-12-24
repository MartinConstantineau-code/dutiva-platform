"""Small Supabase edge-function config reader used by deployment regressions."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def function_sections(config: Path) -> dict[str, dict[str, str]]:
    sections: dict[str, dict[str, str]] = {}
    current = None
    for raw in config.read_text().splitlines():
        line = raw.strip()
        if line.startswith("[functions.") and line.endswith("]"):
            current = line[len("[functions."):-1]
            sections[current] = {}
        elif current and line.startswith("verify_jwt"):
            sections[current]["verify_jwt"] = (
                line.split("=", 1)[1].split("#", 1)[0].strip()
            )
        elif line.startswith("["):
            current = None
    return sections


def missing_false(config: Path, expected: list[str]) -> list[str]:
    sections = function_sections(config)
    return [
        f"{name}: verify_jwt is not false"
        for name in expected
        if sections.get(name, {}).get("verify_jwt") != "false"
    ]
