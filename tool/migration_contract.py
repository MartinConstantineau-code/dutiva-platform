"""Shared backend migration-runner contract patterns."""
import re

TRANSACTION_CONTROL = re.compile(
    r"^\s*(?:begin(?:\s+(?:transaction|work))?\s*;|"
    r"commit(?:\s+(?:transaction|work))?\s*;|"
    r"rollback(?:\s+(?:transaction|work))?(?:\s+to(?:\s+savepoint)?\s+\w+)?\s*;|"
    r"savepoint\s+\w+\s*;|release(?:\s+savepoint)?\s+\w+\s*;|"
    r"start\s+transaction\s*;|end\s+transaction\s*;|abort\s*;)",
    re.IGNORECASE,
)
PIPELINE_INCOMPATIBLE = re.compile(
    r"\b(?:create\s+(?:unique\s+)?index\s+concurrently|drop\s+index\s+concurrently|"
    r"reindex\s+(?:database|table|index)\s+concurrently|vacuum\b|alter\s+system\b|"
    r"cluster\b|create\s+database\b|drop\s+database\b)",
    re.IGNORECASE,
)


def migration_failures(migrations, pattern, label):
    failures = []
    for path in sorted(migrations.glob("*.sql")):
        for number, line in enumerate(path.read_text().splitlines(), 1):
            statement = line.split("--", 1)[0]
            if pattern.search(statement):
                failures.append(f"{path.name}:{number}: {label}")
    return failures
