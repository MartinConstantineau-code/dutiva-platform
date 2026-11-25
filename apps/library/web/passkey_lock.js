// The app lock in the browser (ADR-0008, decision 3): a passkey on this
// device's own authenticator (Face ID, Touch ID, Windows Hello, a
// fingerprint), user verification required. The browser and the device
// decide who may unlock; the page never sees a face, a fingerprint or a
// PIN. Like the lock on a phone, it covers the app; the vault's own key
// is kept apart (vault_store.js).
//
// The passkey is made the first time the lock is turned on, and asked for
// at each unlock. Its id is kept in this site's storage; each product has
// its own site, so its own passkey (ADR-0002).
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

    /** Asks the device to confirm it is the member; true when it does. */
    unlock: async function () {
      try {
        var kept = localStorage.getItem(KEY);
        if (!kept) {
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
                authenticatorAttachment: 'platform',
                userVerification: 'required',
                residentKey: 'discouraged',
              },
              attestation: 'none',
              timeout: 60000,
            },
          });
          if (!made) return false;
          localStorage.setItem(KEY, b64(made.rawId));
          return true;
        }
        var got = await navigator.credentials.get({
          publicKey: {
            challenge: random(32),
            allowCredentials: [{ type: 'public-key', id: unb64(kept) }],
            userVerification: 'required',
            timeout: 60000,
          },
        });
        return !!got;
      } catch (e) {
        // Cancelled, timed out, or no authenticator: stay locked.
        return false;
      }
    },
  };
})();
