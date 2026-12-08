// ADR-0037 lab update ledger. No software installation or privileged actions.
import { DatabaseSync } from 'node:sqlite';
import { digest, inspectPackage } from './sentinel_package_contract.mjs';

export class UpdateLedger {
  #db;
  constructor(path) {
    // Caller provides an isolated private lab directory. No key material stored.
    this.#db = new DatabaseSync(path);
    this.#db.exec(`PRAGMA synchronous=FULL; PRAGMA busy_timeout=5000;
      CREATE TABLE IF NOT EXISTS updates(scope TEXT PRIMARY KEY,
        floor INTEGER NOT NULL, installed INTEGER NOT NULL,
        manifest_hash TEXT, artifact_hash TEXT, state TEXT NOT NULL);`);
  }
  close() { this.#db.close(); }
  #atomic(fn) {
    this.#db.exec('BEGIN IMMEDIATE');
    try { const result = fn(); this.#db.exec('COMMIT'); return result; }
    catch (error) { this.#db.exec('ROLLBACK'); throw error; }
  }
  #scope(target) {
    return JSON.stringify([target.platform,target.packageId,target.capability]);
  }
  status(target) {
    return this.#db.prepare('SELECT * FROM updates WHERE scope=?').get(this.#scope(target));
  }
  stage(input) {
    return this.#atomic(() => {
      // Verify shape and signature before accessing untrusted manifest fields.
      if (inspectPackage({...input,installedRevision:0}) !== 'verified_fixture') return false;
      const scope = this.#scope(input.target);
      const previous = this.status(input.target);
      if (previous && previous.state !== 'observed') return false;
      const [, , , , revision, , artifactHash] = JSON.parse(input.manifest.toString('utf8'));
      if (revision <= (previous?.floor ?? 0)) return false;
      this.#db.prepare(`INSERT INTO updates VALUES(?,?,?,?,?,'staged')
        ON CONFLICT(scope) DO UPDATE SET floor=excluded.floor,
        manifest_hash=excluded.manifest_hash,artifact_hash=excluded.artifact_hash,state='staged'`)
        .run(scope,revision,previous?.installed ?? 0,digest(input.manifest),artifactHash);
      return true;
    });
  }
  beginFixture(input) {
    return this.#atomic(() => {
      // Recheck current signing trust and exact staged bytes, not a cached verdict.
      if (inspectPackage({...input,installedRevision:0}) !== 'verified_fixture') return false;
      const row = this.status(input.target);
      if (!row || row.state !== 'staged' || row.manifest_hash !== digest(input.manifest) ||
          row.artifact_hash !== digest(input.artifact)) return false;
      this.#db.prepare("UPDATE updates SET state='applying' WHERE scope=?").run(row.scope);
      return true;
    });
  }
  recoverAfterRestart() {
    // Requires exclusive ownership after the prior lab agent has stopped.
    return this.#atomic(() => this.#db.prepare("UPDATE updates SET state='unknown' WHERE state='applying'").run().changes);
  }
  observeFixture(target, revision, artifactHash, independent) {
    // Synthetic observation, not authenticated evidence or a native check.
    if (independent !== true) return false;
    return this.#atomic(() => this.#db.prepare(`UPDATE updates SET installed=floor,state='observed'
      WHERE scope=? AND floor=? AND artifact_hash=? AND state IN ('applying','unknown')`)
      .run(this.#scope(target),revision,artifactHash).changes === 1);
  }
}
