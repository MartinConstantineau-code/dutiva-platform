/**
 * Shared Dutiva Signature invite send helpers for send-signing-invite and
 * signing-reminder-scheduler. Email copy mirrors
 * src/features/app/documents/signingInviteEmail.ts — keep both in sync.
 */

import { resendSend } from './resendSend.ts'

export type Lang = 'en' | 'fr'

const pick = (lang: Lang, en: string, fr: string) => (lang === 'fr' ? fr : en)

const DISCLAIMER = {
  en: 'Dutiva provides practical HR workflow support and compliance-oriented guidance. It does not provide legal advice. Electronic signatures are captured by Dutiva Signature with consent and an audit trail; suitability for your use case is your organization’s responsibility.',
  fr: 'Dutiva offre un soutien pratique aux flux de travail RH et des conseils axés sur la conformité. Il ne fournit pas de conseils juridiques. Les signatures électroniques sont capturées par Signature Dutiva avec consentement et journal d’audit; la pertinence pour votre usage relève de votre organisation.',
}

export function buildExternalSigningUrl(siteUrl: string, token: string, language: Lang): string {
  const base = siteUrl.replace(/\/+$/, '')
  const prefix = language === 'fr' ? '/fr' : ''
  return `${base}${prefix}/sign/${token}`
}

export function renderSigningInviteEmail(ctx: {
  language: Lang
  recipientName: string
  organizationName: string
  documentTitle: string
  documentRef: string
  signingUrl: string
  actorLabel?: string
  reminder?: boolean
}): { subject: string; text: string } {
  const lang = ctx.language
  const brand = pick(lang, 'Dutiva Signature', 'Signature Dutiva')
  const greeting = pick(lang, `Hello ${ctx.recipientName},`, `Bonjour ${ctx.recipientName},`)
  const intro = ctx.actorLabel
    ? pick(
        lang,
        `${ctx.actorLabel} at ${ctx.organizationName} has asked you to review and electronically sign the following document:`,
        `${ctx.actorLabel} de ${ctx.organizationName} vous demande de passer en revue et de signer électroniquement le document suivant :`,
      )
    : pick(
        lang,
        `${ctx.organizationName} has asked you to review and electronically sign the following document:`,
        `${ctx.organizationName} vous demande de passer en revue et de signer électroniquement le document suivant :`,
      )
  const reminderIntro = pick(
    lang,
    `This is a reminder to sign the following document from ${ctx.organizationName}:`,
    `Rappel : veuillez signer le document suivant de ${ctx.organizationName} :`,
  )
  const docLine = `${ctx.documentTitle}\n${pick(lang, 'Reference', 'Référence')}: ${ctx.documentRef}`
  const cta = pick(
    lang,
    `Open the secure signing page (no Dutiva account required):\n${ctx.signingUrl}`,
    `Ouvrez la page de signature sécurisée (aucun compte Dutiva requis) :\n${ctx.signingUrl}`,
  )
  const expiry = pick(
    lang,
    'This link expires after 30 days or when the envelope is voided. Do not forward it — it is personal to you.',
    'Ce lien expire après 30 jours ou lorsque l’enveloppe est annulée. Ne le transférez pas — il vous est personnel.',
  )
  const sign = pick(lang, `— ${brand}`, `— ${brand}`)
  const subject = ctx.reminder
    ? pick(
        lang,
        `${brand} reminder: please sign ${ctx.documentRef}`,
        `${brand} — rappel : veuillez signer ${ctx.documentRef}`,
      )
    : pick(
        lang,
        `${brand}: please sign ${ctx.documentRef}`,
        `${brand} : veuillez signer ${ctx.documentRef}`,
      )
  return {
    subject,
    text: [
      greeting,
      ctx.reminder ? reminderIntro : intro,
      docLine,
      cta,
      expiry,
      DISCLAIMER[lang],
      sign,
    ].join('\n\n'),
  }
}

async function sha256Hex(text: string): Promise<string> {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Array.from(new Uint8Array(bytes), (b) => b.toString(16).padStart(2, '0')).join('')
}

/** Resend keeps an idempotency key for 24 hours. The initial invite has one
    stable operation identity per recipient and exact email content, so a retry
    after a lost provider response or local receipt write cannot send a second
    copy. A reminder is one operation per recipient/content/UTC day: a later
    reminder is deliberate new mail, while same-day recovery remains
    idempotent. */
export async function signingInviteIdempotencyKey(
  row: Pick<RecipientRow, 'id' | 'email'>,
  reminder: boolean,
  content: { subject: string; text: string },
  now = new Date(),
): Promise<string> {
  const contentHash = await sha256Hex(
    [row.email.trim().toLowerCase(), content.subject, content.text].join('\n'),
  )
  const day = reminder ? `/${now.toISOString().slice(0, 10)}` : ''
  return `${reminder ? 'signing-reminder' : 'signing-invite'}/${row.id}/${contentHash}${day}`
}

export type RecipientRow = {
  id: string
  name: string
  email: string
  signing_order: number
  signing_token: string | null
  token_expires_at: string | null
  last_invite_sent_at?: string | null
  initial_invite_started_at?: string | null
  initial_invite_operation_key?: string | null
}

export function filterTurnRecipients<T extends { signing_order: number }>(
  rows: T[],
  turnOnly: boolean,
): T[] {
  if (!turnOnly || rows.length === 0) return rows
  const minOrder = Math.min(...rows.map((r) => r.signing_order))
  return rows.filter((r) => r.signing_order === minOrder)
}

