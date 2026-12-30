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
// - One window at a time: the vault lives in the page's memory, so two
//   tabs would each save their own copy over the other's (and one could
//   bring back a vault the other signed out of or erased). The window
//   that opens it holds a Web Lock for as long as it is open; another
//   says the app is open elsewhere, and opens it itself once that window
//   closes. A phone never closes the old tab, so the newer window can
//   take the vault over: when it opens from an emailed sign-in link, or
//   when the member asks ("Use it here", `takeOver`). The window that
//   lost it makes one best-effort final save, then saves nothing more and
//   reloads into the waiting screen. The newer window waits briefly for
//   that handoff before loading, so a just-made change cannot be skipped
//   and then overwritten by the stale copy it opened.
//
// Each product gets its own names (`dutivaVault('wellness')`): nothing is
// shared between products (ADR-0002).
(function () {
  'use strict';

  var passkeyOpeners = new Map();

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

  // The wrapping and a pending replacement each have a random IV. Compare
  // both in the write transaction so a stale tab cannot replace a wrapping
  // that another tab has changed or a member has erased.
  function wrappingVersion(record) {
    if (!record) return null;
    return String(record.iv) + '/' + (record.pending ? String(record.pending.iv) : '');
  }

  function registerPasskey(name, open) {
    passkeyOpeners.set(name, open);
    return {
      read: async function () {
        var db = await idb(name);
        try {
          return await request(db, 'readonly', function (s) { return s.get('db'); });
        } finally {
          db.close();
        }
      },
      replace: async function (expected, next) {
        var db = await idb(name);
        var replaced = false;
        try {
          await request(db, 'readwrite', function (s) {
            var read = s.get('db');
            read.onsuccess = function () {
              if (wrappingVersion(read.result) !== wrappingVersion(expected)) return;
              s.put(next, 'db');
              replaced = true;
            };
          });
          return replaced;
        } finally {
          db.close();
        }
      },
    };
  }

  function dutivaVault(name) {
    var file = name + '.vault';
    var lock = 'dutiva-vault-' + name;
    var takeFlag = 'dutiva-vault-take-' + name;
    var handoffRequest = lock + '-handoff-request';
    var handoffDone = lock + '-handoff-done';
    // Set once another window took the vault: this one writes no more.
    var handedOver = false;

    function storageGet(key) {
      try { return localStorage.getItem(key); } catch (e) { return null; }
    }

    function storageSet(key, value) {
      try { localStorage.setItem(key, value); } catch (e) { /* no handoff without storage */ }
    }

    function storageRemove(key) {
      try { localStorage.removeItem(key); } catch (e) { /* no handoff without storage */ }
    }

    /** Waits for the losing window's final save when this window took the lock. */
    function waitForHandoff(token, done) {
      var deadline = Date.now() + 1600;
      var check = function () {
        var complete = storageGet(handoffDone) === token;
        if (complete || Date.now() >= deadline) {
          if (storageGet(handoffRequest) === token) storageRemove(handoffRequest);
          if (complete) storageRemove(handoffDone);
          done();
          return;
        }
        setTimeout(check, 25);
      };
      check();
    }

    /** The vault went to a newer window: try one last save, then wait for it again. */
    function lost() {
      if (handedOver) return;
      var token = storageGet(handoffRequest);
      var finish = function () {
        if (handedOver) return;
        // Even a failed or absent best-effort flush completes the handoff:
        // the newer window must not wait forever behind a browser that
        // cannot write or an app that has not started its keeper yet.
        if (token) storageSet(handoffDone, token);
        handedOver = true;
        location.reload();
      };
      var flush = self.dutivaVaultFlush;
      if (typeof flush !== 'function') {
        finish();
        return;
      }
      var done = false;
      var finishOnce = function () {
        if (done) return;
        done = true;
        finish();
      };
      try {
        Promise.resolve(flush()).then(finishOnce, finishOnce);
        // A hung final save must not strand the member with two live windows.
        setTimeout(finishOnce, 750);
      } catch (e) {
        finishOnce();
      }
    }

    /** The database key: made once, kept wrapped. */
    async function key() {
      async function openKey(kept) {
        if (kept.passkey) {
          var open = passkeyOpeners.get(name);
          if (!open) throw new Error('vault_passkey_required');
          return await open(kept);
        }
        var raw = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: kept.iv }, kept.wrap, kept.data);
        return new Uint8Array(raw);
      }

      var db = await idb(name);
      try {
        var kept = await request(db, 'readonly', function (s) { return s.get('db'); });
        if (kept) return await openKey(kept);
        var wrap = await crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
        var fresh = crypto.getRandomValues(new Uint8Array(32));
        var iv = crypto.getRandomValues(new Uint8Array(12));
        var data = await crypto.subtle.encrypt({ name: 'AES-GCM', iv: iv }, wrap, fresh);
        var record = { wrap: wrap, iv: iv, data: data };
        // Two windows opening a first vault together must not overwrite
        // the key under which one has already encrypted. The read and the
        // put stay in this one transaction, so the first record wins.
        var chosen = await new Promise(function (resolve, reject) {
          var tx = db.transaction('keys', 'readwrite');
          var store = tx.objectStore('keys');
          var read = store.get('db');
          var winner = null;
          read.onsuccess = function () {
            if (read.result) {
              winner = read.result;
              return;
            }
            var put = store.put(record, 'db');
            put.onsuccess = function () { winner = record; };
          };
          tx.oncomplete = function () { resolve(winner); };
          tx.onerror = function () { reject(tx.error); };
          tx.onabort = function () { reject(tx.error); };
        });
        if (!chosen) throw new Error('vault_key_unwritten');
        return await openKey(chosen);
      } finally {
        db.close();
      }
    }

    /** Replaces the vault key after a confirmed recovery or device transfer. */
    async function replaceKey(bytes) {
      if (!(bytes instanceof Uint8Array) || bytes.length !== 32) {
        throw new Error('vault_key_length');
      }
      var wrap = await crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
      var iv = crypto.getRandomValues(new Uint8Array(12));
      var data = await crypto.subtle.encrypt({ name: 'AES-GCM', iv: iv }, wrap, bytes);
      var db = await idb(name);
      try {
        // The passkey check and replacement stay in one transaction: a
        // passkey ceremony in another window cannot slip between them.
        // Library does not use passkeys today, so refuse rather than
        // weaken the record.
        await new Promise(function (resolve, reject) {
          var failure = null;
          var tx = db.transaction('keys', 'readwrite');
          var store = tx.objectStore('keys');
          var read = store.get('db');
          read.onsuccess = function () {
            if (read.result && read.result.passkey) {
              failure = new Error('vault_passkey_required');
              tx.abort();
              return;
            }
            store.put({ wrap: wrap, iv: iv, data: data }, 'db');
          };
          tx.oncomplete = function () { resolve(); };
          tx.onerror = function () { reject(tx.error); };
          tx.onabort = function () { reject(failure || tx.error); };
        });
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
      if (handedOver) throw new Error('vault_handed_over');
      var dir = await navigator.storage.getDirectory();
      var handle = await dir.getFileHandle(file, { create: true });
      var out = await handle.createWritable();
      await out.write(bytes);
      await out.close();
    }

    /** Forgets the vault and its key on this browser. */
    async function forget() {
      var dir = await navigator.storage.getDirectory();
      try { await dir.removeEntry(file); } catch (e) { if (e.name !== 'NotFoundError') throw e; }
      var db = await idb(name);
      try {
        await request(db, 'readwrite', function (s) { return s.delete('db'); });
      } finally {
        db.close();
      }
    }

    /** A locked-out window can only reset a vault that no window has open. */
    async function forgetIfClosed() {
      if (!navigator.locks || !navigator.locks.request) {
        await forget();
        return true;
      }
      return navigator.locks.request(lock, { ifAvailable: true }, async function (held) {
        if (!held) return false;
        await forget();
        return true;
      });
    }

    /**
     * Takes the vault for this window, for as long as it is open: true
     * when it may open it; false when another window has it (this page
     * then reloads once that window lets go). With [take] (an emailed
     * sign-in link), or after `takeOver`, it takes the vault from the
     * other window instead of waiting. A browser without Web Locks opens
     * it as before.
     */
    function claim(take) {
      if (!navigator.locks || !navigator.locks.request) return Promise.resolve(true);
      var asked = false;
      try {
        asked = sessionStorage.getItem(takeFlag) === '1';
        sessionStorage.removeItem(takeFlag);
      } catch (e) { /* storage blocked: wait as before */ }
      if (take === true || asked) {
        var token = null;
        try {
          token = String(Date.now()) + '-' + Math.random().toString(36).slice(2);
          localStorage.removeItem(handoffDone);
          localStorage.setItem(handoffRequest, token);
        } catch (e) {
          token = null;
        }
        return new Promise(function (resolve) {
          navigator.locks.request(lock, { steal: true }, function () {
            var open = function () { resolve(true); };
            if (token) waitForHandoff(token, open);
            else open();
            return new Promise(function () {});
          }).catch(function () {
            // Taken again by a newer window still.
            lost();
          });
        });
      }
      return new Promise(function (resolve) {
        var answered = false;
        var opened = false;
        var waiting = false;
        var answer = function (value) {
          if (answered) return;
          answered = true;
          resolve(value);
        };
        var waitForRelease = function () {
          if (waiting) return;
          waiting = true;
          navigator.locks.request(lock, function () {
            if (!opened) location.reload();
            return new Promise(function () {});
          }).catch(function () {
            if (opened) lost();
          });
        };
        // Answer from the lock probe itself, never a timer: a backgrounded
        // second tab can have timers throttled, and would otherwise stay
        // blank even though the open-elsewhere answer is already known.
        navigator.locks.request(lock, { ifAvailable: true }, function (held) {
          if (held) {
            opened = true;
            answer(true);
            // Held until the page goes, or a newer window takes it.
            return new Promise(function () {});
          }
          answer(false);
          // The locked-out page still opens by itself when the other
          // window lets go.
          waitForRelease();
          return null;
        }).catch(function () {
          if (opened) {
            lost();
          } else {
            // A browser whose probe fails must not lock the member out.
            answer(true);
          }
        });
      });
    }

    /** Opens the vault in this window, taking it from the other one. */
    function takeOver() {
      try {
        sessionStorage.setItem(takeFlag, '1');
      } catch (e) { /* storage blocked: the reload waits as before */ }
      location.reload();
    }

    /** Asks the browser not to clear the site's storage under pressure. */
    async function persist() {
      return navigator.storage && navigator.storage.persist ? navigator.storage.persist() : false;
    }

    return {
      claim: claim,
      takeOver: takeOver,
      key: key,
      replaceKey: replaceKey,
      load: load,
      save: save,
      forget: forget,
      forgetIfClosed: forgetIfClosed,
      persist: persist,
    };
  }

  dutivaVault.registerPasskey = registerPasskey;
  self.dutivaVault = dutivaVault;
})();
