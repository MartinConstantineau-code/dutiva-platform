import { assertEquals } from 'jsr:@std/assert'
import { verdictTopics } from './judge.ts'

const KEYS = ['sleep', 'grief', 'work']

Deno.test('verdictTopics keeps known keys in order, at most three', () => {
  assertEquals(verdictTopics(['sleep', 'work'], KEYS), ['sleep', 'work'])
  assertEquals(verdictTopics(['sleep', 'grief', 'work', 'sleep'], KEYS), ['sleep', 'grief', 'work'])
})

Deno.test('verdictTopics drops invented keys, numbers and junk', () => {
  assertEquals(verdictTopics(['sleep', 'suicide', 'work'], KEYS), ['sleep', 'work'])
  assertEquals(verdictTopics(['Sleep', 'SLEEP'], KEYS), [])
  assertEquals(verdictTopics('sleep', KEYS), [])
  assertEquals(verdictTopics(null, KEYS), [])
  assertEquals(verdictTopics([1, 2], KEYS), [])
})

Deno.test('verdictTopics with no configured list is always empty', () => {
  assertEquals(verdictTopics(['sleep'], []), [])
})
