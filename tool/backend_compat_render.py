#!/usr/bin/env python3
"""Render and initialize generated compatibility runtime artifacts."""
from __future__ import annotations

import base64
import datetime as dt
import hashlib
import hmac
import json
import os
import secrets
import shutil
import tempfile
from pathlib import Path

from backend_compat_inventory import (
    APP_PORTS,
    COMPAT,
    LOCAL_SHARED_SECRETS,
    PRODUCT_BRAND,
    ROOT,
    SCRIPTS,
    UPSTREAM,
    backend_dir,
    inventory_product,
    readiness,
    require_product,
)

def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode("ascii").rstrip("=")


def jwt_hs256(secret: str, claims: dict) -> str:
    header = {"alg": "HS256", "typ": "JWT"}
    first = b64url(json.dumps(header, separators=(",", ":")).encode())
    second = b64url(json.dumps(claims, separators=(",", ":")).encode())
    sig = hmac.new(secret.encode(), f"{first}.{second}".encode(), hashlib.sha256).digest()
    return f"{first}.{second}.{b64url(sig)}"


def api_keys(secret: str, product: str) -> tuple[str, str]:
    now = int(dt.datetime.now(dt.timezone.utc).timestamp())
    base = {"iss": "dutiva-compat", "ref": product, "iat": now, "exp": now + 10 * 365 * 24 * 3600}
    return jwt_hs256(secret, dict(base, role="anon")), jwt_hs256(secret, dict(base, role="service_role"))


def rel_or_abs(target: Path, start: Path) -> str:
    try:
        return os.path.relpath(target, start).replace(os.sep, "/")
    except ValueError:
        return str(target).replace(os.sep, "/")


def yaml_quote(value: str) -> str:
    return json.dumps(value)


def magic_link_template(product: str) -> str:
    en, fr = PRODUCT_BRAND[product]
    return f"""<!-- Compatibility fallback sign-in email. It follows the approved bilingual
     Library pattern because Auth carries no member locale. Operators replacing
     hosted templates must compare the hosted copy before treating this as exact. -->
<h2>{en}</h2>
<p>Your sign-in code is:</p>
<p style="font-size: 28px; letter-spacing: 4px; font-weight: bold">{{{{ .Token }}}}</p>
<p>Enter it in the {en} app. It expires shortly. If you did not ask for it, you can ignore this email.</p>
<hr>
<h2>{fr}</h2>
<p>Votre code de connexion est :</p>
<p style="font-size: 28px; letter-spacing: 4px; font-weight: bold">{{{{ .Token }}}}</p>
<p>Entrez-le dans l’application {fr}. Il expire bientôt. Si vous ne l’avez pas demandé, vous pouvez ignorer ce courriel.</p>
"""


