"""Disposable loop-device checks for owner-only file writes.

The harness writes only synthetic bytes to small loop-mounted images. It is
Linux filesystem evidence, never proof for every filesystem or a physical
device.
"""
import errno
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
PROBE = ROOT / 'packages/dutiva_files/tool/write_probe.dart'
HIDE_TARGET_SOURCE = ROOT / 'packages/dutiva_files/tool/hide_target.c'


def run(*args, check=True, timeout=30, cwd=None, env=None):
    return subprocess.run(args, text=True, capture_output=True, check=check, timeout=timeout,
                          cwd=cwd, env=env)


class OwnerOnlyFilesystemTest(unittest.TestCase):
    def setUp(self):
        if os.name != 'posix' or not shutil.which('sudo'):
            raise unittest.SkipTest('Linux loop-mount validation requires posix sudo')
        if run('sudo', '-n', 'true', check=False).returncode != 0:
            raise unittest.SkipTest('passwordless sudo is required')
        for tool in ('mkfs.ext4', 'mkfs.vfat', 'mount', 'umount', 'strace'):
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

    def probe_args(self, target):
        return ['dart', '--packages=.dart_tool/package_config.json', str(PROBE), str(target)]

    def probe(self, target, env=None):
        return run(*self.probe_args(target), check=False, cwd=ROOT, env=env)

    def traced_probe(self, target):
        trace = self.base / 'write.strace'
        result = run(
            'strace', '-f', '-o', str(trace),
            '-e', 'trace=fsync,fdatasync,rename,renameat,renameat2,link',
            *self.probe_args(target), check=False, cwd=ROOT,
        )
        return result, trace.read_text()

    def hide_target_env(self, target):
        if not shutil.which('cc'):
            raise unittest.SkipTest('cc is required for the hidden-target race probe')
        library = self.base / 'hide_target.so'
        run(
            'cc', '-shared', '-fPIC', '-O2', '-o', str(library),
            str(HIDE_TARGET_SOURCE), '-ldl',
        )
        env = os.environ.copy()
        env['LD_PRELOAD'] = str(library)
        env['HIDE_TARGET'] = str(target)
        return env

    def fill_mount(self):
        fill = self.mountpoint / 'full'
        fd = os.open(fill, os.O_WRONLY | os.O_CREAT, 0o600)
        try:
            while True:
                try:
                    os.write(fd, b'x' * 65536)
                except OSError as error:
                    if error.errno == errno.ENOSPC:
                        break
                    raise
        finally:
            os.close(fd)

    def entries(self):
        return sorted(entry.name for entry in self.mountpoint.iterdir())

    def no_write_temps(self):
        return [name for name in self.entries() if '.dutiva-' in name]

    def test_ext4_write_is_exact_owner_only_synced_and_no_replace(self):
        self.mount('ext4')
        target = self.mountpoint / 'secret.txt'
        result, trace = self.traced_probe(target)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(target.read_text(), 'secret')
        self.assertEqual(oct(target.stat().st_mode & 0o777), '0o600')
        self.assertIn('secret.txt', self.entries())
        self.assertIn('renameat2(', trace)
        self.assertIn('RENAME_NOREPLACE', trace)
        self.assertGreaterEqual(trace.count('fsync('), 2, trace)

    def test_hidden_existing_target_is_never_replaced(self):
        self.mount('ext4')
        target = self.mountpoint / 'race-target.txt'
        target.write_text('attacker')
        env = self.hide_target_env(target)
        check = run(
            'dart', '--packages=.dart_tool/package_config.json', str(PROBE),
            '--check', str(target), check=False, cwd=ROOT, env=env,
        )
        self.assertEqual(check.returncode, 0, check.stdout + check.stderr)
        self.assertIn('type:notFound', check.stdout)
        result = self.probe(target, env=env)
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertEqual(target.read_text(), 'attacker')
        self.assertEqual(self.no_write_temps(), [])

    def test_ext4_disk_full_fails_closed_without_target_or_partial_file(self):
        self.mount('ext4')
        self.fill_mount()
        target = self.mountpoint / 'secret.txt'
        result = self.probe(target)
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertFalse(target.exists())
        self.assertEqual(self.no_write_temps(), [])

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
