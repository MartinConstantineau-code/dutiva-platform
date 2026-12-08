"""Agent lab tests. No privileged operations or live target."""
import os
import platform
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from sentinel_agent_lab import Journal, discover


@unittest.skipUnless(os.name == 'posix', 'POSIX lab only')
class AgentTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.journal = Journal(self.directory)
        self.digest = 'a' * 64

    def test_actual_discovery_never_enables_execution(self):
        result = discover()
        self.assertEqual(result['system'], platform.system())
        self.assertEqual(result['architecture'], platform.machine())
        self.assertIs(result['execution_enabled'], False)
        self.assertTrue(all(type(v) is bool for v in result['tools_present'].values()))

    def test_discovery_missing_tool(self):
        with patch('sentinel_agent_lab.platform.system', return_value='Linux'), \
             patch('sentinel_agent_lab.shutil.which', return_value=None):
            self.assertEqual(discover()['tools_present'], {'nft': False, 'cryptsetup': False})

    def test_reopen_and_interruption(self):
        self.assertTrue(self.journal.begin_fixture('command', self.digest))
        restarted = Journal(self.directory)
        self.assertEqual(restarted.recover_after_restart(), 1)
        self.assertEqual(restarted.state('command'), 'unknown')
        self.assertEqual(restarted.recover_after_restart(), 0)
        self.assertFalse(restarted.begin_fixture('other', self.digest))
        self.assertTrue(restarted.record_observation_fixture('command', self.digest, True))
        self.assertTrue(restarted.begin_fixture('other', self.digest))

    def test_replay_and_exact_observation(self):
        self.assertTrue(self.journal.begin_fixture('command', self.digest))
        self.assertFalse(self.journal.begin_fixture('command', 'b' * 64))
        self.assertFalse(self.journal.record_observation_fixture('command', 'b' * 64, True))
        self.assertFalse(self.journal.record_observation_fixture('command', self.digest, False))
        self.assertEqual(self.journal.state('command'), 'applying')
        self.assertTrue(self.journal.record_observation_fixture('command', self.digest, True))
        self.assertFalse(self.journal.begin_fixture('command', self.digest))
        self.assertFalse(self.journal.record_observation_fixture('command', self.digest, True))

    def test_private_storage(self):
        self.assertEqual(self.journal.path.stat().st_mode & 0o777, 0o600)
        self.directory.chmod(0o755)
        with self.assertRaises(PermissionError):
            Journal(self.directory)
        self.directory.chmod(0o700)
        self.journal.path.chmod(0o644)
        with self.assertRaises(PermissionError):
            Journal(self.directory)

    def test_symlink_refused(self):
        with tempfile.TemporaryDirectory() as other:
            target = Path(other) / 'untouched'
            target.write_text('sentinel')
            self.journal.path.unlink()
            self.journal.path.symlink_to(target)
            with self.assertRaises(OSError):
                Journal(self.directory)
            self.assertEqual(target.read_text(), 'sentinel')

    def test_invalid_identifier_and_digest(self):
        for command, digest in [('../escape', self.digest), ('ok', 'bad'), ('', self.digest)]:
            with self.assertRaises(ValueError):
                self.journal.begin_fixture(command, digest)


if __name__ == '__main__':
    unittest.main(verbosity=2)
