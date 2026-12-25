"""Disposable block-device drills for native vault snapshot restore.

These tests use small loop-mounted ext4/vfat images, never a host vault or
member data. They require Linux loop mounts through passwordless sudo and are
filesystem evidence only: they do not prove power loss, every filesystem, or a
physical device.
"""
import errno
import glob
import hashlib
import os
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROBE = ROOT / 'target/debug/examples/snapshot-restore-probe'


def run(*args, check=True, timeout=30):
    return subprocess.run(args, text=True, capture_output=True, check=check, timeout=timeout)


def synthetic(length):
    return bytes((i * 31 + 7) % 251 for i in range(length))


def digest(length):
    return hashlib.sha256(synthetic(length)).hexdigest()


class MountedImage:
    def __init__(self, base, kind, size_mb):
        self.base = Path(base)
        self.kind = kind
        self.image = self.base / f'{kind}.img'
        self.mount = self.base / 'mnt'
        self.mount.mkdir()
        with self.image.open('wb') as image:
            image.truncate(size_mb * 1024 * 1024)
        if kind == 'ext4':
            run('mkfs.ext4', '-q', str(self.image))
            options = 'loop'
        elif kind == 'vfat':
            run('mkfs.vfat', str(self.image))
            options = f'loop,uid={os.getuid()},gid={os.getgid()}'
        else:
            raise ValueError(kind)
        run('sudo', '-n', 'mount', '-o', options, str(self.image), str(self.mount))
        if kind == 'ext4':
            run('sudo', '-n', 'chown', f'{os.getuid()}:{os.getgid()}', str(self.mount))
        self.closed = False

    def close(self):
        if not self.closed:
            self.closed = True
            subprocess.run(['sudo', '-n', 'umount', str(self.mount)], check=False,
                           capture_output=True, timeout=10)


def probe(target, length):
    return run(str(PROBE), str(target), str(length), check=False, timeout=30)


def restore_temps(directory):
    return glob.glob(str(Path(directory) / 'vault.restore-*.tmp'))


class VaultSnapshotBlockDeviceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if os.name != 'posix' or not shutil.which('sudo'):
            raise unittest.SkipTest('Linux loop-mount validation requires posix sudo')
        if run('sudo', '-n', 'true', check=False).returncode != 0:
            raise unittest.SkipTest('passwordless sudo is required for disposable loop mounts')
        for tool in ('mkfs.ext4', 'mkfs.vfat', 'mount', 'umount'):
            if not shutil.which(tool):
                raise unittest.SkipTest(f'{tool} is required')
        run('cargo', 'build', '-p', 'dutiva-core', '--example', 'snapshot-restore-probe',
            '--features', 'careers', timeout=180)
        if not PROBE.exists():
            raise RuntimeError(f'missing probe: {PROBE}')

    def setUp(self):
        self.base = tempfile.mkdtemp(prefix='dutiva-vault-fs-')
        self.images = []
        self.addCleanup(self.cleanup)

    def cleanup(self):
        for image in reversed(self.images):
            image.close()
        shutil.rmtree(self.base, ignore_errors=True)

    def mount_image(self, kind, size_mb):
        image = MountedImage(self.base, kind, size_mb)
        self.images.append(image)
        return image.mount

    def test_ext4_restore_exact_bytes_and_private_mode(self):
        mount = self.mount_image('ext4', 16)
        target = mount / 'vault.db'
        result = probe(target, 4096)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(hashlib.sha256(target.read_bytes()).hexdigest(), digest(4096))
        self.assertEqual(oct(target.stat().st_mode & 0o777), '0o600')
        self.assertEqual(restore_temps(mount), [])

    def test_vfat_without_hard_links_fails_closed_without_partial_vault(self):
        mount = self.mount_image('vfat', 8)
        target = mount / 'vault.db'
        result = probe(target, 4096)
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertFalse(target.exists())
        self.assertEqual(restore_temps(mount), [])

    def test_disk_full_fails_closed_without_partial_vault(self):
        mount = self.mount_image('ext4', 8)
        fill = mount / 'full'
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
        target = mount / 'vault.db'
        result = probe(target, 4096)
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertFalse(target.exists())
        self.assertEqual(restore_temps(mount), [])

    def test_interrupted_restore_leaves_no_target_and_does_not_block_retry(self):
        mount = self.mount_image('ext4', 128)
        target = mount / 'vault.db'
        process = subprocess.Popen(
            [str(PROBE), str(target), str(64 * 1024 * 1024)],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        temp_path = None
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            candidates = restore_temps(mount)
            if candidates and os.path.getsize(candidates[0]) > 0:
                temp_path = candidates[0]
                process.send_signal(signal.SIGKILL)
                break
            if process.poll() is not None:
                break
            time.sleep(0.001)
        self.assertIsNotNone(temp_path, 'restore temporary file never appeared')
        process.communicate(timeout=10)
        self.assertEqual(process.returncode, -signal.SIGKILL)
        self.assertFalse(target.exists(), 'an interrupted restore published a partial vault')
        self.assertTrue(Path(temp_path).exists(), 'the killed process did not leave crash debris')
        self.assertEqual(oct(Path(temp_path).stat().st_mode & 0o777), '0o600')

        retry = probe(target, 4096)
        self.assertEqual(retry.returncode, 0, retry.stdout + retry.stderr)
        self.assertEqual(hashlib.sha256(target.read_bytes()).hexdigest(), digest(4096))
        self.assertEqual(oct(target.stat().st_mode & 0o777), '0o600')

    def test_an_existing_vault_is_never_replaced(self):
        mount = self.mount_image('ext4', 16)
        target = mount / 'vault.db'
        target.write_bytes(b'committed-local-copy')
        result = probe(target, 4096)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(target.read_bytes(), b'committed-local-copy')
        self.assertEqual(restore_temps(mount), [])


if __name__ == '__main__':
    unittest.main()
