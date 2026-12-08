"""ADR-0037 standing-grant planning fixture; never dispatches a command."""
import sqlite3
from contextlib import closing

SCHEMA = """
CREATE TABLE tenants(id TEXT PRIMARY KEY, paused INTEGER NOT NULL);
CREATE TABLE assets(tenant TEXT, asset TEXT, enrollment TEXT, critical INTEGER, version INTEGER,
  PRIMARY KEY(tenant,asset));
CREATE TABLE grants(tenant TEXT, id TEXT, asset TEXT, enrollment TEXT, version INTEGER,
  desired TEXT, expires INTEGER, active INTEGER, PRIMARY KEY(tenant,id));
CREATE TABLE evidence(tenant TEXT, id TEXT, asset TEXT, enrollment TEXT, version INTEGER,
  desired TEXT, observed INTEGER, drift INTEGER, PRIMARY KEY(tenant,id));
CREATE TABLE proposals(tenant TEXT, evidence TEXT, grant_id TEXT, asset TEXT,
  enrollment TEXT, version INTEGER, created INTEGER, state TEXT,
  PRIMARY KEY(tenant,evidence));
CREATE UNIQUE INDEX unresolved_asset ON proposals(tenant,asset)
  WHERE state IN ('proposed','escalated');
"""


def propose(path, tenant, grant, evidence, now, operation):
    """Return a synthetic proposal decision, never execution authorization."""
    if operation in ('disk_encryption','endpoint_containment','replace_firewall'):
        return 'individual_approval_required'
    if operation != 'restore_managed_firewall_rule':
        return 'unsupported'
    if type(now) is not int or now < 0:
        return 'refused'
    with closing(sqlite3.connect(path, timeout=10)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        row = db.execute('''SELECT g.asset,g.enrollment,g.version,e.observed
            FROM grants g JOIN tenants t ON t.id=g.tenant
            JOIN assets a ON (a.tenant,a.asset,a.enrollment)=(g.tenant,g.asset,g.enrollment)
            JOIN evidence e ON (e.tenant,e.asset,e.enrollment,e.version,e.desired)=
              (g.tenant,g.asset,g.enrollment,g.version,g.desired)
            WHERE g.tenant=? AND g.id=? AND e.id=? AND g.active=1 AND g.expires>?
              AND t.paused=0 AND a.critical=0 AND a.version=g.version
              AND e.drift=1 AND e.observed BETWEEN ? AND ?
              AND NOT EXISTS (SELECT 1 FROM evidence newer WHERE
                (newer.tenant,newer.asset,newer.enrollment,newer.version)=
                (e.tenant,e.asset,e.enrollment,e.version) AND newer.observed>e.observed)''',
                         (tenant, grant, evidence, now, now-60, now)).fetchone()
        if not row:
            return 'refused'
        asset, enrollment, version, _ = row
        if db.execute('SELECT 1 FROM proposals WHERE tenant=? AND evidence=?', (tenant,evidence)).fetchone():
            return 'replay'
        if db.execute("SELECT 1 FROM proposals WHERE tenant=? AND asset=? AND state IN ('proposed','escalated')", (tenant,asset)).fetchone():
            return 'unresolved'
        count, latest = db.execute('SELECT count(*),max(created) FROM proposals WHERE tenant=? AND asset=? AND created>?',
                                   (tenant,asset,now-3600)).fetchone()
        if count >= 2 or (latest is not None and now-latest < 300):
            return 'rate_limited'
        db.execute("INSERT INTO proposals VALUES(?,?,?,?,?,?,?,'proposed')",
                   (tenant,evidence,grant,asset,enrollment,version,now))
        return 'proposal_only'


def settle_fixture(path, tenant, evidence, verified):
    """Model independent success or escalation; no automatic retry of failure."""
    if type(verified) is not bool:
        return False
    with closing(sqlite3.connect(path, timeout=10)) as db, db:
        return db.execute("UPDATE proposals SET state=? WHERE tenant=? AND evidence=? AND state='proposed'",
                          ('verified' if verified else 'escalated',tenant,evidence)).rowcount == 1
