#!/usr/bin/env python3
"""Executable regression checks for deployment-input immutability."""

from pathlib import Path
import hashlib
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "tool" / "verify_source_revision.sh"
CHECKOUT = ROOT / "tool" / "checkout_pinned_source.sh"


def run(*args: str, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        args,
        cwd=cwd,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )


def git(repo: Path, *args: str) -> None:
    result = run("git", "-C", str(repo), *args)
    assert result.returncode == 0, result.stderr


def commit_all(repo: Path, message: str) -> None:
    env = {
        **os.environ,
        "GIT_AUTHOR_NAME": "Deployment test",
        "GIT_AUTHOR_EMAIL": "test@example.invalid",
        "GIT_COMMITTER_NAME": "Deployment test",
        "GIT_COMMITTER_EMAIL": "test@example.invalid",
    }
    result = subprocess.run(
        ["git", "-C", str(repo), "add", "."], text=True, capture_output=True, check=False
    )
    assert result.returncode == 0, result.stderr
    result = subprocess.run(
        ["git", "-C", str(repo), "commit", "-q", "-m", message],
        text=True,
        capture_output=True,
        check=False,
        env=env,
    )
    assert result.returncode == 0, result.stderr


def write_executable(path: Path, text: str) -> None:
    path.write_text(text)
    path.chmod(0o755)


def fake_wellness_web(root: Path) -> None:
    """A complete-looking hardened Wellness browser build in the ignored tree."""
    files = [
        "main.dart.wasm",
        "pkg/dutiva_bridge.js",
        "pkg/dutiva_bridge_bg.wasm",
        "ear/vendor/transformers.min.js",
        "ear/vendor/ort-wasm-simd-threaded.mjs",
        "ear/vendor/ort-wasm-simd-threaded.wasm",
        "ear/vendor/VERSIONS.txt",
        "ear/vendor/LICENSE-transformers.txt",
        "mind/worker.js",
        "mind/vendor/litertlm.js",
        "mind/vendor/VERSIONS.txt",
        "mind/vendor/LICENSE-litert-lm.txt",
        "mind/vendor/litertlm_wasm_internal.js",
        "mind/vendor/litertlm_wasm_internal.wasm",
        "mind/vendor/litertlm_wasm_asyncify_internal.js",
        "mind/vendor/litertlm_wasm_asyncify_internal.wasm",
        "mind/vendor/litertlm_wasm_compat_internal.js",
        "mind/vendor/litertlm_wasm_compat_internal.wasm",
        "mind/vendor/litertlm_wasm_compat_asyncify_internal.js",
        "mind/vendor/litertlm_wasm_compat_asyncify_internal.wasm",
        "june/vendor/june.js",
        "june/vendor/june_bg.wasm",
        "june/vendor/june_simd_bg.wasm",
    ]
    base = root / "apps" / "wellness" / "build" / "web"
    base.mkdir(parents=True)
    (base / "index.html").write_text('<html><head><base href="/app/"></head></html>')
    for name in files:
        path = base / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(("fixture " + name + "\n").encode())

    digest_input = []
    for name in files:
        result = run("sha256sum", name, cwd=base)
        assert result.returncode == 0, result.stderr
        digest_input.append(result.stdout)
    asset_sha = hashlib.sha256("".join(digest_input).encode()).hexdigest()
    (root / "apps" / "wellness" / "build" / "web-deploy.env").write_text(
        f"head={git_head(root)}\n"
        "worktree_clean=1\n"
        f"asset_sha256={asset_sha}\n"
        "complete=1\n"
        "vault_passkey_preview=0\n"
        "built_utc=2026-01-01T00:00:00Z\n"
    )