def env_template(product: str, values: dict[str, str]) -> str:
    lines = [
        "# Generated compatibility deployment environment. Do not commit the filled copy.",
        f"PRODUCT={product}",
        f"COMPOSE_PROJECT_NAME=dutiva-{product}-compat",
        f"API_GW_HTTP_PORT={values['API_GW_HTTP_PORT']}",
        f"PUBLIC_URL={values['PUBLIC_URL']}",
        f"SUPABASE_PUBLIC_URL={values['PUBLIC_URL']}",
        f"SITE_URL={values['SITE_URL']}",
        "API_EXTERNAL_URL=${PUBLIC_URL}",
        f"ADDITIONAL_REDIRECT_URLS={values['ADDITIONAL_REDIRECT_URLS']}",
        "DISABLE_SIGNUP=false",
        "ENABLE_EMAIL_SIGNUP=true",
        "ENABLE_EMAIL_AUTOCONFIRM=false",
        "ENABLE_ANONYMOUS_USERS=false",
        "JWT_EXPIRY=3600",
        "FUNCTIONS_VERIFY_JWT=true",
        "MAILER_URLPATHS_CONFIRMATION=/auth/v1/verify",
        "MAILER_URLPATHS_INVITE=/auth/v1/verify",
        "MAILER_URLPATHS_RECOVERY=/auth/v1/verify",
        "MAILER_URLPATHS_EMAIL_CHANGE=/auth/v1/verify",
        "",
        "# Rotate these only with a planned re-sign-in/outage. The two API keys are JWTs minted from JWT_SECRET.",
        "# init-env --force preserves POSTGRES_PASSWORD; rotating database role passwords is a separate live-SQL operation.",
        f"POSTGRES_PASSWORD={values['POSTGRES_PASSWORD']}",
        f"JWT_SECRET={values['JWT_SECRET']}",
        f"ANON_KEY={values['ANON_KEY']}",
        f"SERVICE_ROLE_KEY={values['SERVICE_ROLE_KEY']}",
        f"SECRET_KEY_BASE={values['SECRET_KEY_BASE']}",
        f"REALTIME_DB_ENC_KEY={values['REALTIME_DB_ENC_KEY']}",
        f"VAULT_ENC_KEY={values['VAULT_ENC_KEY']}",
        f"S3_PROTOCOL_ACCESS_KEY_ID={values['S3_PROTOCOL_ACCESS_KEY_ID']}",
        f"S3_PROTOCOL_ACCESS_KEY_SECRET={values['S3_PROTOCOL_ACCESS_KEY_SECRET']}",
        "DASHBOARD_USERNAME=admin",
        f"DASHBOARD_PASSWORD={values['DASHBOARD_PASSWORD']}",
        "",
        "# Real outbound mail is mandatory. Empty SMTP values are a deliberately broken deployment.",
        "SMTP_ADMIN_EMAIL=",
        "SMTP_HOST=",
        "SMTP_PORT=587",
        "SMTP_USER=",
        "SMTP_PASS=",
        "SMTP_SENDER_NAME=Dutiva",
        "MAILER_SUBJECT_MAGIC_LINK=Your Dutiva sign-in code / Votre code Dutiva",
        "",
        "# Optional local object-storage compatibility. Storage file bytes stay in the storage-data volume.",
        f"GLOBAL_S3_BUCKET={product}-compat-storage",
        f"STORAGE_TENANT_ID={product}-compat-tenant",
        "REGION=local",
        "IMGPROXY_AUTO_WEBP=true",
        "",
    ]
    return "\n".join(lines)


