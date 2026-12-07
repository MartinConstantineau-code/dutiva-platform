// Review-only consent cutover adapter. No production I/O or migration.
const version = v => typeof v === 'string' && /^(0|[1-9][0-9]{0,18})$/.test(v) && BigInt(v) <= 9223372036854775807n;
const isObject = v => v !== null && typeof v === 'object' && !Array.isArray(v);
const patchable = new Set(['text','kind','subject_kind','subject_ref','review_at','expires_at']);

// Preserve the original durable operation for reconciliation. Never turn a
// legacy positive intent into a fresh versioned grant using a pulled version.
// Decisions describe a migration plan; they do not dispatch or delete data.
export function classifyLegacy(op) {
  if (!isObject(op) || typeof op.id !== 'string' || !op.id || typeof op.kind !== 'string') return 'quarantine';
  switch (op.kind) {
    case 'create': return 'hold_content_for_review';
    case 'confirm': return 'hold_confirmation_for_review';
    case 'consent': return op.allow === false ? 'preserve_withdrawal' : op.allow === true ? 'require_fresh_choice' : 'quarantine';
    case 'delete': return 'preserve_delete';
    case 'patch': return isObject(op.fields) && Object.keys(op.fields).length > 0 && Object.keys(op.fields).every(k=>patchable.has(k)) ? 'hold_until_row_reconciled' : 'quarantine';
    default: return 'quarantine';
  }
}

// Account-wide withdrawal has no row snapshot. A successful receipt is
// historical; it does not authorize any row or settle later operations.
// Even a valid receipt must be followed by a complete version-aware pull.
export function reconcileGlobalWithdrawal(local, pending, receipt) {
  const hold = status => ({status, suppressContext:true, keepPending:true, requireFullPull:true});
  if (!isObject(local) || !version(local.epoch) || !isObject(pending) || pending.kind !== 'revoke_all' ||
      typeof pending.operation_id !== 'string' || !pending.operation_id || !version(pending.observedEpoch) ||
      !isObject(receipt) || receipt.operation_id !== pending.operation_id || receipt.memory_id !== null || receipt.state !== null ||
      !version(receipt.epoch) || !['ok','denied','stale','not_found','key_conflict'].includes(receipt.result)) return hold('invalid');
  if (receipt.result !== 'ok') return hold('rejected');
  if (BigInt(receipt.epoch) < BigInt(local.epoch) || BigInt(receipt.epoch) <= BigInt(pending.observedEpoch)) return hold('outdated');
  return {status:'acknowledged', epoch:receipt.epoch, suppressContext:true, keepPending:false, requireFullPull:true};
}