def deploy_fixture(base: Path) -> tuple[Path, Path, Path]:
    """A minimal committed deployment root and one committed sibling input."""
    root = base / "root"
    sibling = base / "wellness-site"
    fakebin = base / "bin"
    for path in (root, sibling, fakebin):
        path.mkdir(parents=True)

    for tool in ("deploy_web.sh", "verify_source_revision.sh"):
        target = root / "tool" / tool
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / "tool" / tool, target)
    (root / ".gitignore").write_text("build/\n")
    (root / "site" / "public").mkdir(parents=True)
    (root / "site" / "public" / "index.html").write_text("fixture")
    (root / "site" / "vercel.json").write_text("{}")
    (root / "deploy" / "api").mkdir(parents=True)
    (root / "deploy" / "models").mkdir(parents=True)
    (root / "deploy" / "sw.js").write_text("fixture")
    (root / "deploy" / "middleware.js").write_text("fixture")
    git(root, "init", "-q")
    commit_all(root, "deployment root")
    fake_wellness_web(root)

    (sibling / "package.json").write_text('{"scripts":{"build":"build"}}\n')
    (sibling / ".gitignore").write_text("dist/\n")
    git(sibling, "init", "-q")
    commit_all(sibling, "site input")

    write_executable(
        fakebin / "npm",
        """#!/bin/sh
if [ "$1" = run ] && [ "$2" = build ]; then
  mkdir -p dist
  echo fixture > dist/index.html
  exit 0
fi
echo unexpected npm call >&2
exit 9
""",
    )
    write_executable(
        fakebin / "dart",
        """#!/bin/sh
out=
while [ $# -gt 0 ]; do
  if [ "$1" = --out ]; then shift; out=$1; fi
  shift
done
[ -n "$out" ] && printf '{}' > "$out"
exit 0
""",
    )
    return root, sibling, fakebin


def run_deploy(root: Path, sibling: Path, fakebin: Path, build_site: bool = True) -> subprocess.CompletedProcess[str]:
    env = {
        **os.environ,
        "PATH": f"{fakebin}:{os.environ['PATH']}",
        "WELLNESS_SUPABASE_URL": "https://example.invalid",
        "WELLNESS_SUPABASE_ANON_KEY": "public-fixture",
    }
    return subprocess.run(
        [
            "bash",
            "tool/deploy_web.sh",
            "--no-deploy",
            "--no-react",
            *(["--sites", "wellness"] if build_site else []),
            "--wellness-site",
            str(sibling),
            "--prod",
        ],
        cwd=root,
        env=env,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )


