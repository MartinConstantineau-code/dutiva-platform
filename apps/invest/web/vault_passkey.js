// ADR-0032 preview for Invest. Stage a second wrapping under the passkey
// PRF and remove the device wrapping only after a later assertion opens
// the staged copy. The encrypted vault file and database key stay the same.
(function () {
  'use strict';

  const context = new TextEncoder().encode('Dutiva Invest vault v1 ' + location.origin);
  const info = new TextEncoder().encode('Dutiva Invest vault AES-GCM wrapping key');
  const lock = self.dutivaLock;
  const records = self.dutivaVault.registerPasskey('invest', openKey);
  let preview = false;
  let sealedCredential;
  let openingKey;
  let discardTimer;

  function discardOpeningKey() {
    openingKey = undefined;
    clearTimeout(discardTimer);
  }

  self.addEventListener('pagehide', discardOpeningKey);

  function allowOpen(record, wrap) {
    discardOpeningKey();
    openingKey = { version: String(record.iv), wrap, expires: Date.now() + 10000 };
    discardTimer = setTimeout(discardOpeningKey, 10000);
  }

  async function openKey(record) {
    const allowed = openingKey;
    discardOpeningKey();
    if (!allowed || allowed.expires < Date.now() || allowed.version !== String(record.iv)) {
      throw new Error('vault_passkey_required');
    }
    return unwrap(record, allowed.wrap);
  }

  function authenticate(credential = sealedCredential) {
    return lock.assertion({ prf: { eval: { first: context } } }, credential);
  }

  async function wrappingKey(assertion) {
    const result = assertion.extensions.prf?.results?.first;
    if (!result || result.byteLength !== 32) return null;
    const seed = await crypto.subtle.importKey('raw', result, 'HKDF', false, ['deriveKey']);
    return crypto.subtle.deriveKey(
      { name: 'HKDF', hash: 'SHA-256', salt: context, info },
      seed, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt'],
    );
  }

  async function unwrap(record, wrap) {
    const raw = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: record.iv }, wrap, record.data);
    if (raw.byteLength !== 32) throw new Error('vault_invalid_key');
    return new Uint8Array(raw);
  }

  async function encrypt(raw, wrap) {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const data = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, wrap, raw);
    return { iv, data };
  }

  async function stage(record, passkey, wrap) {
    const raw = await unwrap(record, record.wrap);
    try {
      const pending = { ...await encrypt(raw, wrap), passkey };
      return records.replace(record, { ...record, pending });
    } finally {
      raw.fill(0);
    }
  }

  async function unlock(opening) {
    discardOpeningKey();
    try {
      const assertion = await authenticate();
      if (!assertion) return false;
      const record = await records.read();
      if (!record || (!preview && !record.passkey)) return true;
      const wrap = await wrappingKey(assertion);
      if (record.passkey) {
        if (!wrap || record.passkey !== assertion.id) return false;
        (await unwrap(record, wrap)).fill(0);
        if (opening) allowOpen(record, wrap);
        return true;
      }
      // A passkey without PRF can still open the existing display lock.
      if (!wrap) return true;
      if (record.pending?.passkey !== assertion.id) {
        return await stage(record, assertion.id, wrap);
      }
      // The result must open the independently staged wrapping. If it
      // cannot, the original record remains intact.
      try {
        (await unwrap(record.pending, wrap)).fill(0);
      } catch (e) {
        return true;
      }
      if (!await records.replace(record, record.pending)) return false;
      sealedCredential = record.pending.passkey;
      if (opening) allowOpen(record.pending, wrap);
      return true;
    } catch (e) {
      return false;
    }
  }

  async function disable() {
    discardOpeningKey();
    try {
      const record = await records.read();
      if (!record) return true;
      if (!record.passkey) {
        if (!record.pending) return true;
        const { wrap, iv, data } = record;
        return await records.replace(record, { wrap, iv, data });
      }
      const assertion = await authenticate(record.passkey);
      if (assertion?.id !== record.passkey) return false;
      const oldWrap = await wrappingKey(assertion);
      if (!oldWrap) return false;
      const raw = await unwrap(record, oldWrap);
      try {
        const wrap = await crypto.subtle.generateKey(
          { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt'],
        );
        if (!await records.replace(record, { ...await encrypt(raw, wrap), wrap })) return false;
        sealedCredential = undefined;
        return true;
      } finally {
        raw.fill(0);
      }
    } catch (e) {
      return false;
    }
  }

  self.dutivaInvestVault = {
    configure: (enabled) => { preview = enabled; },
    supported: () => Boolean(self.isSecureContext && self.PublicKeyCredential && navigator.credentials),
    // Read before the user gesture so unlock can ask immediately even
    // if the display lock's credential was cleared or replaced.
    sealed: async () => Boolean(sealedCredential = (await records.read())?.passkey),
    enroll: () => lock.enroll(preview ? { prf: {} } : undefined),
    unlock,
    disable,
  };
})();
