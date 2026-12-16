"""ADR-0037 local agent laboratory: read-only discovery and durable run journal.

No command execution, transport, key provisioning or service installation.
POSIX private-directory journal only; Windows storage is not implemented.
"""
import os
import platform
import re
import shutil
import sqlite3
import stat
from contextlib import closing
from pathlib import Path


IDENT = re.compile(r'[A-Za-z0-9_-]{1,128}\Z')
DIGEST = re.compile(r'[0-9a-f]{64}\Z')
TOOLS = {'Linux': ('nft', 'cryptsetup'), 'Windows': ('powershell.exe',),
         'Darwin': ('fdesetup', 'socketfilterfw')}


def discover():
    """Report tool presence, not executable trust, privileges or compatibility."""
    system = platform.system()
    return {'system': system, 'architecture': platform.machine(),
            'tools_present': {tool: shutil.which(tool) is not None
                              for tool in TOOLS.get(system, ())},
            'execution_enabled': False}


class Journal:
    """Single-agent fixture. Parent directory must already be private and trusted."""
    def __init__(self, directory):
        if os.name != 'posix':
            raise RuntimeError('POSIX lab only')
        directory = Path(directory)
        info = directory.lstat()
        if (not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid()
                or info.st_mode & 0o077):
            raise PermissionError('journal directory must be private and owned')
        self.path = directory / 'agent.sqlite'
        fd = os.open(self.path, os.O_CREAT | os.O_NOFOLLOW | os.O_RDWR, 0o600)
        try:
            info = os.fstat(fd)
            if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid()
                    or info.st_nlink != 1 or info.st_mode & 0o077):
                raise PermissionError('journal file must be private and owned')
        finally:
            os.close(fd)
        with closing(self.connect()) as db, db:
            db.executescript("""CREATE TABLE IF NOT EXISTS runs(
              command TEXT PRIMARY KEY, digest TEXT NOT NULL, state TEXT NOT NULL);
              CREATE UNIQUE INDEX IF NOT EXISTS one_unresolved ON runs((1))
                WHERE state IN ('applying','unknown');
              CREATE TABLE IF NOT EXISTS offboarding(
                id INTEGER PRIMARY KEY CHECK(id=1), digest TEXT NOT NULL,
                state TEXT NOT NULL CHECK(state IN ('offboarding','unknown','offboarded')));""")

    def connect(self):
        db = sqlite3.connect(self.path, timeout=5)
        db.execute('PRAGMA synchronous=FULL')
        return db

    def begin_fixture(self, command, digest):
        """Persist intent before a hypothetical apply; not authorization."""
        if not isinstance(command, str) or not IDENT.fullmatch(command):
            raise ValueError('invalid command identity')
        if not isinstance(digest, str) or not DIGEST.fullmatch(digest):
            raise ValueError('invalid payload digest')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            if db.execute('SELECT 1 FROM offboarding WHERE id=1').fetchone():
                return False
            try:
                db.execute("INSERT INTO runs VALUES(?,?,'applying')", (command, digest))
            except sqlite3.IntegrityError:
                return False
            return True

    def begin_offboarding_fixture(self, digest):
        """Persist terminal local offboarding intent before removal work.

        The same digest is an exact idempotent retry, including after a restart
        left the outcome unknown. A different digest never reuses the terminal
        lifecycle operation. This fixture is not service uninstallation.
        """
        if not isinstance(digest, str) or not DIGEST.fullmatch(digest):
            raise ValueError('invalid offboarding digest')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            row = db.execute('SELECT digest FROM offboarding WHERE id=1').fetchone()
            if row:
                return row[0] == digest
            unresolved = db.execute("""SELECT 1 FROM runs
                WHERE state IN ('applying','unknown') LIMIT 1""").fetchone()
            if unresolved:
                return False
            db.execute("INSERT INTO offboarding VALUES(1,?,'offboarding')", (digest,))
            return True

    def recover_after_restart(self):
        """Call only after exclusive ownership of the stopped agent is established."""
        with closing(self.connect()) as db, db:
            runs = db.execute("UPDATE runs SET state='unknown' WHERE state='applying'").rowcount
            offboarding = db.execute("""UPDATE offboarding SET state='unknown'
                WHERE state='offboarding'""").rowcount
            return runs + offboarding

    def record_observation_fixture(self, command, digest, observed):
        """Synthetic independent observation; false or missing stays unresolved."""
        if observed is not True:
            return False
        with closing(self.connect()) as db, db:
            return db.execute("""UPDATE runs SET state='observed' WHERE command=?
                AND digest=? AND state IN ('applying','unknown')""", (command, digest)).rowcount == 1

    def record_offboarding_observation_fixture(self, digest, observed):
        """Close exact offboarding only on independent removal evidence."""
        if not isinstance(digest, str) or not DIGEST.fullmatch(digest):
            raise ValueError('invalid offboarding digest')
        if observed is not True:
            return False
        with closing(self.connect()) as db, db:
            row = db.execute('SELECT state FROM offboarding WHERE id=1 AND digest=?',
                             (digest,)).fetchone()
            if not row:
                return False
            if row[0] == 'offboarded':
                return True
            return db.execute("""UPDATE offboarding SET state='offboarded'
                WHERE id=1 AND digest=? AND state IN ('offboarding','unknown')""",
                              (digest,)).rowcount == 1

    def state(self, command):
        with closing(self.connect()) as db:
            row = db.execute('SELECT state FROM runs WHERE command=?', (command,)).fetchone()
            return row[0] if row else None

    def offboarding_state(self):
        with closing(self.connect()) as db:
            row = db.execute('SELECT state FROM offboarding WHERE id=1').fetchone()
            return row[0] if row else None
