// Candidate wire adapter, not connected to the production core.
// An operation result is historical; the accompanying snapshot is current
// at the server transaction boundary, not necessarily at receipt time.
const validVersion = v => typeof v === 'string' && /^(0|[1-9][0-9]{0,18})$/.test(v) && BigInt(v) <= 9223372036854775807n;
const validState = s => s && validVersion(s.epoch) && validVersion(s.revision) &&
  typeof s.confirmed === 'boolean' && typeof s.consent === 'boolean' && typeof s.deleted === 'boolean' &&
  (!s.consent || (s.confirmed && !s.deleted));

export function reconcileReceipt(local, pending, receipt) {
  // Caller binds product/account and request identity via authenticated transport.
  // Fail closed if a receipt is not for the exact pending operation and memory.
  if (!validState(local) || !pending || !receipt || receipt.operation_id !== pending.operation_id ||
      receipt.memory_id !== pending.memory_id || !validState(receipt.state) ||
      !['ok','already_confirmed','stale','denied','not_found','key_conflict'].includes(receipt.result)) {
    return {status:'invalid', mayRead:false, keepPending:true};
  }
  const s = receipt.state;
  if (BigInt(s.epoch) < BigInt(local.epoch) || BigInt(s.revision) < BigInt(local.revision)) {
    return {status:'outdated', mayRead:false, keepPending:true};
  }
  // Same version with different state indicates an invalid or divergent snapshot.
  if (s.epoch === local.epoch && s.revision === local.revision &&
      (s.confirmed !== local.confirmed || s.consent !== local.consent || s.deleted !== local.deleted)) {
    return {status:'conflict', mayRead:false, keepPending:true};
  }
  // A locally queued withdrawal/delete or global revocation must suppress
  // eligibility even if the server snapshot still says consent=true.
  const suppressed = local.withdrawalPending === true || local.deleted ||
    ['withdraw','revoke_all','delete'].includes(pending.kind);
  const accepted = receipt.result === 'ok' || receipt.result === 'already_confirmed';
  return {status:accepted ? 'acknowledged' : 'rejected',
    mayRead:accepted && !suppressed && s.confirmed && s.consent && !s.deleted,
    keepPending:false, state:s};
}
