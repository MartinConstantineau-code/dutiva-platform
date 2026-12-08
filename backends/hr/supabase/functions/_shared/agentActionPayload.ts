/* Strict payload grammar for the write tools a server-filed Advisor
   proposal may execute. `targetId` is internal authority state added at
   filing time; every other key is the client/catalog contract. */

export type PayloadRow = Record<string, unknown>

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const DAY_RE = /^\d{4}-\d{2}-\d{2}$/
const PRIORITIES = ['low', 'medium', 'high', 'critical']
const CHANNELS = ['email', 'meeting', 'intranet', 'letter', 'other']
const MESSAGE_STATUSES = ['draft', 'scheduled', 'sent']

function str(value: unknown, max: number, required = false): boolean {
  if (value === undefined || value === null) return !required
  return typeof value === 'string' && value.trim() !== '' && [...value.trim()].length <= max
}

function pick(value: unknown, values: string[]): boolean {
  return (
    value === undefined || value === null || (typeof value === 'string' && values.includes(value))
  )
}

function day(value: unknown): boolean {
  if (value === undefined || value === null) return true
  if (typeof value !== 'string' || !DAY_RE.test(value)) return false
  const [year, month, date] = value.split('-').map(Number)
  if (year < 1 || month < 1 || month > 12 || date < 1) return false
  const leap = year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0)
  const days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
  return date <= days[month - 1]
}

function target(value: unknown): boolean {
  return typeof value === 'string' && UUID_RE.test(value)
}

function email(value: unknown): boolean {
  if (typeof value !== 'string' || value.length > 200 || /\s/.test(value)) return false
  // A single conventional mailbox, not a display name or recipient list.
  const parts = value.split('@')
  if (parts.length !== 2) return false
  const [local, domain] = parts
  if (!local || local.length > 64 || !/^[A-Za-z0-9.!#$%&'*+\/=?^_`{|}~-]+$/.test(local)) return false
  if (local.startsWith('.') || local.endsWith('.') || local.includes('..')) return false
  const labels = domain.split('.')
  return labels.length >= 2 && labels.every((label) =>
    /^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/.test(label),
  )
}

function keys(payload: PayloadRow, allowed: string[]): boolean {
  return Object.keys(payload).every((key) => allowed.includes(key))
}

export function validAgentActionPayload(toolId: string, payload: PayloadRow): boolean {
  switch (toolId) {
    case 'tasks.create':
      return (
        keys(payload, ['title', 'priority', 'dueDate', 'details']) &&
        str(payload.title, 200, true) &&
        pick(payload.priority, PRIORITIES) &&
        day(payload.dueDate) &&
        str(payload.details, 2000)
      )
    case 'tasks.complete':
      return (
        keys(payload, ['title', 'targetId']) &&
        str(payload.title, 200, true) &&
        target(payload.targetId)
      )
    case 'communications.log':
      return (
        keys(payload, ['title', 'audience', 'channel', 'status', 'scheduledFor', 'note']) &&
        str(payload.title, 200, true) &&
        str(payload.audience, 160) &&
        pick(payload.channel, CHANNELS) &&
        pick(payload.status, MESSAGE_STATUSES) &&
        day(payload.scheduledFor) &&
        str(payload.note, 500)
      )
    case 'communications.mark_sent':
      return (
        keys(payload, ['title', 'targetId']) &&
        str(payload.title, 200, true) &&
        target(payload.targetId)
      )
    case 'documents.approve':
      return (
        keys(payload, ['title', 'targetId']) &&
        str(payload.title, 200, true) &&
        target(payload.targetId)
      )
    case 'documents.send_for_signature':
      return (
        keys(payload, ['title', 'targetId', 'email', 'name']) &&
        str(payload.title, 200, true) &&
        target(payload.targetId) &&
        email(payload.email) &&
        str(payload.name, 160)
      )
    default:
      return false
  }
}