def compose_yaml(product: str, inv: dict, output: Path) -> str:
    migrations_rel = rel_or_abs(backend_dir(product) / "migrations", output)
    functions_rel = rel_or_abs(backend_dir(product) / "functions", output)
    mounts = []
    for fn in inv["functions"]:
        mounts.append((functions_rel + "/" + fn["name"], f"/home/deno/functions/{fn['name']}"))
    shared = backend_dir(product) / "functions" / "_shared"
    if shared.exists():
        mounts.append((rel_or_abs(shared, output), "/home/deno/functions/_shared"))
    if product == "invest":
        mounts.append((rel_or_abs(ROOT / "backends" / "invest" / "src", output), "/home/src"))
    mount_lines = '\n'.join(
        "      - " + yaml_quote(f"{src}:{dst}:ro")
        for src, dst in mounts
    )
    return f"""# Generated by tool/backend_compat.py. Do not edit the rendered copy.
name: dutiva-{product}-compat

x-restart-policy: &restart_policy
  restart: unless-stopped

services:
  db:
    image: supabase/postgres:17.6.1.136
    <<: *restart_policy
    healthcheck:
      test: pg_isready -U postgres -h localhost
      interval: 5s
      timeout: 5s
      retries: 12
    command:
      - postgres
      - -c
      - config_file=/etc/postgresql/postgresql.conf
      - -c
      - log_min_messages=fatal
    environment:
      POSTGRES_HOST: /var/run/postgresql
      POSTGRES_DB: postgres
      POSTGRES_USER: supabase_admin
      POSTGRES_PASSWORD: ${{POSTGRES_PASSWORD}}
      JWT_SECRET: ${{JWT_SECRET}}
      JWT_EXP: ${{JWT_EXPIRY}}
    volumes:
      - db-data:/var/lib/postgresql/data
      - db-config:/etc/postgresql-custom
      - ./volumes/db/realtime.sql:/docker-entrypoint-initdb.d/migrations/99-realtime.sql:ro
      - ./volumes/db/webhooks.sql:/docker-entrypoint-initdb.d/init-scripts/98-webhooks.sql:ro
      - ./volumes/db/roles.sql:/docker-entrypoint-initdb.d/init-scripts/99-roles.sql:ro
      - ./volumes/db/jwt.sql:/docker-entrypoint-initdb.d/init-scripts/99-jwt.sql:ro
      - ./volumes/db/init/data.sql:/docker-entrypoint-initdb.d/init-scripts/98-data.sh:ro
      - ./volumes/db/_supabase.sql:/docker-entrypoint-initdb.d/migrations/97-_supabase.sql:ro
      - ./volumes/db/logs.sql:/docker-entrypoint-initdb.d/migrations/99-logs.sql:ro
      - ./volumes/db/pooler.sql:/docker-entrypoint-initdb.d/migrations/99-pooler.sql:ro
      - ./volumes/db/privileges.sql:/docker-entrypoint-initdb.d/migrations/99-privileges.sql:ro
      - ./volumes/db/compat.sql:/docker-entrypoint-initdb.d/migrations/99z-compat.sql:ro
    networks:
      - compat

  migrate:
    image: supabase/postgres:17.6.1.136
    entrypoint: ["/bin/sh", "/compat/migrate.sh"]
    depends_on:
      db:
        condition: service_healthy
      auth:
        condition: service_healthy
      storage:
        condition: service_healthy
      realtime:
        condition: service_healthy
    environment:
      PRODUCT: {product}
      POSTGRES_HOST: db
      POSTGRES_PORT: 5432
      POSTGRES_DB: postgres
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: ${{POSTGRES_PASSWORD}}
      ANON_KEY: ${{ANON_KEY}}
      EDGE_FUNCTION_BASE: http://api-gw:8000/functions/v1
    env_file:
      - ./functions.env
    volumes:
      - {yaml_quote(migrations_rel + ':/migrations:ro')}
      - ./scripts/migrate.sh:/compat/migrate.sh:ro
      - ./scripts/configure_runtime.sh:/compat/configure-runtime.sh:ro
    networks:
      - compat

  auth:
    image: supabase/gotrue:v2.200.0
    <<: *restart_policy
    depends_on:
      db:
        condition: service_healthy
    healthcheck:
      test: ["CMD", "wget", "--no-verbose", "--tries=1", "--spider", "http://localhost:9999/health"]
      interval: 5s
      timeout: 5s
      retries: 5
    environment:
      GOTRUE_API_HOST: 0.0.0.0
      GOTRUE_API_PORT: 9999
      API_EXTERNAL_URL: ${{API_EXTERNAL_URL}}
      GOTRUE_DB_DRIVER: postgres
      GOTRUE_DB_DATABASE_URL: postgres://supabase_auth_admin:${{POSTGRES_PASSWORD}}@db:5432/postgres
      GOTRUE_DB_MAX_POOL_SIZE: 10
      GOTRUE_DB_MAX_IDLE_POOL_SIZE: 10
      GOTRUE_DB_CONN_MAX_IDLE_TIME: 1s
      GOTRUE_SITE_URL: ${{SITE_URL}}
      GOTRUE_URI_ALLOW_LIST: ${{ADDITIONAL_REDIRECT_URLS}}
      GOTRUE_DISABLE_SIGNUP: ${{DISABLE_SIGNUP}}
      GOTRUE_JWT_ADMIN_ROLES: service_role
      GOTRUE_JWT_AUD: authenticated
      GOTRUE_JWT_DEFAULT_GROUP_NAME: authenticated
      GOTRUE_JWT_EXP: ${{JWT_EXPIRY}}
      GOTRUE_JWT_SECRET: ${{JWT_SECRET}}
      GOTRUE_JWT_ISSUER: ${{API_EXTERNAL_URL}}
      GOTRUE_EXTERNAL_EMAIL_ENABLED: ${{ENABLE_EMAIL_SIGNUP}}
      GOTRUE_EXTERNAL_ANONYMOUS_USERS_ENABLED: ${{ENABLE_ANONYMOUS_USERS}}
      GOTRUE_MAILER_AUTOCONFIRM: ${{ENABLE_EMAIL_AUTOCONFIRM}}
      GOTRUE_MAILER_TEMPLATES_MAGIC_LINK: http://templates/magic_link.html
      GOTRUE_MAILER_SUBJECTS_MAGIC_LINK: ${{MAILER_SUBJECT_MAGIC_LINK}}
      GOTRUE_SMTP_ADMIN_EMAIL: ${{SMTP_ADMIN_EMAIL}}
      GOTRUE_SMTP_HOST: ${{SMTP_HOST}}
      GOTRUE_SMTP_PORT: ${{SMTP_PORT}}
      GOTRUE_SMTP_USER: ${{SMTP_USER}}
      GOTRUE_SMTP_PASS: ${{SMTP_PASS}}
      GOTRUE_SMTP_SENDER_NAME: ${{SMTP_SENDER_NAME}}
      GOTRUE_MAILER_URLPATHS_INVITE: ${{MAILER_URLPATHS_INVITE}}
      GOTRUE_MAILER_URLPATHS_CONFIRMATION: ${{MAILER_URLPATHS_CONFIRMATION}}
      GOTRUE_MAILER_URLPATHS_RECOVERY: ${{MAILER_URLPATHS_RECOVERY}}
      GOTRUE_MAILER_URLPATHS_EMAIL_CHANGE: ${{MAILER_URLPATHS_EMAIL_CHANGE}}
      GOTRUE_SMTP_MAX_FREQUENCY: 1s
      GOTRUE_RATE_LIMIT_EMAIL_SENT: 100
    networks:
      - compat

  rest:
    image: postgrest/postgrest:v14.18
    <<: *restart_policy
    depends_on:
      db:
        condition: service_healthy
      migrate:
        condition: service_completed_successfully
    command: postgrest
    healthcheck:
      test: ["CMD", "postgrest", "--ready"]
      interval: 5s
      timeout: 5s
      retries: 3
    environment:
      PGRST_DB_URI: postgres://authenticator:${{POSTGRES_PASSWORD}}@db:5432/postgres
      PGRST_DB_SCHEMAS: public
      PGRST_DB_MAX_ROWS: ${{PGRST_DB_MAX_ROWS:-1000}}
      PGRST_DB_EXTRA_SEARCH_PATH: public
      PGRST_DB_ANON_ROLE: anon
      PGRST_ADMIN_SERVER_PORT: 3001
      PGRST_ADMIN_SERVER_HOST: localhost
      PGRST_JWT_SECRET: ${{JWT_SECRET}}
      PGRST_APP_SETTINGS_JWT_SECRET: ${{JWT_SECRET}}
      PGRST_APP_SETTINGS_JWT_EXP: ${{JWT_EXPIRY}}
      PGRST_OPENAPI_SERVER_PROXY_URI: ${{API_EXTERNAL_URL}}
    networks:
      - compat

  realtime:
    image: supabase/realtime:v2.190.20
    <<: *restart_policy
    entrypoint: ["/bin/sh", "/opt/realtime-entrypoint.sh"]
    command: ["/app/bin/server"]
    depends_on:
      db:
        condition: service_healthy
    healthcheck:
      test:
        - CMD-SHELL
        - 'curl -sSfL --head -o /dev/null -H "Authorization: Bearer ${{ANON_KEY}}" http://localhost:4000/api/tenants/realtime-dev/health'
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 10s
    environment:
      PORT: 4000
      DB_HOST: db
      DB_PORT: 5432
      DB_USER: supabase_admin
      DB_PASSWORD: ${{POSTGRES_PASSWORD}}
      DB_NAME: postgres
      DB_AFTER_CONNECT_QUERY: "SET search_path TO _realtime"
      DB_ENC_KEY: ${{REALTIME_DB_ENC_KEY}}
      API_JWT_SECRET: ${{JWT_SECRET}}
      SECRET_KEY_BASE: ${{SECRET_KEY_BASE}}
      METRICS_JWT_SECRET: ${{JWT_SECRET}}
      RELEASE_COOKIE: ${{RELEASE_COOKIE:-}}
      ERL_AFLAGS: -proto_dist inet_tcp
      GEN_RPC_SOCKET_IP: 127.0.0.1
      CLUSTER_STRATEGIES: ""
      RLIMIT_NOFILE: "10000"
      APP_NAME: realtime
      SEED_SELF_HOST: "true"
      RUN_JANITOR: "true"
      DISABLE_HEALTHCHECK_LOGGING: "true"
    volumes:
      - ./scripts/realtime-entrypoint.sh:/opt/realtime-entrypoint.sh:ro
    networks:
      compat:
        aliases:
          - realtime-dev.supabase-realtime

  storage:
    image: supabase/storage-api:v1.112.8
    <<: *restart_policy
    depends_on:
      db:
        condition: service_healthy
      imgproxy:
        condition: service_started
    healthcheck:
      test: ["CMD", "wget", "--no-verbose", "--tries=1", "--spider", "http://localhost:5000/status"]
      interval: 5s
      timeout: 5s
      retries: 5
    environment:
      ANON_KEY: ${{ANON_KEY}}
      SERVICE_KEY: ${{SERVICE_ROLE_KEY}}
      AUTH_JWT_SECRET: ${{JWT_SECRET}}
      DATABASE_URL: postgres://supabase_storage_admin:${{POSTGRES_PASSWORD}}@db:5432/postgres
      STORAGE_PUBLIC_URL: ${{SUPABASE_PUBLIC_URL}}
      REQUEST_ALLOW_X_FORWARDED_PATH: "true"
      FILE_SIZE_LIMIT: 52428800
      UPLOAD_SIGNED_URL_EXPIRATION_TIME: 7200
      STORAGE_BACKEND: file
      GLOBAL_S3_BUCKET: ${{GLOBAL_S3_BUCKET}}
      FILE_STORAGE_BACKEND_PATH: /var/lib/storage
      TUS_USE_FILE_VERSION_SEPARATOR: "false"
      TENANT_ID: ${{STORAGE_TENANT_ID}}
      REGION: ${{REGION}}
      ENABLE_IMAGE_TRANSFORMATION: "true"
      IMGPROXY_URL: http://imgproxy:5001
      S3_PROTOCOL_ACCESS_KEY_ID: ${{S3_PROTOCOL_ACCESS_KEY_ID}}
      S3_PROTOCOL_ACCESS_KEY_SECRET: ${{S3_PROTOCOL_ACCESS_KEY_SECRET}}
    volumes:
      - storage-data:/var/lib/storage
    networks:
      - compat

  imgproxy:
    image: ghcr.io/imgproxy/imgproxy:v4.0.25
    <<: *restart_policy
    healthcheck:
      test: ["CMD", "imgproxy", "health"]
      interval: 5s
      timeout: 5s
      retries: 5
    environment:
      IMGPROXY_BIND: ":5001"
      IMGPROXY_LOCAL_FILESYSTEM_ROOT: /
      IMGPROXY_USE_ETAG: "false"
      IMGPROXY_AUTO_WEBP: ${{IMGPROXY_AUTO_WEBP}}
      IMGPROXY_JPEG_PROGRESSIVE: "true"
      IMGPROXY_FORMAT_QUALITY: jpeg=80,avif=62,webp=80
      IMGPROXY_MAX_SRC_RESOLUTION: 16.8
      IMGPROXY_MAX_SRC_FILE_SIZE: 52428800
      IMGPROXY_MAX_ANIMATION_FRAMES: 150
    volumes:
      - storage-data:/var/lib/storage
    networks:
      - compat

  functions:
    image: supabase/edge-runtime:v1.82.0
    mem_limit: ${{FUNCTIONS_MEMORY_LIMIT:-2g}}
    <<: *restart_policy
    command:
      [
        "start",
        "--user-worker-request-idle-timeout",
        "150000",
        "--event-worker",
        "/home/deno/functions/main/events",
        "--main-service",
        "/home/deno/functions/main"
      ]
    depends_on:
      migrate:
        condition: service_completed_successfully
      auth:
        condition: service_healthy
      rest:
        condition: service_healthy
    healthcheck:
      test: ["CMD-SHELL", "timeout 1 bash -c '</dev/tcp/127.0.0.1/9000'"]
      interval: 5s
      timeout: 5s
      retries: 3
    environment:
      JWT_SECRET: ${{JWT_SECRET}}
      SUPABASE_URL: http://api-gw:8000
      SUPABASE_ANON_KEY: ${{ANON_KEY}}
      SUPABASE_SERVICE_ROLE_KEY: ${{SERVICE_ROLE_KEY}}
      SUPABASE_DB_URL: postgresql://postgres:${{POSTGRES_PASSWORD}}@db:5432/postgres
      VERIFY_JWT: "${{FUNCTIONS_VERIFY_JWT}}"
      SUPABASE_PUBLIC_URL: ${{SUPABASE_PUBLIC_URL}}
    env_file:
      - ./functions.env
    volumes:
      - ./volumes/functions/main:/home/deno/functions/main:ro
      - ./deno.jsonc:/home/deno/deno.jsonc:ro
      - ./function-policy.json:/home/deno/function-policy.json:ro
      - deno-cache:/root/.cache/deno
{mount_lines}
    networks:
      - compat

  templates:
    image: caddy:2.11.9-alpine
    <<: *restart_policy
    volumes:
      - ./templates:/srv:ro
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
    networks:
      - compat

  api-gw:
    image: kong/kong:3.9.5
    <<: *restart_policy
    entrypoint: ["/bin/sh", "/home/kong/kong-entrypoint.sh"]
    ports:
      - "127.0.0.1:${{API_GW_HTTP_PORT}}:8000/tcp"
    depends_on:
      auth:
        condition: service_healthy
      rest:
        condition: service_healthy
      storage:
        condition: service_healthy
      functions:
        condition: service_healthy
      realtime:
        condition: service_healthy
    healthcheck:
      test: ["CMD", "kong", "health"]
      interval: 5s
      timeout: 5s
      retries: 5
    environment:
      KONG_DATABASE: "off"
      KONG_DECLARATIVE_CONFIG: /usr/local/kong/kong.yml
      KONG_ROUTER_FLAVOR: expressions
      KONG_DNS_ORDER: LAST,A,CNAME
      KONG_DNS_NOT_FOUND_TTL: 1
      KONG_DNS_VALID_TTL: 5
      KONG_PLUGINS: request-transformer,cors,key-auth,acl,basic-auth,request-termination,ip-restriction,post-function
      KONG_NGINX_PROXY_PROXY_BUFFER_SIZE: 160k
      KONG_NGINX_PROXY_PROXY_BUFFERS: 64 160k
      KONG_PROXY_ACCESS_LOG: /dev/stdout combined
      SUPABASE_ANON_KEY: ${{ANON_KEY}}
      SUPABASE_SERVICE_KEY: ${{SERVICE_ROLE_KEY}}
      SUPABASE_PUBLISHABLE_KEY: ${{SUPABASE_PUBLISHABLE_KEY:-}}
      SUPABASE_SECRET_KEY: ${{SUPABASE_SECRET_KEY:-}}
      ANON_KEY_ASYMMETRIC: ${{ANON_KEY_ASYMMETRIC:-}}
      SERVICE_ROLE_KEY_ASYMMETRIC: ${{SERVICE_ROLE_KEY_ASYMMETRIC:-}}
      DASHBOARD_USERNAME: ${{DASHBOARD_USERNAME}}
      DASHBOARD_PASSWORD: ${{DASHBOARD_PASSWORD}}
    volumes:
      - ./volumes/api/kong.yml:/home/kong/temp.yml:ro
      - ./volumes/api/kong-entrypoint.sh:/home/kong/kong-entrypoint.sh:ro
    networks:
      compat:
        aliases:
          - kong
          - envoy

volumes:
  db-data:
  db-config:
  storage-data:
  deno-cache:

networks:
  compat:
    driver: bridge
"""


