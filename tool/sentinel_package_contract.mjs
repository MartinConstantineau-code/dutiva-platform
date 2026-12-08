// ADR-0037 lab package verification. Returns no executable or install command.
import { createHash, verify } from 'node:crypto';

const DOMAIN = 'DUTIVA-SENTINEL-PACKAGE-V1';
const MAX_MANIFEST = 4096;
const MAX_ARTIFACT = 16 * 1024 * 1024; // lab limit, not production policy
const targets = new Set(['linux:x64', 'linux:arm64', 'windows:x64', 'windows:arm64', 'darwin:x64', 'darwin:arm64']);
const name = /^[a-z0-9][a-z0-9_-]{0,63}$/;
const hex = /^[a-f0-9]{64}$/;

export function digest(bytes) {
  return createHash('sha256').update(bytes).digest('hex');
}

// A fixed-order array with canonical JSON avoids duplicate property ambiguity.
// The digest covers exact artifact bytes; no archive extraction takes place.
export function manifestBytes(fields) {
  return Buffer.from(JSON.stringify([DOMAIN, ...fields]), 'utf8');
}

export function inspectPackage({ manifest, artifact, signature, trustedSigners, target, installedRevision }) {
  try {
    if (!Buffer.isBuffer(manifest) || manifest.length > MAX_MANIFEST ||
        !Buffer.isBuffer(artifact) || artifact.length === 0 || artifact.length > MAX_ARTIFACT ||
        !Buffer.isBuffer(signature) || signature.length !== 64) return 'invalid_input';
    const data = JSON.parse(manifest.toString('utf8'));
    if (!Array.isArray(data) || data.length !== 8 || data[0] !== DOMAIN ||
        !manifestBytes(data.slice(1)).equals(manifest)) return 'invalid_manifest';
    const [, signer, packageId, platform, revision, size, hash, capability] = data;
    if (typeof signer !== 'string' || !name.test(signer) ||
        typeof packageId !== 'string' || !name.test(packageId) ||
        !targets.has(platform) || !Number.isSafeInteger(revision) || revision < 1 ||
        !Number.isSafeInteger(size) || size !== artifact.length ||
        typeof hash !== 'string' || !hex.test(hash) ||
        !['host_firewall', 'disk_encryption'].includes(capability)) return 'invalid_manifest';
    const trust = trustedSigners.get(signer);
    if (!trust || trust.active !== true || trust.key.asymmetricKeyType !== 'ed25519' ||
        !trust.packages.has(packageId) || !verify(null, manifest, trust.key, signature)) return 'untrusted';
    if (!target || target.platform !== platform || target.packageId !== packageId ||
        target.capability !== capability || target.supported !== true) return 'incompatible';
    if (!Number.isSafeInteger(installedRevision) || installedRevision < 0 || revision <= installedRevision) return 'not_newer';
    if (digest(artifact) !== hash) return 'digest_mismatch';
    return 'verified_fixture'; // authenticity/integrity only; not authorization to install
  } catch {
    return 'invalid_input';
  }
}
