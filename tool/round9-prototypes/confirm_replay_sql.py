"""Isolated SQLite check of the old and new reapply_unsent SQL statements.
Does not execute Rust or any deployed database.
"""
import sqlite3

OLD = '''UPDATE memories SET confirmed_at = coalesce(confirmed_at, ?2),
                       assistant_consent_at = coalesce(assistant_consent_at, ?2) WHERE id = ?1'''
NEW = '''UPDATE memories SET confirmed_at = ?2,
                       assistant_consent_at = coalesce(assistant_consent_at, ?2)
                     WHERE id = ?1 AND confirmed_at IS NULL AND deleted_at IS NULL'''

def replay(statement, confirmed, consent, deleted=None):
    with sqlite3.connect(':memory:') as db:
        db.execute('CREATE TABLE memories (id TEXT PRIMARY KEY, confirmed_at TEXT, assistant_consent_at TEXT, deleted_at TEXT)')
        db.execute('INSERT INTO memories VALUES (?,?,?,?)', ('fixture', confirmed, consent, deleted))
        db.execute(statement, ('fixture','queued-time'))
        return db.execute('SELECT confirmed_at,assistant_consent_at,deleted_at FROM memories WHERE id=?', ('fixture',)).fetchone()

assert replay(OLD, 'server-time', None) == ('server-time', 'queued-time', None)
print('REPRODUCED: old replay restores revoked consent')
for label, args, expected in [
    ('confirmed and withdrawn', ('server-time',None), ('server-time',None,None)),
    ('unconfirmed', (None,None), ('queued-time','queued-time',None)),
    ('already consented', ('server-time','new-consent'), ('server-time','new-consent',None)),
    ('tombstone', (None,None,'deleted-time'), (None,None,'deleted-time')),
]:
    assert replay(NEW,*args) == expected, label
    print('PASS:',label)
print('4/4 isolated SQLite query checks passed; Rust integration not executed')