def copytree(src: Path, dst: Path) -> None:
    shutil.copytree(src, dst, dirs_exist_ok=True, symlinks=False)


def write_env_if_missing_or_placeholder(path: Path, text: str) -> None:
    if not path.exists() or "CHANGE_ME_GENERATED" in path.read_text(encoding="utf-8", errors="ignore"):
        path.write_text(text, encoding="utf-8", newline="\n")


def write_functions_env_if_unconfigured(path: Path, text: str) -> None:
    if not path.exists():
        path.write_text(text, encoding="utf-8", newline="\n")
        return
    configured = any(
        line.strip() and not line.lstrip().startswith("#") and "=" in line
        for line in path.read_text(encoding="utf-8", errors="ignore").splitlines()
    )
    if not configured:
        path.write_text(text, encoding="utf-8", newline="\n")


def placeholder_values(product: str) -> dict[str, str]:
    return {
        "API_GW_HTTP_PORT": str(APP_PORTS[product]),
        "PUBLIC_URL": "https://replace-me.invalid",
        "SITE_URL": "https://replace-me.invalid",
        "ADDITIONAL_REDIRECT_URLS": "",
        "POSTGRES_PASSWORD": "CHANGE_ME_GENERATED",
        "JWT_SECRET": "CHANGE_ME_GENERATED",
        "ANON_KEY": "CHANGE_ME_GENERATED",
        "SERVICE_ROLE_KEY": "CHANGE_ME_GENERATED",
        "SECRET_KEY_BASE": "CHANGE_ME_GENERATED",
        "REALTIME_DB_ENC_KEY": "CHANGE_ME_GENERATED",
        "VAULT_ENC_KEY": "CHANGE_ME_GENERATED",
        "S3_PROTOCOL_ACCESS_KEY_ID": "CHANGE_ME_GENERATED",
        "S3_PROTOCOL_ACCESS_KEY_SECRET": "CHANGE_ME_GENERATED",
        "DASHBOARD_PASSWORD": "CHANGE_ME_GENERATED",
    }


