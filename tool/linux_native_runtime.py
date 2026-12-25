#!/usr/bin/env python3
"""Real Linux native-vault runtime drill for Invest and Wellness."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]

APPS = {
    "invest": {
        "binary": "dutiva_invest",
        "app_id": "ca.dutiva.dutiva_invest",
        "storage_key": "dutiva.invest.db_key.v1",
        "vault": "invest.db",
        "ready": "Sign in",
        "key_store": "This device’s key store couldn’t be used. The encrypted copy was not touched. Unlock or start the key store, then reopen the app; starting fresh cannot repair the key store.",
    },
    "wellness": {
        "binary": "dutiva_wellness",
        "app_id": "ca.dutiva.dutiva_wellness",
        "storage_key": "dutiva.wellness.db_key.v1",
        "vault": "wellness.db",
        "ready": "Member sign-in",
        "key_store": "This device’s key store couldn’t be used. The encrypted copy was not touched. Unlock or start the key store, then reopen the app; starting fresh cannot repair the key store.",
    },
}

SQLITE_MAGIC = b"SQLite format 3\0"


def fail(message: str) -> None:
    raise AssertionError(message)


def run(
    args: list[str],
    *,
    env: dict[str, str] | None = None,
    timeout: float = 10,
    input_text: str | None = None,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        args,
        env=env,
        input=input_text,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=timeout,
        check=False,
    )


def write_bus_config(base: Path) -> Path:
    services = base / "dbus-services"
    sockets = base / "dbus-sockets"
    services.mkdir()
    sockets.mkdir()
    a11y = Path("/usr/share/dbus-1/services/org.a11y.Bus.service")
    if a11y.exists():
        shutil.copy2(a11y, services / a11y.name)
    config = base / "dbus.conf"
    config.write_text(
        '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
        '"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">\n'
        "<busconfig>"
        "<type>session</type>"
        "<keep_umask/>"
        f"<listen>unix:tmpdir={sockets}</listen>"
        "<auth>EXTERNAL</auth>"
        f"<servicedir>{services}</servicedir>"
        '<policy context="default">'
        '<allow send_destination="*" eavesdrop="true"/>'
        '<allow eavesdrop="true"/>'
        '<allow own="*"/>'
        "</policy>"
        "</busconfig>\n"
    )
    return config


class SessionBus:
    def __init__(self, base: Path):
        config = write_bus_config(base)
        result = run(
            [
                "dbus-daemon",
                f"--config-file={config}",
                "--fork",
                "--print-address=1",
                "--print-pid=1",
            ]
        )
        if result.returncode != 0:
            fail(f"dbus-daemon did not start: {result.stderr.strip()}")
        lines = result.stdout.splitlines()
        if len(lines) < 2:
            fail(f"dbus-daemon returned no address/pid: {result.stdout!r}")
        self.address = lines[0].strip()
        self.pid = int(lines[1].strip())

    def close(self) -> None:
        try:
            os.kill(self.pid, signal.SIGTERM)
        except ProcessLookupError:
            return
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            try:
                os.kill(self.pid, 0)
            except ProcessLookupError:
                return
            time.sleep(0.05)
        try:
            os.kill(self.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass


def test_env(base: Path, bus: SessionBus) -> dict[str, str]:
    home = base / "home"
    runtime = base / "runtime"
    home.mkdir()
    runtime.mkdir(mode=0o700)
    env = os.environ.copy()
    env.update(
        {
            "HOME": str(home),
            "XDG_RUNTIME_DIR": str(runtime),
            "DBUS_SESSION_BUS_ADDRESS": bus.address,
            "DISPLAY": os.environ.get("DISPLAY", ":0"),
            "XAUTHORITY": os.environ.get("XAUTHORITY", str(Path.home() / ".Xauthority")),
            # The drill must never read the developer's own application data.
            "XDG_DATA_HOME": str(home / ".local" / "share"),
            "XDG_CONFIG_HOME": str(home / ".config"),
            "XDG_CACHE_HOME": str(home / ".cache"),
        }
    )
    return env


def start_keyring(env: dict[str, str]) -> None:
    result = run(
        ["gnome-keyring-daemon", "--replace", "--unlock", "--components=secrets"],
        env=env,
        input_text="\n",
    )
    if result.returncode != 0:
        fail(f"gnome-keyring-daemon did not start: {result.stderr.strip()}")
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        owned = run(
            [
                "gdbus",
                "call",
                "--session",
                "--dest",
                "org.freedesktop.DBus",
                "--object-path",
                "/org/freedesktop/DBus",
                "--method",
                "org.freedesktop.DBus.NameHasOwner",
                "org.freedesktop.secrets",
            ],
            env=env,
        )
        if "(true,)" in owned.stdout:
            return
        time.sleep(0.1)
    fail("org.freedesktop.secrets did not appear on the disposable session bus")


def secret_service_present(env: dict[str, str]) -> bool:
    owned = run(
        [
            "gdbus",
            "call",
            "--session",
            "--dest",
            "org.freedesktop.DBus",
            "--object-path",
            "/org/freedesktop/DBus",
            "--method",
            "org.freedesktop.DBus.NameHasOwner",
            "org.freedesktop.secrets",
        ],
        env=env,
    )
    return "(true,)" in owned.stdout


_SECRET_SCHEMA = None


def secret_schema():
    # The plugin's schema name is an implementation detail (and in the
    # currently deployed Linux plugin it is not stable public data). Search
    # only the exact application account attribute instead; the drill then
    # requires exactly one matching item before reading or replacing it.
    global _SECRET_SCHEMA
    if _SECRET_SCHEMA is None:
        import gi

        gi.require_version("Secret", "1")
        from gi.repository import Secret

        _SECRET_SCHEMA = Secret.Schema.new(
            "ca.dutiva.validation",
            Secret.SchemaFlags.DONT_MATCH_NAME,
            {"account": Secret.SchemaAttributeType.STRING},
        )
    return _SECRET_SCHEMA


def secret_items(account: str):
    import gi

    gi.require_version("Secret", "1")
    from gi.repository import Secret

    return Secret.password_search_sync(
        secret_schema(),
        {"account": account},
        Secret.SearchFlags.ALL,
        None,
    )


def secret_item(account: str):
    items = secret_items(account)
    if not items:
        return None
    if len(items) != 1:
        fail(f"{account} has {len(items)} secure-storage items")
    return items[0]


def secret_password_lookup(account: str) -> str | None:
    item = secret_item(account)
    if item is None:
        return None
    if not item.load_secret_sync(None):
        fail(f"could not load {account} secure-storage item")
    return item.get_secret().get_text()


def secret_password_store(account: str, label: str, raw: str) -> None:
    import gi

    gi.require_version("Secret", "1")
    from gi.repository import Secret

    item = secret_item(account)
    if item is None:
        fail(f"{account} has no secure-storage item to replace")
    value = Secret.Value.new(raw, -1, "text/plain")
    if not item.set_secret_sync(value, None):
        fail(f"could not store {account} secure-storage item")


def secret_raw(env: dict[str, str], app_id: str) -> str | None:
    return secret_password_lookup(f"{app_id}.secureStorage")


def store_secret_raw(env: dict[str, str], app_id: str, raw: str) -> None:
    # The raw value can contain synthetic key material. It stays inside the
    # disposable Secret Service and is never written to the harness log.
    secret_password_store(
        f"{app_id}.secureStorage",
        f"{app_id}/FlutterSecureStorage",
        raw,
    )


def secret_json(env: dict[str, str], app_id: str) -> dict[str, str] | None:
    raw = secret_raw(env, app_id)
    if raw is None:
        return None
    try:
        value = json.loads(raw)
    except json.JSONDecodeError:
        fail(f"{app_id} secure-storage item is not JSON")
    if not isinstance(value, dict) or not all(isinstance(k, str) and isinstance(v, str) for k, v in value.items()):
        fail(f"{app_id} secure-storage item is not a string map")
    return value



def bundle_path(app: str) -> Path:
    spec = APPS[app]
    for mode in ("profile", "release", "debug"):
        path = ROOT / "apps" / app / "build" / "linux" / "x64" / mode / "bundle" / spec["binary"]
        if path.exists():
            return path
    fail(
        f"{app} has no Linux bundle; build it first, for example "
        f"flutter build linux --profile in apps/{app}"
    )


def vault_candidates(home: Path, app: str) -> list[Path]:
    spec = APPS[app]
    base = home / ".local" / "share"
    return [
        base / spec["app_id"] / spec["vault"],
        base / spec["binary"] / spec["vault"],
    ]


def vault_path(home: Path, app: str) -> Path:
    candidates = vault_candidates(home, app)
    existing = [path for path in candidates if path.exists()]
    if len(existing) != 1:
        fail(f"{app} vault path candidates found {len(existing)}: {existing}")
    return existing[0]


def owner_only(path: Path) -> bool:
    return stat.S_IMODE(path.stat().st_mode) & 0o077 == 0


def vault_facts(path: Path) -> dict[str, object]:
    if not path.exists() or path.stat().st_size == 0:
        fail(f"vault {path} is missing or empty")
    head = path.read_bytes()[:16]
    if head == SQLITE_MAGIC:
        fail(f"vault {path} starts with plaintext SQLite magic")
    if not owner_only(path):
        fail(f"vault {path} is not owner-only: {oct(stat.S_IMODE(path.stat().st_mode))}")
    sidecars = []
    for suffix in ("-wal", "-shm"):
        side = Path(str(path) + suffix)
        if side.exists() and not owner_only(side):
            fail(f"vault sidecar {side} is not owner-only")
        if side.exists():
            sidecars.append(side.name)
    st = path.stat()
    return {
        "size": st.st_size,
        "inode": st.st_ino,
        "device": st.st_dev,
        "ciphertext": True,
        "owner_only": True,
        "sidecars": sidecars,
    }


def collect_accessibility_text(timeout: float = 12) -> tuple[set[str], list[str]]:
    import pyatspi

    texts: set[str] = set()
    apps: list[str] = []
    deadline = time.monotonic() + timeout

    def walk(node, depth: int = 0) -> None:
        if depth > 80:
            return
        try:
            name = node.name
        except Exception:
            return
        if name:
            texts.add(name)
        try:
            count = node.childCount
        except Exception:
            return
        for index in range(count):
            try:
                walk(node.getChildAtIndex(index), depth + 1)
            except Exception:
                continue

    while time.monotonic() < deadline:
        texts.clear()
        apps.clear()
        try:
            desktop = pyatspi.Registry.getDesktop(0)
            for index in range(desktop.childCount):
                app = desktop.getChildAtIndex(index)
                try:
                    apps.append(app.name)
                except Exception:
                    pass
                walk(app)
        except Exception:
            pass
        if texts:
            return set(texts), list(apps)
        time.sleep(0.2)
    return set(texts), list(apps)


def wait_for_text(predicate, timeout: float = 20) -> tuple[set[str], list[str]]:
    deadline = time.monotonic() + timeout
    last = (set(), [])
    while time.monotonic() < deadline:
        last = collect_accessibility_text(1)
        if predicate(last[0]):
            return last
        time.sleep(0.2)
    return last


def xdotool_window(pid: int) -> str | None:
    if shutil.which("xdotool") is None:
        return None
    result = run(["xdotool", "search", "--pid", str(pid)], timeout=4)
    ids = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    return ids[-1] if result.returncode == 0 and ids else None


def launch(binary: Path, env: dict[str, str]) -> subprocess.Popen[str]:
    return subprocess.Popen(
        [str(binary)],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        start_new_session=True,
    )


def stop_process(process: subprocess.Popen[str]) -> str:
    # Flutter Linux uses a GApplication; a launcher can hand control to an
    # application process and exit. The process is launched in its own
    # session, so terminate the whole group rather than only the launcher.
    try:
        os.killpg(process.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        process.wait(timeout=6)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait(timeout=3)
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    output = ""
    if process.stdout is not None:
        try:
            output = process.stdout.read()
        except Exception:
            output = ""
    return output


def validate_key(spec: dict[str, str], data: dict[str, str]) -> str:
    key = data.get(spec["storage_key"])
    if key is None:
        fail(f"{spec['binary']} wrote no product vault key")
    if set(data) != {spec["storage_key"]}:
        fail(f"{spec['binary']} secure-storage item has unexpected keys: {sorted(data)}")
    if not re.fullmatch(r"[0-9a-f]{64}", key):
        fail(f"{spec['binary']} vault key is not 32 bytes of hex")
    return key


def run_ready_cycle(app: str, env: dict[str, str], home: Path) -> tuple[dict[str, object], str]:
    spec = APPS[app]
    binary = bundle_path(app)
    first = launch(binary, env)
    first_output = ""
    try:
        candidates = vault_candidates(home, app)
        deadline = time.monotonic() + 25
        while time.monotonic() < deadline:
            if any(path.exists() and path.stat().st_size > 0 for path in candidates):
                break
            if first.poll() is not None:
                break
            time.sleep(0.1)
        if first.poll() is not None:
            output = stop_process(first)
            fail(f"{app} exited before creating/opening its vault (rc {first.returncode}): {output[-1000:]}")
        path = vault_path(home, app)
        facts = vault_facts(path)
        texts, apps_seen = wait_for_text(lambda found: spec["ready"] in found, timeout=25)
        if spec["ready"] not in texts:
            fail(f"{app} did not expose its signed-out screen in AT-SPI; apps={apps_seen}, text sample={sorted(texts)[:30]}")
        if first.poll() is not None:
            fail(f"{app} exited after exposing its signed-out screen (rc {first.returncode})")
        window = xdotool_window(first.pid)
        if window is None:
            # Flutter sometimes embeds the window under a child shell pid. A
            # process that stays live plus AT-SPI text is stronger evidence;
            # report but do not require xdotool's pid mapping.
            window = ""
        time.sleep(1)
        if first.poll() is not None:
            fail(f"{app} was not stable after first boot (rc {first.returncode})")
    finally:
        first_output = stop_process(first)

    data1 = secret_json(env, spec["app_id"])
    if data1 is None:
        fail(f"{app} wrote no libsecret item")
    key1 = validate_key(spec, data1)
    facts1 = vault_facts(path)
    identity1 = (facts1["device"], facts1["inode"])

    second = launch(binary, env)
    try:
        texts, apps_seen = wait_for_text(lambda found: spec["ready"] in found, timeout=25)
        if spec["ready"] not in texts:
            fail(f"{app} did not reopen to its signed-out screen; apps={apps_seen}, text sample={sorted(texts)[:30]}")
        time.sleep(1)
        if second.poll() is not None:
            fail(f"{app} was not stable after reopening (rc {second.returncode})")
        facts2 = vault_facts(path)
        if (facts2["device"], facts2["inode"]) != identity1:
            fail(f"{app} replaced its vault file instead of reopening it")
    finally:
        stop_process(second)

    data2 = secret_json(env, spec["app_id"])
    if data2 is None:
        fail(f"{app} lost its libsecret item across restart")
    key2 = validate_key(spec, data2)
    if key1 != key2:
        fail(f"{app} replaced its vault key across restart")
    return (
        {
            "first_stdout_tail_sha256": hashlib.sha256(first_output.encode()).hexdigest() if first_output else None,
            "vault_size": facts1["size"],
            "key_stable": True,
            "file_reused": True,
            "ciphertext": True,
            "owner_only": True,
            "accessibility_ready": spec["ready"],
            "keychain_account": spec["app_id"] + ".secureStorage",
        },
        key2,
    )


def run_malformed_key_check(app: str, env: dict[str, str]) -> dict[str, object]:
    spec = APPS[app]
    original = secret_raw(env, spec["app_id"])
    if original is None:
        fail(f"{app} has no secure-storage item before the malformed-key check")
    data = secret_json(env, spec["app_id"])
    if data is None:
        fail(f"{app} secure-storage item disappeared before the malformed-key check")
    malformed_data = dict(data)
    malformed_data[spec["storage_key"]] = "bad"
    malformed = json.dumps(malformed_data, separators=(",", ":"))
    store_secret_raw(env, spec["app_id"], malformed)
    process = launch(bundle_path(app), env)
    try:
        texts, apps_seen = wait_for_text(lambda found: spec["key_store"] in found, timeout=20)
        time.sleep(1)
        exited = process.poll()
    finally:
        stop_process(process)
    after = secret_raw(env, spec["app_id"])
    rewrote = after != malformed
    if rewrote:
        # Restore the original before failing so the disposable keyring is left
        # in its valid state even when the product behavior is wrong.
        store_secret_raw(env, spec["app_id"], original)
    if spec["key_store"] not in texts:
        fail(
            f"{app} did not expose the key-store failure for malformed key material "
            f"(rewrote_key={rewrote}); apps={apps_seen}, text sample={sorted(texts)[:30]}"
        )
    if any("Start fresh on this device" in text for text in texts):
        fail(f"{app} offered destructive vault recovery for malformed key material (rewrote_key={rewrote})")
    if exited is not None:
        fail(f"{app} exited on malformed key material (rc {exited}, rewrote_key={rewrote})")
    if rewrote:
        fail(f"{app} rewrote malformed vault-key material instead of failing closed")
    store_secret_raw(env, spec["app_id"], original)
    restored = secret_raw(env, spec["app_id"])
    if restored != original:
        fail(f"could not byte-restore {app} secure-storage item after malformed-key check")
    process = launch(bundle_path(app), env)
    try:
        texts, apps_seen = wait_for_text(lambda found: spec["ready"] in found, timeout=20)
        if spec["ready"] not in texts:
            fail(f"{app} did not reopen after its valid key material was restored; apps={apps_seen}")
    finally:
        stop_process(process)
    return {
        "malformed_preserved": True,
        "non_destructive_copy": True,
        "no_recovery_action": True,
        "valid_key_restored": True,
    }


def run_missing_service_probe(app: str, env: dict[str, str]) -> dict[str, object]:
    if secret_service_present(env):
        fail("missing-service probe unexpectedly has org.freedesktop.secrets")
    process = launch(bundle_path(app), env)
    output = ""
    try:
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline and process.poll() is None:
            time.sleep(0.2)
        texts, apps_seen = collect_accessibility_text(2)
        rc = process.poll()
        result: dict[str, object] = {
            "process_running_after_15s": rc is None,
            "returncode": rc,
            "accessibility_text": sorted(texts),
            "accessibility_apps": apps_seen,
        }
    finally:
        output = stop_process(process)
    result["stdout_tail"] = output[-2000:]
    return result


def run_missing_service_check(app: str, env: dict[str, str], home: Path) -> dict[str, object]:
    spec = APPS[app]
    probe = run_missing_service_probe(app, env)
    texts = set(probe["accessibility_text"])
    if probe["process_running_after_15s"] is not True:
        fail(f"{app} exited when the key store was unavailable (rc {probe['returncode']})")
    if spec["key_store"] not in texts:
        fail(
            f"{app} did not expose the non-destructive key-store explanation; "
            f"text sample={sorted(texts)[:30]}"
        )
    if any("Start fresh on this device" in text for text in texts):
        fail(f"{app} offered destructive vault recovery for a key-store failure")
    if any(path.exists() for path in vault_candidates(home, app)):
        fail(f"{app} created or touched its vault before the key store opened")
    return {
        "process_running": True,
        "non_destructive_copy": True,
        "no_recovery_action": True,
        "vault_untouched": True,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apps", default="invest,wellness")
    parser.add_argument("--missing-service-probe", action="store_true")
    parser.add_argument("--missing-service-check", action="store_true")
    parser.add_argument("--json-out", type=Path)
    args = parser.parse_args()
    selected = [name.strip() for name in args.apps.split(",") if name.strip()]
    unknown = sorted(set(selected) - set(APPS))
    if unknown:
        print(f"unknown apps: {unknown}", file=sys.stderr)
        return 64

    results: dict[str, object] = {}
    with tempfile.TemporaryDirectory(prefix="dutiva-linux-runtime-") as td:
        base = Path(td)
        bus = SessionBus(base)
        # pyatspi reads the session-bus address when its Registry is first
        # created, so the harness itself must join the disposable bus before
        # the first accessibility query.
        os.environ["DBUS_SESSION_BUS_ADDRESS"] = bus.address
        try:
            env = test_env(base, bus)
            if args.missing_service_probe:
                results["missing_service"] = {
                    app: run_missing_service_probe(app, env) for app in selected
                }
            else:
                home = base / "home"
                if args.missing_service_check:
                    results["missing_service"] = {
                        app: run_missing_service_check(app, env, home) for app in selected
                    }
                start_keyring(env)
                keys: dict[str, str] = {}
                for app in selected:
                    results[app], keys[app] = run_ready_cycle(app, env, home)
                for app in selected:
                    results[app]["malformed_key"] = run_malformed_key_check(app, env)
                for index, left in enumerate(selected):
                    for right in selected[index + 1 :]:
                        if keys[left] == keys[right]:
                            fail(f"{left} and {right} share a native vault key")
                # Each product already proved its exact application-id item and
                # single product key inside run_ready_cycle. Nothing is shared.
        finally:
            bus.close()

    encoded = json.dumps(results, indent=2, sort_keys=True)
    if args.json_out:
        args.json_out.write_text(encoded + "\n")
    print(encoded)
    print("linux native runtime: passed")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as exc:
        print(f"linux native runtime: FAIL: {exc}", file=sys.stderr)
        raise SystemExit(1)
