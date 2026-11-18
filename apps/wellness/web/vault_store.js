// Where the web app keeps the member's vault between visits (ADR-0008,
// decision 5). The core runs the encrypted database in memory; this file
// only stores bytes and a key, and never reads either.
//
// - The vault: the database file's bytes as the core exports them, still
//   SQLCipher-encrypted, in the site's private file system (OPFS).
// - The key: 32 random bytes, kept only encrypted (AES-GCM) under a
//   non-extractable WebCrypto key in IndexedDB, so no script can read the
//   wrapping key out; it can only use it on this site.
//
// Each product gets its own names (`dutivaVault('wellness')`): nothing is
// shared between products (ADR-0002).
(function () {
  'use strict';

  function idb(name) {
    return new Promise(function (resolve, reject) {
      var open = indexedDB.open('dutiva-' + name, 1);
      open.onupgradeneeded = function () {
        open.result.createObjectStore('keys');
      };
      open.onsuccess = function () { resolve(open.result); };
      open.onerror = function () { reject(open.error); };
    });
  }

  function request(db, mode, run) {
    return new Promise(function (resolve, reject) {
      var tx = db.transaction('keys', mode);
      var req = run(tx.objectStore('keys'));
      tx.oncomplete = function () { resolve(req && req.result); };
      tx.onerror = function () { reject(tx.error); };
      tx.onabort = function () { reject(tx.error); };
    });
  }

  function dutivaVault(name) {
    var file = name + '.vault';

    /** The database key: made once, kept wrapped. */
    async function key() {
      var db = await idb(name);
      try {
        var kept = await request(db, 'readonly', function (s) { return s.get('db'); });
        if (kept) {
          var raw = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: kept.iv }, kept.wrap, kept.data);
          return new Uint8Array(raw);
        }
        var wrap = await crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
        var fresh = crypto.getRandomValues(new Uint8Array(32));
        var iv = crypto.getRandomValues(new Uint8Array(12));
        var data = await crypto.subtle.encrypt({ name: 'AES-GCM', iv: iv }, wrap, fresh);
        await request(db, 'readwrite', function (s) {
          return s.put({ wrap: wrap, iv: iv, data: data }, 'db');
        });
        return fresh;
      } finally {
        db.close();
      }
    }

    /** The saved vault's bytes, or null on a first visit. */
    async function load() {
      var dir = await navigator.storage.getDirectory();
      try {
        var handle = await dir.getFileHandle(file);
        return new Uint8Array(await (await handle.getFile()).arrayBuffer());
      } catch (e) {
        if (e && e.name === 'NotFoundError') return null;
        throw e;
      }
    }

    /** Replaces the saved vault (the write lands whole, on close). */
    async function save(bytes) {
      var dir = await navigator.storage.getDirectory();
      var handle = await dir.getFileHandle(file, { create: true });
      var out = await handle.createWritable();
      await out.write(bytes);
      await out.close();
    }

    /** Forgets the vault and its key on this browser. */
    async function forget() {
      var dir = await navigator.storage.getDirectory();
      try { await dir.removeEntry(file); } catch (e) { /* none saved */ }
      var db = await idb(name);
      try {
        await request(db, 'readwrite', function (s) { return s.delete('db'); });
      } finally {
        db.close();
      }
    }

    /** Asks the browser not to clear the site's storage under pressure. */
    async function persist() {
      return navigator.storage && navigator.storage.persist ? navigator.storage.persist() : false;
    }

    return { key: key, load: load, save: save, forget: forget, persist: persist };
  }

  self.dutivaVault = dutivaVault;
})();
