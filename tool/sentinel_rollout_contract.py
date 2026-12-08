"""ADR-0037 lab rollout admission; no command dispatch or host mutation."""
from contextlib import closing
import sqlite3


class Rollout:
    def __init__(self, path, *, tenant, version, start, end, limit, failure_limit, targets):
        if (not isinstance(tenant, str) or not tenant.strip()
                or any(type(n) is not int for n in (version, start, end, limit, failure_limit))
                or not (version > 0 and 0 <= start < end and limit > 0 and failure_limit > 0)):
            raise ValueError('invalid rollout policy')
        targets = tuple(targets)
        if not targets or any(not isinstance(t, str) or not t.strip() for t in targets) or len(set(targets)) != len(targets):
            raise ValueError('invalid enrollment set')
        self.path, self.tenant, self.version = path, tenant, version
        with closing(self.connect()) as db, db:
            db.executescript('''CREATE TABLE IF NOT EXISTS policy(
              tenant TEXT, version INTEGER, start INTEGER, end INTEGER,
              parallel_limit INTEGER, failure_limit INTEGER, paused INTEGER,
              PRIMARY KEY(tenant,version));
              CREATE TABLE IF NOT EXISTS targets(tenant TEXT, version INTEGER,
              enrollment TEXT, state TEXT, PRIMARY KEY(tenant,version,enrollment));
              CREATE UNIQUE INDEX IF NOT EXISTS unresolved_enrollment ON targets(tenant,enrollment)
                WHERE state IN ('running','unknown');''')
            db.execute('BEGIN IMMEDIATE')
            row = db.execute('SELECT start,end,parallel_limit,failure_limit FROM policy WHERE tenant=? AND version=?',
                             (tenant,version)).fetchone()
            if row is None:
                db.execute('INSERT INTO policy VALUES(?,?,?,?,?,?,0)',
                           (tenant,version,start,end,limit,failure_limit))
                db.executemany("INSERT INTO targets VALUES(?,?,?,'pending')",
                               [(tenant,version,t) for t in targets])
            else:
                stored = {r[0] for r in db.execute('SELECT enrollment FROM targets WHERE tenant=? AND version=?', (tenant,version))}
                if row != (start,end,limit,failure_limit) or stored != set(targets):
                    raise ValueError('immutable rollout policy mismatch')

    def connect(self):
        return sqlite3.connect(self.path, timeout=10)

    def pause(self):
        with closing(self.connect()) as db, db:
            db.execute('UPDATE policy SET paused=1 WHERE tenant=? AND version=?', (self.tenant,self.version))

    def admit_fixture(self, enrollment, now, *, fresh_grant=False):
        # Caller facts are synthetic; never use this as production authority.
        if fresh_grant is not True or type(now) is not int:
            return False
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            scope = (self.tenant,self.version)
            start,end,limit,threshold,paused = db.execute('SELECT start,end,parallel_limit,failure_limit,paused FROM policy WHERE tenant=? AND version=?',scope).fetchone()
            if paused or not start <= now < end:
                return False
            running, failures = db.execute('''SELECT count(CASE WHEN state IN ('running','unknown') THEN 1 END),
                count(CASE WHEN state IN ('failed','unknown') THEN 1 END)
                FROM targets WHERE tenant=? AND version=?''',scope).fetchone()
            if running >= limit or failures >= threshold:
                return False
            try:
                return db.execute("UPDATE targets SET state='running' WHERE tenant=? AND version=? AND enrollment=? AND state='pending'", (*scope,enrollment)).rowcount == 1
            except sqlite3.IntegrityError:
                return False

    def outcome_fixture(self, enrollment, result):
        # 'verified' means a hypothetical independent observation, not a receipt.
        if result not in ('verified','failed','unknown'):
            return False
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            scope = (self.tenant,self.version)
            changed = db.execute("UPDATE targets SET state=? WHERE tenant=? AND version=? AND enrollment=? AND state='running'", (result,*scope,enrollment)).rowcount
            if changed:
                db.execute('''UPDATE policy SET paused=1 WHERE tenant=? AND version=?
                  AND (SELECT count(*) FROM targets WHERE tenant=? AND version=? AND state IN ('failed','unknown')) >= failure_limit''', (*scope,*scope))
            return changed == 1

    def status(self):
        with closing(self.connect()) as db, db:
            return dict(db.execute('SELECT enrollment,state FROM targets WHERE tenant=? AND version=?', (self.tenant,self.version)))
