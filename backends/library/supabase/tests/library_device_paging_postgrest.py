#!/usr/bin/env python3
"""Disposable Supabase evidence for complete hosted Library device paging."""
import json
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[4]
PROJECT = ROOT / "backends/library"


def run(args, cwd=None, env=None, check=True):
    result = subprocess.run(
        args, cwd=cwd, env=env, text=True,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    if check and result.returncode != 0:
        raise RuntimeError(f"{' '.join(map(str, args))} failed\n{result.stdout}")
    return result


def cli(args, check=True):
    env = os.environ.copy()
    env["PATH"] = "/home/ubuntu/.nvm/versions/node/v24.22.3/bin" + os.pathsep + env.get("PATH", "")
    supabase = os.environ.get("SUPABASE_CLI") or shutil.which("supabase") or (
        "/home/ubuntu/toolchain/supabase-cli/node_modules/@supabase/cli-linux-x64/bin/supabase"
    )
    return run([supabase, *args], cwd=PROJECT, env=env, check=check)


def status_or_none():
    result = cli(["status", "-o", "json"], check=False)
    if result.returncode != 0:
        return None
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError:
        return None


def main():
    started = False
    try:
        status = status_or_none()
        if status is None:
            cli(["start"])
            started = True
            status = status_or_none()
        if not status:
            raise RuntimeError("local Supabase status unavailable")
        cli(["db", "reset", "--yes"])
        env = os.environ.copy()
        env.update({
            "LIBRARY_AUTH_API_URL": status["API_URL"],
            "LIBRARY_AUTH_ANON_KEY": status["ANON_KEY"],
            "LIBRARY_AUTH_MAILPIT_URL": status.get("MAILPIT_URL", "http://127.0.0.1:54324"),
            "LIBRARY_AUTH_DB_URL": status["DB_URL"],
        })
        cargo = shutil.which("cargo") or "/home/ubuntu/.cargo/bin/cargo"
        result = run([
            cargo, "test", "-q", "-p", "dutiva-core", "--no-default-features",
            "--features", "library", "library_live_device_inventory_paging",
            "--", "--ignored", "--nocapture",
        ], cwd=ROOT, env=env, check=False)
        print(result.stdout, end="")
        if result.returncode != 0:
            raise RuntimeError("library device paging core validation failed")
        if "LIBRARY_LIVE_DEVICE_PAGING_PASSED" not in result.stdout:
            raise RuntimeError("library device paging completion marker absent")
        print("LIBRARY DEVICE PAGING POSTGREST PASSED")
    finally:
        if started:
            cli(["stop"], check=False)


if __name__ == "__main__":
    main()
