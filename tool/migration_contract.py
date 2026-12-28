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
DOLLAR_QUOTE = re.compile(r"\$[A-Za-z_][A-Za-z0-9_]*\$|\$\$")


def sql_code_only(sql):
    """Blank SQL comments and string bodies while preserving line positions."""
    out = list(sql)

    def blank(start, end):
        for position in range(start, min(end, len(out))):
            if out[position] != "\n":
                out[position] = " "

    index = 0
    while index < len(sql):
        if sql.startswith("--", index):
            end = sql.find("\n", index + 2)
            if end == -1:
                end = len(sql)
            blank(index, end)
            index = end
            continue
        if sql.startswith("/*", index):
            depth = 1
            end = index + 2
            while end < len(sql) and depth:
                if sql.startswith("/*", end):
                    depth += 1
                    end += 2
                elif sql.startswith("*/", end):
                    depth -= 1
                    end += 2
                else:
                    end += 1
            blank(index, end)
            index = end
            continue
        if sql[index] == "'":
            escaped = (
                index > 0
                and sql[index - 1] in "eE"
                and (index == 1 or not (sql[index - 2].isalnum() or sql[index - 2] == "_"))
            )
            end = index + 1
            while end < len(sql):
                if sql[end] == "'":
                    if end + 1 < len(sql) and sql[end + 1] == "'":
                        end += 2
                        continue
                    backslashes = 0
                    cursor = end - 1
                    while cursor > index and sql[cursor] == "\\":
                        backslashes += 1
                        cursor -= 1
                    if not (escaped and backslashes % 2):
                        end += 1
                        break
                end += 1
            blank(index, end)
            index = end
            continue
        dollar = DOLLAR_QUOTE.match(sql, index)
        if dollar:
            delimiter = dollar.group(0)
            end = sql.find(delimiter, dollar.end())
            if end == -1:
                end = len(sql)
            else:
                end += len(delimiter)
            blank(index, end)
            index = end
            continue
        index += 1
    return "".join(out)


def migration_failures(migrations, pattern, label):
    failures = []
    for path in sorted(migrations.glob("*.sql")):
        for number, line in enumerate(sql_code_only(path.read_text(encoding="utf-8")).splitlines(), 1):
            if pattern.search(line):
                failures.append(f"{path.name}:{number}: {label}")
    return failures