def functions_env_placeholder(product: str, inv: dict) -> str:
    secret_lines = [
        "# Product edge-function deployment variables. Uncomment only the lines this deployment configures;",
        "# commented placeholders cannot override source-code fallbacks with accidental empty strings.",
    ]
    envs = sorted(set(inv.get("runtime_env_refs", [])))
    for name in envs:
        secret_lines.append(f"# {name}=")
    for name in LOCAL_SHARED_SECRETS[product]:
        if name not in envs:
            secret_lines.append(f"# {name}=")
    return "\n".join(secret_lines) + "\n"


def rendered_readme(product: str) -> str:
    return (
        f"# Dutiva {product} compatibility runtime\n\n"
        "Generated artifact. Read `backends/compat/README.md` and the runbook before starting it. "
        "Deletion readiness remains false until every blocker in `runtime-manifest.json` is closed by evidence.\n"
    )


def render_product(product: str, output: Path | None = None) -> dict:
    require_product(product)
    inv = inventory_product(product)
    out = (output or (COMPAT / "rendered" / product)).resolve()
    out.mkdir(parents=True, exist_ok=True)
    for sub in ["volumes/db/init", "volumes/api", "volumes/functions", "templates", "scripts"]:
        (out / sub).mkdir(parents=True, exist_ok=True)
    copytree(UPSTREAM / "api", out / "volumes" / "api")
    copytree(UPSTREAM / "functions", out / "volumes" / "functions")
    for name in ["realtime.sql", "webhooks.sql", "roles.sql", "jwt.sql", "logs.sql", "pooler.sql", "privileges.sql", "_supabase.sql", "compat.sql"]:
        shutil.copy2(UPSTREAM / "db" / name, out / "volumes" / "db" / name)
    shutil.copy2(UPSTREAM / "db" / "init" / "data.sql", out / "volumes" / "db" / "init" / "data.sql")
    for name in ["migrate.sh", "configure_runtime.sh", "realtime-entrypoint.sh", "smoke.py", "export_hosted.sh", "export_runtime_bindings.py", "export_storage.py", "import_storage.py", "seed_compat_ledger.py", "restore_bootstrap.sh"]:
        shutil.copy2(SCRIPTS / name, out / "scripts" / name)
        os.chmod(out / "scripts" / name, 0o755)
    deno_src = backend_dir(product) / "functions" / "deno.jsonc"
    if not deno_src.exists():
        deno_src = backend_dir(product) / "functions" / "deno.json"
    if deno_src.exists():
        shutil.copy2(deno_src, out / "deno.jsonc")
    else:
        (out / "deno.jsonc").write_text('{"imports":{}}\n', encoding="utf-8", newline="\n")
    (out / "templates" / "magic_link.html").write_text(magic_link_template(product), encoding="utf-8", newline="\n")
    (out / "Caddyfile").write_text(":80 {\n  root * /srv\n  file_server\n}\n", encoding="utf-8", newline="\n")
    placeholders = placeholder_values(product)
    (out / ".env.example").write_text(env_template(product, placeholders), encoding="utf-8", newline="\n")
    write_env_if_missing_or_placeholder(out / ".env", env_template(product, placeholders))
    functions_placeholder = functions_env_placeholder(product, inv)
    (out / "functions.env.example").write_text(functions_placeholder, encoding="utf-8", newline="\n")
    write_functions_env_if_unconfigured(out / "functions.env", functions_placeholder)
    policy = {f["name"]: f["verify_jwt"] for f in inv["functions"]}
    (out / "function-policy.json").write_text(json.dumps(policy, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    inv["readiness"] = readiness(product, inv)
    manifest = {"schema_version": 1, "rendered_at": dt.datetime.now(dt.timezone.utc).isoformat(), "inventory": inv}
    (out / "runtime-manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    (out / "docker-compose.yml").write_text(compose_yaml(product, inv, out), encoding="utf-8", newline="\n")
    (out / "README.md").write_text(rendered_readme(product), encoding="utf-8", newline="\n")
    return {"product": product, "output": str(out), "functions": len(inv["functions"]), "migrations": inv["migration_inventory"]["count"]}


def parse_env_file(path: Path) -> dict[str, str]:
    result = {}
    if not path.exists():
        return result
    for line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        if not line or line.lstrip().startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        result[key] = value
    return result


def write_secret_file(path: Path, text: str) -> None:
    """Atomically replace a secret file without a readable intermediate state."""
    fd, temporary = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        os.chmod(temporary, 0o600)
        with os.fdopen(fd, "wb") as handle:
            handle.write(text.encode("utf-8"))
        os.replace(temporary, path)
    except Exception:
        try:
            os.close(fd)
        except OSError:
            pass
        Path(temporary).unlink(missing_ok=True)
        raise


def init_env(rendered: Path, public_url: str, site_url: str | None, force: bool = False) -> dict:
    env_path = rendered / ".env"
    if env_path.exists() and not force and "CHANGE_ME_GENERATED" not in env_path.read_text(encoding="utf-8", errors="ignore"):
        raise SystemExit(f"{env_path} already contains generated values; pass --force only if you intend key rotation")
    manifest = json.loads((rendered / "runtime-manifest.json").read_text(encoding="utf-8"))
    product = manifest["inventory"]["product"]
    if not (public_url.startswith("https://") or public_url.startswith("http://127.0.0.1") or public_url.startswith("http://localhost")):
        raise SystemExit("public URL must be HTTPS, except loopback HTTP for local rehearsal")
    existing_env = parse_env_file(env_path)
    existing_postgres_password = existing_env.get("POSTGRES_PASSWORD", "")
    postgres_password = (
        existing_postgres_password
        if force and existing_postgres_password and existing_postgres_password != "CHANGE_ME_GENERATED"
        else secrets.token_urlsafe(36)
    )
    jwt_secret = secrets.token_urlsafe(48)
    anon, service = api_keys(jwt_secret, product)
    values = {
        "API_GW_HTTP_PORT": str(APP_PORTS[product]),
        "PUBLIC_URL": public_url.rstrip("/"),
        "SITE_URL": (site_url or public_url).rstrip("/"),
        "ADDITIONAL_REDIRECT_URLS": "",
        "POSTGRES_PASSWORD": postgres_password,
        "JWT_SECRET": jwt_secret,
        "ANON_KEY": anon,
        "SERVICE_ROLE_KEY": service,
        "SECRET_KEY_BASE": secrets.token_urlsafe(64),
        "REALTIME_DB_ENC_KEY": secrets.token_urlsafe(32),
        "VAULT_ENC_KEY": secrets.token_urlsafe(32),
        "S3_PROTOCOL_ACCESS_KEY_ID": secrets.token_urlsafe(24),
        "S3_PROTOCOL_ACCESS_KEY_SECRET": secrets.token_urlsafe(36),
        "DASHBOARD_PASSWORD": secrets.token_urlsafe(24),
    }
    env_text = env_template(product, values)
    env_text = env_text.replace("API_EXTERNAL_URL=${PUBLIC_URL}", f"API_EXTERNAL_URL={values['PUBLIC_URL']}")
    en, fr = PRODUCT_BRAND[product]
    env_text = env_text.replace(
        "MAILER_SUBJECT_MAGIC_LINK=Your Dutiva sign-in code / Votre code Dutiva",
        f"MAILER_SUBJECT_MAGIC_LINK=Your {en} sign-in code / Votre code {fr}",
    )
    write_secret_file(env_path, env_text)
    fenv_path = rendered / "functions.env"
    existing = parse_env_file(fenv_path)
    keys = sorted(set(existing) | set(manifest["inventory"].get("runtime_env_refs", [])) | set(LOCAL_SHARED_SECRETS[product]))
    lines = []
    for key in keys:
        value = existing.get(key, "")
        if key in LOCAL_SHARED_SECRETS[product] and not value:
            value = secrets.token_urlsafe(32)
        if value or key in LOCAL_SHARED_SECRETS[product]:
            lines.append(f"{key}={value}")
        else:
            lines.append(f"# {key}=")
    write_secret_file(fenv_path, "\n".join(lines) + "\n")
    return {"product": product, "env": str(env_path), "functions_env": str(fenv_path), "public_url": values["PUBLIC_URL"]}


