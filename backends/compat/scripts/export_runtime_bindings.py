#!/usr/bin/env python3
"""Export product-owned policy/trigger/publication bindings on Supabase-internal tables."""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

INTERNAL_TARGETS = {
    ("auth", "users"),
    ("storage", "objects"),
    ("storage", "buckets"),
    ("realtime", "messages"),
}

POLICY_QUERY = """
select coalesce(json_agg(x), '[]'::json) from (
  select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
  from pg_policies
  where (schemaname, tablename) in (('auth','users'),('storage','objects'),('storage','buckets'),('realtime','messages'))
  order by schemaname, tablename, policyname
) x
"""

TRIGGER_QUERY = """
select coalesce(json_agg(x), '[]'::json) from (
  select n.nspname as schemaname, c.relname as tablename, t.tgname as triggername,
         pg_get_triggerdef(t.oid) as definition
  from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace
  where not t.tgisinternal
    and (n.nspname, c.relname) in (('auth','users'),('storage','objects'),('storage','buckets'),('realtime','messages'))
  order by n.nspname, c.relname, t.tgname
) x
"""

PUBLICATION_QUERY = """
select coalesce(json_agg(x), '[]'::json) from (
  select schemaname, tablename
  from pg_publication_tables
  where pubname = 'supabase_realtime'
  order by schemaname, tablename
) x
"""


