"""Disposable loop-device checks for owner-only file writes.

The harness writes only synthetic bytes to small loop-mounted images. It is
Linux filesystem evidence, never proof for every filesystem or a physical
device.
"""
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
PROBE = ROOT / 'packages/dutiva_files/tool/write_probe.dart'


def run(*args, check=True, timeout=30, cwd=None, env=None):
    return subprocess.run(args, text=True, capture_output=True, check=check, timeout=timeout,
                          cwd=cwd, env=env)


class OwnerOnlyFilesystemTest(unittest.TestCase):
    def setUp(self):
        if os.name != 'posix' or not shutil.which('sudo'):
            raise unittest.SkipTest('Linux loop-mount validation requires posix sudo')
        if run('sudo', '-n', 'true', check=False).returncode != 0:
            raise unittest.SkipTest('passwordless sudo is required')
        for tool in ('mkfs.ext4', 'mkfs.vfat', 'mount', 'umount'):
            if not shutil.which(tool):
                raise unittest.SkipTest(f'{tool} is required')
        self.base = Path(tempfile.mkdtemp(prefix='dutiva-owner-fs-'))
        self.mountpoint = self.base / 'mnt'
        self.mountpoint.mkdir()
        self.addCleanup(self.cleanup)

    def cleanup(self):
        subprocess.run(['sudo', '-n', 'umount', str(self.mountpoint)], check=False,
                       capture_output=True, timeout=10)
        shutil.rmtree(self.base, ignore_errors=True)

    def mount(self, kind):
        image = self.base / f'{kind}.img'
        with image.open('wb') as target:
            target.truncate(8 * 1024 * 1024)
        if kind == 'ext4':
            run('mkfs.ext4', '-q', str(image))
            options = 'loop'
        else:
            run('mkfs.vfat', str(image))
            options = f'loop,uid={os.getuid()},gid={os.getgid()}'
        run('sudo', '-n', 'mount', '-o', options, str(image), str(self.mountpoint))
        if kind == 'ext4':
            run('sudo', '-n', 'chown', f'{os.getuid()}:{os.getgid()}', str(self.mountpoint))

    def probe(self, target):
        return run('dart', '--packages=.dart_tool/package_config.json', str(PROBE), str(target),
                   check=False, cwd=ROOT)

    def entries(self):
        return sorted(entry.name for entry in self.mountpoint.iterdir())

    def test_ext4_write_is_exact_and_owner_only(self):
        self.mount('ext4')
        target = self.mountpoint / 'secret.txt'
        result = self.probe(target)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(target.read_text(), 'secret')
        self.assertEqual(oct(target.stat().st_mode & 0o777), '0o600')
        self.assertIn('secret.txt', self.entries())

    def test_vfat_fails_closed_without_target_or_partial_file(self):
        self.mount('vfat')
        target = self.mountpoint / 'secret.txt'
        result = self.probe(target)
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn('OwnerOnlyFileFailure', result.stdout)
        self.assertFalse(target.exists())
        self.assertEqual(self.entries(), [])


if __name__ == '__main__':
    unittest.main()