export async function sendInviteToRecipient(
  // Structural PostgREST client. The helper is shared by tests and edge
  // functions, so this stays narrower than importing the runtime client type.
  admin: { from: (table: string) => any },
  opts: {
    apiKey: string
    from: string
    organizationId: string
    documentId: string
    documentRef: string
    documentTitle: string
    organizationName: string
    siteUrl: string
    language: Lang
    actorLabel: string
    row: RecipientRow
    reminder?: boolean
  },
): Promise<{ ok: true } | { ok: false; error: string }> {
  const signingToken = opts.row.signing_token
  if (!signingToken) return { ok: false, error: 'missing_token' }
  const expiresAt = opts.row.token_expires_at ? new Date(String(opts.row.token_expires_at)) : null
  if (expiresAt && expiresAt.getTime() <= Date.now()) return { ok: false, error: 'token_expired' }

  const signingUrl = buildExternalSigningUrl(opts.siteUrl, signingToken, opts.language)
  const email = renderSigningInviteEmail({
    language: opts.language,
    recipientName: String(opts.row.name),
    organizationName: opts.organizationName,
    documentTitle: opts.documentTitle,
    documentRef: opts.documentRef,
    signingUrl,
    actorLabel: opts.reminder ? undefined : opts.actorLabel,
    reminder: opts.reminder,
  })
  const reminder = opts.reminder === true
  const initial = !reminder
  const completionText = opts.row.last_invite_sent_at ? String(opts.row.last_invite_sent_at) : null
  const reservationText = opts.row.initial_invite_started_at
    ? String(opts.row.initial_invite_started_at)
    : null
  const reservationAt = reservationText ? new Date(reservationText) : null
  const reservationAgeMs = reservationAt && !Number.isNaN(reservationAt.getTime())
    ? Date.now() - reservationAt.getTime()
    : null
  const operationKey = opts.row.initial_invite_operation_key
    ? String(opts.row.initial_invite_operation_key)
    : null
  const idempotencyKey = await signingInviteIdempotencyKey(opts.row, reminder, email)

  if (!completionText && reservationAt) {
    if (
      reminder ||
      operationKey !== idempotencyKey ||
      reservationAgeMs == null ||
      reservationAgeMs >= 23 * 60 * 60_000
    ) {
      return { ok: false, error: 'invite_unconfirmed' }
    }
  }

  if (initial && !completionText && !reservationAt) {
    const startedAt = new Date().toISOString()
    const { data: claimedRows, error: claimError } = await admin
      .from('hr_document_recipients')
      .update({
        initial_invite_started_at: startedAt,
        initial_invite_operation_key: idempotencyKey,
      })
      .eq('id', opts.row.id)
      .is('last_invite_sent_at', null)
      .is('initial_invite_started_at', null)
      .select('id')
    if (claimError) return { ok: false, error: claimError.message }
    if (!Array.isArray(claimedRows) || claimedRows.length === 0) {
      return { ok: false, error: 'invite_unconfirmed' }
    }
  }

  let providerMessageId: string | null = null
  const alreadySent = initial && completionText != null
  if (!alreadySent) {
    try {
      providerMessageId = await resendSend(
        opts.apiKey,
        opts.from,
        {
          to: String(opts.row.email),
          subject: email.subject,
          text: email.text,
        },
        idempotencyKey,
      )
    } catch (e) {
      const message = String(e instanceof Error ? e.message : e).slice(0, 300)
      const providerStatus = /^Resend send failed \((\d+)\)/.exec(message)?.[1]
      if (initial && providerStatus && Number(providerStatus) >= 400 && Number(providerStatus) < 500) {
        await admin
          .from('hr_document_recipients')
          .update({ initial_invite_started_at: null, initial_invite_operation_key: null })
          .eq('id', opts.row.id)
          .is('last_invite_sent_at', null)
      }
      return { ok: false, error: message }
    }

    const sentAt = new Date().toISOString()
    const patch: Record<string, unknown> = {
      last_invite_sent_at: sentAt,
      initial_invite_started_at: null,
      initial_invite_operation_key: null,
      invite_provider_message_id: providerMessageId,
      invite_delivery_status: null,
      invite_delivery_detail: null,
      invite_delivery_updated_at: null,
    }
    if (reminder) patch.last_reminder_sent_at = sentAt

    const { error: updateError } = await admin
      .from('hr_document_recipients')
      .update(patch)
      .eq('id', opts.row.id)
    if (updateError) return { ok: false, error: updateError.message }
  }

  const eventType = reminder ? 'signing_invite_reminded' : 'signing_invite_sent'
  let auditExists = false
  if (initial) {
    const { data: existingAudit, error: auditReadError } = await admin
      .from('hr_document_audit_events')
      .select('id')
      .eq('organization_id', opts.organizationId)
      .eq('document_id', opts.documentId)
      .eq('event_type', eventType)
      .eq('meta', String(opts.row.email))
      .limit(1)
    if (auditReadError) return { ok: false, error: auditReadError.message }
    auditExists = Array.isArray(existingAudit) && existingAudit.length > 0
  }
  if (!auditExists) {
    const { error: auditError } = await admin.from('hr_document_audit_events').insert({
      organization_id: opts.organizationId,
      document_id: opts.documentId,
      event_type: eventType,
      actor_label: opts.actorLabel,
      meta: String(opts.row.email),
    })
    if (auditError) return { ok: false, error: auditError.message }
  }
  return { ok: true }
}
