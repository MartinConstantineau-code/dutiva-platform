"""Minimal SQLite transaction check of memory cleanup, not Rust integration."""
import sqlite3
import unittest


class CleanupTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:', isolation_level=None)
        self.db.executescript('''
          CREATE TABLE memories (id TEXT PRIMARY KEY, text TEXT, deleted_at TEXT);
          CREATE TABLE memory_outbox (seq INTEGER PRIMARY KEY, memory_id TEXT, op TEXT);
          INSERT INTO memories VALUES ('a',NULL,'deleted'), ('b','live',NULL);
          INSERT INTO memory_outbox VALUES (1,'a','delete'),(2,'b','create'),(3,'b','patch');
        ''')

    def tearDown(self):
        self.db.close()

    def fail_cleanup(self):
        self.db.execute("CREATE TEMP TRIGGER fail_cleanup BEFORE DELETE ON memories BEGIN SELECT RAISE(ABORT,'injected'); END")

    def rows(self):
        return (self.db.execute('SELECT * FROM memories ORDER BY id').fetchall(),
                self.db.execute('SELECT * FROM memory_outbox ORDER BY seq').fetchall())

    def cleanup(self, seq, memory_id, remote_deleted=False):
        self.db.execute('BEGIN')
        try:
            if remote_deleted:
                self.db.execute('DELETE FROM memory_outbox WHERE memory_id = ?1', (memory_id,))
                self.db.execute('DELETE FROM memories WHERE id = ?1', (memory_id,))
            else:
                self.db.execute('DELETE FROM memory_outbox WHERE seq = ?1', (seq,))
                self.db.execute('DELETE FROM memories WHERE id = ?1 AND deleted_at IS NOT NULL', (memory_id,))
            self.db.execute('COMMIT')
        except BaseException:
            self.db.execute('ROLLBACK')
            raise

    def test_delete_ack_rollback_and_retry(self):
        before = self.rows()
        self.fail_cleanup()
        with self.assertRaises(sqlite3.IntegrityError):
            self.cleanup(1, 'a')
        self.assertEqual(self.rows(), before)
        self.db.execute('DROP TRIGGER fail_cleanup')
        self.cleanup(1, 'a')
        self.assertEqual(self.rows(), ([('b','live',None)], [(2,'b','create'),(3,'b','patch')]))

    def test_remote_tombstone_rollback_and_retry(self):
        before = self.rows()
        self.fail_cleanup()
        with self.assertRaises(sqlite3.IntegrityError):
            self.cleanup(2, 'b', remote_deleted=True)
        self.assertEqual(self.rows(), before)
        self.db.execute('DROP TRIGGER fail_cleanup')
        self.cleanup(2, 'b', remote_deleted=True)
        self.assertEqual(self.rows(), ([('a',None,'deleted')], [(1,'a','delete')]))

    def test_old_nontransactional_cleanup_loses_queue(self):
        self.fail_cleanup()
        self.db.execute('DELETE FROM memory_outbox WHERE seq = ?1', (1,))
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute('DELETE FROM memories WHERE id = ?1 AND deleted_at IS NOT NULL', ('a',))
        self.assertIn(('a',None,'deleted'), self.rows()[0])
        self.assertNotIn((1,'a','delete'), self.rows()[1])


if __name__ == '__main__':
    unittest.main(verbosity=2)
