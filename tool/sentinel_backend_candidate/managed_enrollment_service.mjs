// Staged backend service boundary; no HTTP listener or database credentials.
import { verifyEnrollmentProof } from './managed_enrollment_proof.mjs';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const FIELDS = ['organization','asset','invitation','token','publicKeyHex','signatureHex'];
function decode(value, bytes) {
  if (typeof value !== 'string' || value.length !== bytes * 2 || !/^[0-9a-f]+$/.test(value)) return null;
  return Uint8Array.from(value.match(/../g), pair => Number.parseInt(pair,16));
}

// Caller must enforce request size, TLS and admission rate limits before
// entering this function. The injected RPC uses a trusted scoped principal.
// Never log input, RPC errors or invitation digests. No execution authority.
export async function enrollDevice(input, consumeInvite) {
  if (!input || typeof input !== 'object' || Array.isArray(input) ||
      Object.keys(input).length !== FIELDS.length || !FIELDS.every(k => Object.hasOwn(input,k))) return {status:'refused'};
  const {organization,asset,invitation,token,publicKeyHex,signatureHex} = input;
  const scope = {organization,asset,invitation};
  const publicKey = decode(publicKeyHex,32 + 1952), signature = decode(signatureHex,64 + 3309);
  const verified = await verifyEnrollmentProof(scope,token,publicKey,signature);
  if (!verified) return {status:'refused'};
  try {
    const {data,error} = await consumeInvite({p_org:organization,p_asset:asset,p_invitation:invitation,
      p_token_digest:verified.tokenDigest,p_public_key_hex:verified.publicKeyHex});
    if (error || (data !== null && (typeof data !== 'string' || !UUID.test(data)))) return {status:'unavailable'};
    return data === null ? {status:'refused'} : {status:'enrolled',enrollment:data};
  } catch { return {status:'unavailable'}; }
}
