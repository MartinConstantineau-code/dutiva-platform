import { describe, expect, it } from 'vitest'
import { validAgentActionPayload } from './agentActionPayload.ts'

const targetId = '22222222-2222-4222-8222-222222222222'

describe('write proposal payload grammar', () => {
  it('accepts exact declared payloads including internal target identity', () => {
    expect(validAgentActionPayload('tasks.create', { title: 'Synthetic task' })).toBe(true)
    expect(validAgentActionPayload('tasks.complete', { title: 'Synthetic task', targetId })).toBe(
      true,
    )
    expect(
      validAgentActionPayload('documents.send_for_signature', {
        title: 'Synthetic document',
        targetId,
        email: 'signer@example.test',
      }),
    ).toBe(true)
  })

  it('rejects altered shape, enum, date, target and oversize values', () => {
    expect(validAgentActionPayload('tasks.create', { title: 'x', extra: true })).toBe(false)
    expect(validAgentActionPayload('tasks.create', { title: 'x', priority: 'urgent' })).toBe(false)
    expect(validAgentActionPayload('tasks.create', { title: 'x', dueDate: '15/12/2026' })).toBe(
      false,
    )
    expect(validAgentActionPayload('tasks.complete', { title: 'x', targetId: 'task-1' })).toBe(
      false,
    )
    expect(validAgentActionPayload('tasks.create', { title: 'x'.repeat(201) })).toBe(false)
    expect(
      validAgentActionPayload('documents.send_for_signature', {
        title: 'x',
        targetId,
        email: 'not-an-email',
      }),
    ).toBe(false)
  })
})
