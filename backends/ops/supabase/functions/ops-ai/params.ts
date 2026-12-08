/* A tool's declared params (HELM.md, the gate: "registered tool, declared
   params only — undeclared input rejected, not ignored"). Each param is a
   small shape; `validateParams` answers the cleaned params or the first key
   that fails. Nothing here touches the database. */

import { isUuid } from '../_shared/http.ts'

export type Param =
  | { t: 'str'; max: number; req?: boolean; about?: string }
  | { t: 'text'; max: number; req?: boolean; about?: string }
  | { t: 'uuid'; req?: boolean; about?: string }
  | { t: 'enum'; of: readonly string[]; req?: boolean; about?: string }
  | { t: 'int'; min: number; max: number; req?: boolean; about?: string }
  | { t: 'bool'; req?: boolean; about?: string }
  | { t: 'day'; req?: boolean; about?: string }
  | { t: 'instant'; req?: boolean; about?: string }
  | { t: 'email'; req?: boolean; about?: string }
  | { t: 'steps'; max: number; req?: boolean; about?: string }

export type Schema = Record<string, Param>

export type Params = Record<string, unknown>

export type Validated = { ok: true; params: Params } | { ok: false; key: string }

const DAY_RE = /^\d{4}-\d{2}-\d{2}$/
const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/

export function isDay(v: unknown): v is string {
  if (typeof v !== 'string' || !DAY_RE.test(v)) return false
  const d = new Date(`${v}T00:00:00Z`)
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === v
}

function one(p: Param, v: unknown): { ok: true; v: unknown } | { ok: false } {
  switch (p.t) {
    case 'str':
    case 'text': {
      if (typeof v !== 'string') return { ok: false }
      const s = p.t === 'str' ? v.trim().replace(/\s+/g, ' ') : v.trim()
      if (s.length > p.max) return { ok: false }
      if (p.req && s === '') return { ok: false }
      return { ok: true, v: s }
    }
    case 'uuid':
      return isUuid(v) ? { ok: true, v: v.toLowerCase() } : { ok: false }
    case 'enum':
      return typeof v === 'string' && p.of.includes(v) ? { ok: true, v } : { ok: false }
    case 'int':
      return typeof v === 'number' && Number.isInteger(v) && v >= p.min && v <= p.max
        ? { ok: true, v }
        : { ok: false }
    case 'bool':
      return typeof v === 'boolean' ? { ok: true, v } : { ok: false }
    case 'day':
      return isDay(v) ? { ok: true, v } : { ok: false }
    case 'instant': {
      if (typeof v !== 'string' || v.length > 40) return { ok: false }
      const t = Date.parse(v)
      return Number.isNaN(t) ? { ok: false } : { ok: true, v: new Date(t).toISOString() }
    }
    case 'email': {
      if (typeof v !== 'string') return { ok: false }
      const s = v.trim().toLowerCase()
      return s.length <= 254 && EMAIL_RE.test(s) ? { ok: true, v: s } : { ok: false }
    }
    case 'steps': {
      if (!Array.isArray(v) || v.length === 0 || v.length > p.max) return { ok: false }
      const out: { title: string; offset_days: number }[] = []
      for (const s of v) {
        if (!s || typeof s !== 'object' || Array.isArray(s)) return { ok: false }
        const r = s as Record<string, unknown>
        if (Object.keys(r).some((k) => k !== 'title' && k !== 'offset_days')) return { ok: false }
        const title = typeof r.title === 'string' ? r.title.trim() : ''
        const off = r.offset_days ?? 0
        if (title === '' || title.length > 300) return { ok: false }
        if (typeof off !== 'number' || !Number.isInteger(off) || off < 0 || off > 3650) {
          return { ok: false }
        }
        out.push({ title, offset_days: off })
      }
      return { ok: true, v: out }
    }
  }
}

/** Declared keys only; a required key present; an optional key may be left
    out or null (then it is absent). */
export function validateParams(schema: Schema, raw: unknown): Validated {
  if (raw === undefined || raw === null) raw = {}
  if (typeof raw !== 'object' || Array.isArray(raw)) return { ok: false, key: '(params)' }
  const input = raw as Record<string, unknown>
  for (const k of Object.keys(input)) {
    if (!(k in schema)) return { ok: false, key: k }
  }
  const out: Params = {}
  for (const [k, p] of Object.entries(schema)) {
    const v = input[k]
    if (v === undefined || v === null) {
      if (p.req) return { ok: false, key: k }
      continue
    }
    const r = one(p, v)
    if (!r.ok) return { ok: false, key: k }
    if (r.v === '' && !p.req) continue
    out[k] = r.v
  }
  return { ok: true, params: out }
}

/** The shape a prompt shows the model: `{"title":"<string ≤300, required>"}`. */
export function describeSchema(schema: Schema): string {
  const parts = Object.entries(schema).map(([k, p]) => {
    const req = p.req ? ', required' : ''
    const about = p.about ? ` — ${p.about}` : ''
    switch (p.t) {
      case 'str':
      case 'text':
        return `"${k}":"<text ≤${p.max}${req}${about}>"`
      case 'uuid':
        return `"${k}":"<id${req}${about}>"`
      case 'enum':
        return `"${k}":"<${p.of.join('|')}${req}${about}>"`
      case 'int':
        return `"${k}":<integer ${p.min}–${p.max}${req}${about}>`
      case 'bool':
        return `"${k}":<true|false${req}${about}>`
      case 'day':
        return `"${k}":"<YYYY-MM-DD${req}${about}>"`
      case 'instant':
        return `"${k}":"<ISO date-time${req}${about}>"`
      case 'email':
        return `"${k}":"<email${req}${about}>"`
      case 'steps':
        return `"${k}":[{"title":"<text ≤300>","offset_days":<0–3650>}] (1–${p.max}${req})`
    }
  })
  return `{${parts.join(',')}}`
}
