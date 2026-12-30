// The app lock in the browser (ADR-0008, decision 3): a passkey on this
// device's own authenticator (Face ID, Touch ID, Windows Hello, a
// fingerprint), user verification required. The browser and the device
// decide who may unlock; the page never sees a face, a fingerprint or a
// PIN. Like the lock on a phone, it covers the app; the vault's own key
// is kept apart (vault_store.js), with an optional passkey binding
// when the app provides one (ADR-0032).
//
// The passkey is made when the lock is turned on (`enroll`), and asked
// for at each unlock. Its id is kept in this site's storage; each product
// has its own site, so its own passkey (ADR-0002). Unlocking never makes
// one: with no passkey kept (the site's storage was cleared), the app
// stays locked and its lock screen's "Sign out" is the way out.
//
(function () {
  'use strict';

  var KEY = 'dutiva-lock-credential';

  function b64(bytes) {
    var s = '';
    new Uint8Array(bytes).forEach(function (b) { s += String.fromCharCode(b); });
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  function unb64(text) {
    var s = atob(text.replace(/-/g, '+').replace(/_/g, '/'));
    var out = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
    return out;
  }

  function random(n) {
    return crypto.getRandomValues(new Uint8Array(n));
  }

  self.dutivaLock = {
    /** This browser can verify the member with the device itself. */
    supported: async function () {
      try {
        return !!(self.PublicKeyCredential &&
          await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable());
      } catch (e) {
        return false;
      }
    },

    /**
     * Turns the lock on: makes this site's passkey (a new one replaces any
     * kept before) after the device confirms it is the member; true when
     * it does.
     */
    enroll: async function (extensions) {
      try {
        var name = document.title || 'Dutiva';
        var made = await navigator.credentials.create({
          publicKey: {
            challenge: random(32),
            rp: { name: name },
            user: { id: random(16), name: name, displayName: name },
            pubKeyCredParams: [
              { type: 'public-key', alg: -7 },
              { type: 'public-key', alg: -257 },
            ],
            authenticatorSelection: {
              // The passkey vault preview also takes a roaming security key.
              authenticatorAttachment: extensions ? undefined : 'platform',
              userVerification: 'required',
              residentKey: 'discouraged',
            },
            attestation: 'none',
            timeout: 60000,
            extensions: extensions,
          },
        });
        if (!made) return false;
        localStorage.setItem(KEY, b64(made.rawId));
        return true;
      } catch (e) {
        // Cancelled, timed out, or no authenticator: the lock stays off.
        return false;
      }
    },

    /** Asks the device to confirm it is the member; true when it does. */
    unlock: async function () {
      return !!(await assertion());
    },

    assertion: assertion,
  };

  /** Returns the kept credential's assertion and extension results. */
  async function assertion(extensions, credentialId) {
    try {
      var kept = credentialId || localStorage.getItem(KEY);
      // No passkey kept: nothing can confirm the member, so stay locked.
      if (!kept) return null;
      var got = await navigator.credentials.get({
        publicKey: {
          challenge: random(32),
          allowCredentials: [{ type: 'public-key', id: unb64(kept) }],
          userVerification: 'required',
          timeout: 60000,
          extensions: extensions,
        },
      });
      return got && b64(got.rawId) === kept
        ? { id: kept, extensions: extensions ? got.getClientExtensionResults() : {} }
        : null;
    } catch (e) {
      // Cancelled, timed out, or no authenticator: stay locked.
      return null;
    }
  }
})();