def main() -> None:
    with tempfile.TemporaryDirectory() as td:
        repo = Path(td) / "input"
        repo.mkdir()
        git(repo, "init", "-q")
        git(repo, "config", "user.email", "test@example.invalid")
        git(repo, "config", "user.name", "Deployment test")
        (repo / "source.txt").write_text("committed input\n")
        git(repo, "add", "source.txt")
        git(repo, "commit", "-q", "-m", "input")
        head = git_head(repo)

        clean = run(str(HELPER), "fixture", str(repo))
        assert clean.returncode == 0, clean.stderr
        assert clean.stdout.strip() == head

        (repo / "untracked.txt").write_text("not committed\n")
        untracked = run(str(HELPER), "fixture", str(repo))
        assert untracked.returncode != 0
        assert "dirty" in untracked.stderr
        (repo / "untracked.txt").unlink()

        (repo / "source.txt").write_text("changed after commit\n")
        modified = run(str(HELPER), "fixture", str(repo))
        assert modified.returncode != 0
        assert "dirty" in modified.stderr

        outside = Path(td) / "outside"
        outside.mkdir()
        unversioned = run(str(HELPER), "fixture", str(outside))
        assert unversioned.returncode != 0
        assert "not a git worktree" in unversioned.stderr

        # The sibling deployment repositories use Git's SHA-256 object format.
        # A pin is still exact and immutable; only its object-ID length and the
        # repository format used for the fetch differ.
        repo256 = Path(td) / "input-sha256"
        repo256.mkdir()
        git(repo256, "init", "-q", "--object-format=sha256")
        git(repo256, "config", "user.email", "test@example.invalid")
        git(repo256, "config", "user.name", "Deployment test")
        (repo256 / "source.txt").write_text("committed sha256 input\n")
        git(repo256, "add", "source.txt")
        git(repo256, "commit", "-q", "-m", "sha256 input")
        head256 = git_head(repo256)
        assert len(head256) == 64

        clean256 = run(str(HELPER), "fixture", str(repo256))
        assert clean256.returncode == 0, clean256.stderr
        assert clean256.stdout.strip() == head256

        checkout1 = Path(td) / "checkout-sha1"
        fetched1 = run(str(CHECKOUT), "fixture", head, str(repo), str(checkout1))
        assert fetched1.returncode == 0, fetched1.stderr
        assert fetched1.stdout.strip() == head
        assert git_head(checkout1) == head

        checkout256 = Path(td) / "checkout-sha256"
        fetched256 = run(str(CHECKOUT), "fixture", head256, str(repo256), str(checkout256))
        assert fetched256.returncode == 0, fetched256.stderr
        assert fetched256.stdout.strip() == head256
        assert git_head(checkout256) == head256
        object_format = run("git", "-C", str(checkout256), "rev-parse", "--show-object-format")
        assert object_format.returncode == 0, object_format.stderr
        assert object_format.stdout.strip() == "sha256"

        malformed = run(str(CHECKOUT), "fixture", head256[:-1], str(repo256), str(Path(td) / "bad"))
        assert malformed.returncode != 0
        assert "missing or invalid pinned commit" in malformed.stderr

        reused = run(str(CHECKOUT), "fixture", head256, str(repo256), str(checkout256))
        assert reused.returncode != 0
        assert "refusing reused deployment input state" in reused.stderr

    deploy = (ROOT / "tool" / "deploy_web.sh").read_text()
    ci = (ROOT / ".gitlab-ci.yml").read_text()
    for needle in (
        'require_source_revision dutiva-platform "$root"',
        'require_source_revision hr-react "$react"',
        'require_source_revision "$app-site" "$repo"',
        'source-revisions.env',
        'tool/vercel_deploy.py',
    ):
        assert needle in deploy, needle
    assert "resource_group: production-web" in ci
    assert ci.count("bash tool/checkout_pinned_source.sh") == 3
    assert "checkout_pinned()" not in ci
    assert os.access(CHECKOUT, os.X_OK)
    checkout_text = CHECKOUT.read_text()
    for needle in (
        '^([0-9a-f]{40}|[0-9a-f]{64})$',
        'format=sha256',
        '--object-format="$format"',
        'if [[ "$actual" != "$sha" ]]; then',
        'cat-file -t "$sha")" != commit',
        'refusing reused deployment input state',
    ):
        assert needle in checkout_text, needle

    with tempfile.TemporaryDirectory() as td:
        root, sibling, fakebin = deploy_fixture(Path(td))
        clean_deploy = run_deploy(root, sibling, fakebin)
        assert clean_deploy.returncode == 0, clean_deploy.stderr + clean_deploy.stdout
        manifest = (root / "build" / "deploy" / "source-revisions.env").read_text()
        assert f"wellness_site={git_head(sibling)}" in manifest
        assert "hr_react=not-included" in manifest
        assert (root / "build" / "deploy" / "public" / "_wellness_site" / "index.html").exists()

        (sibling / "dist" / "index.html").write_text("tampered after build\n")
        stale_deploy = run_deploy(root, sibling, fakebin, build_site=False)
        assert stale_deploy.returncode != 0
        assert "files changed after the hardened build" in stale_deploy.stderr
        (sibling / "dist" / "index.html").write_text("fixture\n")

        (sibling / "package.json").write_text('{"scripts":{"build":"build"}}\n# dirty\n')
        dirty_deploy = run_deploy(root, sibling, fakebin)
        assert dirty_deploy.returncode != 0
        assert "dirty" in dirty_deploy.stderr
        git(sibling, "checkout", "--", "package.json")

        write_executable(
            fakebin / "npm",
            """#!/bin/sh
if [ "$1" = run ] && [ "$2" = build ]; then
  mkdir -p dist
  echo fixture > dist/index.html
  echo mutation >> package.json
  git add package.json
  GIT_AUTHOR_NAME='Deployment test' GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME='Deployment test' GIT_COMMITTER_EMAIL=test@example.invalid git commit -q -m mutation
  exit 0
fi
echo unexpected npm call >&2
exit 9
""",
        )
        before = git_head(sibling)
        mutated_deploy = run_deploy(root, sibling, fakebin)
        assert mutated_deploy.returncode != 0
        assert f"wellness-site changed from {before}" in mutated_deploy.stderr

    print("deploy immutability: clean SHA-1/SHA-256 inputs accepted; dirty, unversioned and mutable inputs rejected")


def git_head(repo: Path) -> str:
    result = run("git", "-C", str(repo), "rev-parse", "HEAD")
    assert result.returncode == 0, result.stderr
    return result.stdout.strip()


if __name__ == "__main__":
    main()
