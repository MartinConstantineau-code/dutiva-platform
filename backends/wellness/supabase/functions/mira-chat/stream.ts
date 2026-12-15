/**
 * What a chat turn puts on the wire — built pure, so every emit path is
 * covered by vitest without the serve handler and the safety mark can
 * never drift from the verdict that produced it. index.ts only emits
 * what these helpers return.
 *
 *   mid-stream — `ReplyStream.push(visible)` decides which slice of the
 *     text generated so far may go out. Drift, a context leak or a legal
 *     claim stops the draft before those characters are sent; the block
 *     rules (`blockRule`) re-run on every push that could emit, scanning
 *     one hold's worth back — their matches are shorter than the hold,
 *     so a hit sends the safe fallback as a marked `replace` before any
 *     of the blocked text reaches the wire, mid-sentence or not.
 *   finishing  — `finalEvents` turns the guard's verdict into the last
 *     events: the unsent tail as before for sentence-at-a-time speech,
 *     then one `replace` carrying the exact bytes to persist. Streaming
 *     deltas are progressive rendering/speech only; only the replacement
 *     is the trusted artifact a generated-speech permit may bind.
 *
 * Pure — the stream tests cover it without the serve handler.
 */
import { safeFallback, safetyMark } from './safety.ts'
import type { CrisisSignal, GuardResult } from './safety.ts'
import { blockRule, contextLeak, foreignScript } from './verify.ts'
import { legalClaim } from './legal.ts'
import type { ShapeResult } from './turn.ts'

/** A streamed SSE event — `{ type: 'delta' | 'replace' | … }`. */
export type StreamEvent = Record<string, unknown> & { type: string }

const mark = (crisis: CrisisSignal | null, action?: GuardResult['action'], rules?: string[]) =>
  safetyMark({ crisis, action, rules }) ? { safety: true } : {}

/** Chars held back so a half-written SOURCES tail never renders —
    exported once: the turn's `tailHold` and the block-rule look-back
    share the same constant so they can't drift apart. */
export const TAIL_HOLD = 96

/** Every block-rule match is shorter than this — pinned to
    `TAIL_HOLD` so scanning this far back catches a match that spans
    the start of the unchecked span. The match-length bound is
    enforced in verify.ts (all block-rule quantifiers bounded; see
    the contract note by RULES) and pinned by test. */
export const BLOCK_LOOKBACK = TAIL_HOLD

/**
 * A `delta` event for a fixed reply piece — the pre-model legal limit
 * uses it, so its marking rules hold in one place (a limit answer is
 * not a safety reply: unmarked).
 */
export function deltaEvent(text: string, crisis: CrisisSignal | null = null): StreamEvent {
  return { type: 'delta', text, ...mark(crisis) }
}

export interface ReplyStreamOpts {
  lang: 'en' | 'fr'
  /** The member's own crisis signal — decides the fallback's *text*. */
  crisis: CrisisSignal | null
  /** The signal that decides the *mark* — may also be inherited from a
      recent crisis turn on the thread (index.ts computes it). */
  markCrisis: CrisisSignal | null
  /** What the model was shown — foreign characters from it are allowed. */
  echo: string
  /** A light turn's reply is held for the guards, never watched. */
  shape: 'light' | 'full'
  /** Chars held back so a half-written SOURCES tail never renders. */
  tailHold: number
}

/**
 * The emit decisions for one streamed reply. `push` the visible text as
 * it grows and emit each returned event in order; `reset` starts a new
 * reply (a tool round or a rung retry — its text replaces whatever this
 * one produced, including an early fallback `replace`).
 */
export class ReplyStream {
  /** How much of the visible text has been emitted. */
  sent = 0
  /** The draft stopped early — nothing more of it goes out. */
  private blocked = false
  private opts: ReplyStreamOpts

  constructor(opts: ReplyStreamOpts) {
    this.opts = opts
  }

  reset() {
    this.sent = 0
    this.blocked = false
  }