def sql_literal(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def ident(value: str) -> str:
    return '"' + value.replace('"', '""') + '"'


def role_sql(role: str) -> str:
    return "public" if role == "public" else ident(role)


def policy_definition(row: dict) -> str:
    parts = [
        "create policy", ident(row["policyname"]), "on", ident(row["schemaname"]) + "." + ident(row["tablename"]),
        "as", str(row.get("permissive") or "permissive").lower(),
        "for", str(row.get("cmd") or "all").lower(),
    ]
    roles = row.get("roles") or ["public"]
    parts.extend(["to", ", ".join(role_sql(str(r)) for r in roles)])
    if row.get("qual") is not None:
        parts.extend(["using", "(" + str(row["qual"]) + ")"])
    if row.get("with_check") is not None:
        parts.extend(["with check", "(" + str(row["with_check"]) + ")"])
    return " ".join(parts)


def generate_bindings_sql(policies: list[dict], triggers: list[dict], publications: list[dict]) -> str:
    lines = [
        "-- Generated from hosted runtime bindings. Apply after internal services and product schemas exist.",
        "set client_min_messages to warning;",
    ]
    for row in policies:
        target = row["schemaname"] + "." + row["tablename"]
        definition = policy_definition(row)
        lines.append(f"""
do $$
begin
  if to_regclass({sql_literal(target)}) is null then
    raise exception 'runtime binding target missing: %', {sql_literal(target)};
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname = {sql_literal(row['schemaname'])}
      and tablename = {sql_literal(row['tablename'])}
      and policyname = {sql_literal(row['policyname'])}
  ) then
    execute {sql_literal(definition)};
  end if;
end $$;""")
    for row in triggers:
        target = row["schemaname"] + "." + row["tablename"]
        lines.append(f"""
do $$
begin
  if to_regclass({sql_literal(target)}) is null then
    raise exception 'runtime binding target missing: %', {sql_literal(target)};
  end if;
  if not exists (
    select 1 from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = {sql_literal(row['schemaname'])}
      and c.relname = {sql_literal(row['tablename'])}
      and t.tgname = {sql_literal(row['triggername'])}
      and not t.tgisinternal
  ) then
    execute {sql_literal(row['definition'])};
  end if;
end $$;""")
    if publications:
        lines.append("""
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end $$;""")
    for row in publications:
        target = ident(row["schemaname"]) + "." + ident(row["tablename"])
        lines.append(f"""
do $$
begin
  if to_regclass({sql_literal(row['schemaname'] + '.' + row['tablename'])}) is null then
    raise exception 'publication target missing: %', {sql_literal(row['schemaname'] + '.' + row['tablename'])};
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = {sql_literal(row['schemaname'])}
      and tablename = {sql_literal(row['tablename'])}
  ) then
    execute {sql_literal('alter publication supabase_realtime add table ' + target)};
  end if;
end $$;""")
    return "\n".join(lines) + "\n"


def product_role_queries(product: str) -> tuple[str, str]:
    if not product or not product.replace("_", "").isalnum() or not product.islower():
        raise RuntimeError("product role export requires a lowercase alphanumeric product name")
    pattern = product.replace("_", "\\_") + "\\_%"
    literal = sql_literal(pattern)
    roles = f"""
select coalesce(json_agg(row_to_json(x) order by x.rolname), '[]'::json) from (
  select rolname, rolsuper, rolinherit, rolcreaterole, rolcreatedb,
         rolcanlogin, rolreplication, rolbypassrls, rolconnlimit, rolvaliduntil
  from pg_roles
  where rolname like {literal} escape '\\'
  order by rolname
) x
"""
    memberships = f"""
select coalesce(json_agg(row_to_json(x) order by x.role, x.member), '[]'::json) from (
  select granted.rolname as role, member.rolname as member, am.admin_option
  from pg_auth_members am
  join pg_roles granted on granted.oid = am.roleid
  join pg_roles member on member.oid = am.member
  where granted.rolname like {literal} escape '\\'
     or member.rolname like {literal} escape '\\'
  order by granted.rolname, member.rolname
) x
"""
    return roles, memberships


def role_options(row: dict) -> str:
    pairs = [
        ("rolsuper", "superuser", "nosuperuser"),
        ("rolinherit", "inherit", "noinherit"),
        ("rolcreaterole", "createrole", "nocreaterole"),
        ("rolcreatedb", "createdb", "nocreatedb"),
        ("rolcanlogin", "login", "nologin"),
        ("rolreplication", "replication", "noreplication"),
        ("rolbypassrls", "bypassrls", "nobypassrls"),
    ]
    options = [positive if row.get(key) else negative for key, positive, negative in pairs]
    options.append("connection limit " + str(int(row.get("rolconnlimit", -1))))
    if row.get("rolvaliduntil"):
        options.append("valid until " + sql_literal(str(row["rolvaliduntil"])))
    return " ".join(options)


def generate_product_roles_sql(roles: list[dict], memberships: list[dict]) -> str:
    lines = [
        "-- Generated product-owned database roles. Passwords are never exported; login roles need a deliberate local credential decision.",
        "set client_min_messages to warning;",
    ]
    for row in roles:
        name = row["rolname"]
        create = "create role " + ident(name) + " with " + role_options(row)
        alter = "alter role " + ident(name) + " with " + role_options(row)
        lines.append(f"""
do $$
begin
  if not exists (select 1 from pg_roles where rolname = {sql_literal(name)}) then
    execute {sql_literal(create)};
  end if;
end $$;
{alter};""")
    for row in memberships:
        grant = "grant " + ident(row["role"]) + " to " + ident(row["member"])
        if row.get("admin_option"):
            grant += " with admin option"
        lines.append(f"""
do $$
begin
  if exists (select 1 from pg_roles where rolname = {sql_literal(row['role'])})
     and exists (select 1 from pg_roles where rolname = {sql_literal(row['member'])}) then
    execute {sql_literal(grant)};
  end if;
end $$;""")
    return "\n".join(lines) + "\n"


def psql_json(database_url: str, query: str) -> list[dict]:
    res = subprocess.run(
        ["psql", "-X", "-q", "-t", "-A", database_url, "-c", query],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(res.stderr.decode("utf-8", "replace")[:1000])
    raw = res.stdout.decode("utf-8").strip() or "[]"
    value = json.loads(raw)
    if not isinstance(value, list):
        raise RuntimeError("runtime binding query did not return a JSON array")
    return value


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--database-url", required=True)
    parser.add_argument("--product", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    policies = psql_json(args.database_url, POLICY_QUERY)
    triggers = psql_json(args.database_url, TRIGGER_QUERY)
    publications = psql_json(args.database_url, PUBLICATION_QUERY)
    role_query, membership_query = product_role_queries(args.product)
    roles = psql_json(args.database_url, role_query)
    memberships = psql_json(args.database_url, membership_query)
    (out / "runtime-policies.json").write_text(json.dumps(policies, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    (out / "runtime-triggers.json").write_text(json.dumps(triggers, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    (out / "runtime-publications.json").write_text(json.dumps(publications, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    (out / "product-roles.json").write_text(json.dumps(roles, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    (out / "product-role-memberships.json").write_text(json.dumps(memberships, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    sql = generate_bindings_sql(policies, triggers, publications)
    (out / "runtime-bindings.sql").write_text(sql, encoding="utf-8", newline="\n")
    (out / "product-roles.sql").write_text(generate_product_roles_sql(roles, memberships), encoding="utf-8", newline="\n")
    print(json.dumps({
        "policies": len(policies),
        "triggers": len(triggers),
        "publications": len(publications),
        "productRoles": len(roles),
        "productRoleMemberships": len(memberships),
    }, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print("export-runtime-bindings: " + str(exc), file=sys.stderr)
        sys.exit(1)