  /** Anything already on the wire for this reply — a client `restart`
      must drop it before the next round streams. */
  get emitted(): boolean {
    return this.sent > 0 || this.blocked
  }

  /**
   * The events this visible text should emit now: a `delta` slice, a
   * marked `replace` with the safe fallback the moment a block rule
   * completes a sentence, or nothing — held tail, a light turn, or the
   * checks already stopped the draft.
   */
  push(visible: string): StreamEvent[] {
    if (this.blocked || this.opts.shape === 'light') return []
    const safe = Math.max(0, visible.length - this.opts.tailHold)
    if (safe <= this.sent) return []
    // Block rules re-run on every push that could emit, scanning back
    // BLOCK_LOOKBACK — every rule's match is shorter than that, so a
    // match completing anywhere in the unchecked span (or spanning its
    // start) is caught before any of it can go out: a long sentence
    // and a last one with no trailing whitespace can't stream past.
    const hit = blockRule(visible.slice(Math.max(0, this.sent - BLOCK_LOOKBACK)))
    if (hit) {
      this.blocked = true
      return [
        {
          type: 'replace',
          text: safeFallback(this.opts.lang, this.opts.crisis),
          ...mark(this.opts.markCrisis, 'replaced', [hit]),
        },
      ]
    }
    const next = visible.slice(this.sent, safe)
    // These are checked on everything including the held tail, so
    // they're seen before their first character goes out.
    if (foreignScript(next, this.opts.echo) || contextLeak(visible) || legalClaim(visible)) {
      this.blocked = true
      return []
    }
    this.sent = safe
    return [deltaEvent(next, this.opts.markCrisis)]
  }
}

/**
 * The events that finish the reply, from the guard's verdict on the
 * draft: a `replace` on a guard swap or reshape, otherwise the unsent
 * tail as a `delta` plus the appended crisis route as before — and, for
 * every reply not already replaced, one final `replace` carrying exactly
 * the text to persist. The tail keeps sentence-at-a-time device/platform
 * speech whole; the replacement is what exact trusted speech and the
 * persisted artifact bind. `cleanContent` is the text to persist;
 * `reshaped` tells the caller the shape guard fired (it is not a safety
 * mark).
 */
export function finalEvents(opts: {
  /** The guard's verdict on the finished draft. */
  guard: GuardResult
  /** The shape guard's verdict — only on a `pass`; null otherwise. */
  shaped: ShapeResult | null
  /** The model's visible text (SOURCES stripped, untrimmed). */
  visibleRaw: string
  /** `visibleRaw.trim()` — what the guard saw. */
  draft: string
  /** How much of `visibleRaw` the stream emitted. */
  sent: number
  /** Crisis for marking — the member's signal or an inherited one. */
  markCrisis: CrisisSignal | null
}): { events: StreamEvent[]; cleanContent: string; reshaped: boolean } {
  const reshaped = opts.shaped?.action === 'reshaped'
  const cleanContent = reshaped && opts.shaped ? opts.shaped.text : opts.guard.text
  const safety = mark(
    opts.markCrisis,
    opts.guard.action,
    opts.guard.violations.map((v) => v.rule),
  )
  const events: StreamEvent[] = []
  if (opts.guard.action === 'replaced' || reshaped) {
    // The streamed text crossed a hard line (or a light turn came
    // back wrong-shaped) — swap the bubble with the exact final artifact.
    events.push({ type: 'replace', text: cleanContent, ...safety })
  } else {
    const rest = opts.visibleRaw.slice(opts.sent).trimEnd()
    if (rest) events.push({ type: 'delta', text: rest, ...safety })
    if (opts.guard.action === 'route_appended') {
      events.push({ type: 'delta', text: cleanContent.slice(opts.draft.length), ...safety })
    }
    // Progressive deltas may include transport whitespace or omit the
    // guard's final cleanup. The trusted reply is exactly what persists.
    events.push({ type: 'replace', text: cleanContent, ...safety })
  }
  return { events, cleanContent, reshaped }
}
