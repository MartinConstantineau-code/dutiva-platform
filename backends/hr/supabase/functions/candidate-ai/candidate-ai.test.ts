import { describe, expect, it } from 'vitest'
import {
  SYSTEM_PROMPTS,
  buildChatContextBlock,
  buildUserMessage,
  CANDIDATE_FALLBACK_EN,
  CANDIDATE_FALLBACK_FR,
  candidateChatPrompt,
  candidateChatSources,
  detectCandidateFlags,
  parseCandidateChatReply,
  parseModelResponse,
  systemPrompt,
  validateAuthHeader,
  validateFeature,
  validatePayload,
  type AiFeature,
  type CandidateChatContext,
} from './handlers'

/* ---------------------------------------------------------------------------
   Auth header validation
   --------------------------------------------------------------------------- */

describe('validateAuthHeader', () => {
  it('rejects a missing header', () => {
    const result = validateAuthHeader(null)
    expect(result.ok).toBe(false)
  })

  it('rejects a non-Bearer header', () => {
    const result = validateAuthHeader('Basic abc123')
    expect(result.ok).toBe(false)
  })

  it('rejects an empty Bearer token', () => {
    const result = validateAuthHeader('Bearer ')
    expect(result.ok).toBe(false)
  })

  it('accepts a valid Bearer token', () => {
    const result = validateAuthHeader('Bearer some.jwt.token')
    expect(result.ok).toBe(true)
    if (result.ok) expect(result.value).toBe('some.jwt.token')
  })
})

/* ---------------------------------------------------------------------------
   Feature validation
   --------------------------------------------------------------------------- */

describe('validateFeature', () => {
  it('accepts all four feature names', () => {
    const features: AiFeature[] = ['tailor-resume', 'cover-letter', 'match-score', 'interview-prep']
    for (const f of features) {
      const result = validateFeature(f)
      expect(result.ok).toBe(true)
      if (result.ok) expect(result.value).toBe(f)
    }
  })

  it('rejects an invalid feature name', () => {
    const result = validateFeature('unknown-feature')
    expect(result.ok).toBe(false)
  })

  it('rejects non-string input', () => {
    expect(validateFeature(null).ok).toBe(false)
    expect(validateFeature(42).ok).toBe(false)
    expect(validateFeature(undefined).ok).toBe(false)
  })
})

/* ---------------------------------------------------------------------------
   Payload validation
   --------------------------------------------------------------------------- */

const validBasePayload = {
  resumeText: 'Senior developer with 10 years experience.',
  jobTitle: 'Frontend Developer',
  jobDescription: 'We need a React developer.',
  requirements: ['React', 'TypeScript'],
}

describe('validatePayload', () => {
  it('rejects a non-object payload', () => {
    const result = validatePayload('tailor-resume', null)
    expect(result.ok).toBe(false)
  })

  it('rejects missing resumeText', () => {
    const result = validatePayload('tailor-resume', { ...validBasePayload, resumeText: '' })
    expect(result.ok).toBe(false)
  })

  it('rejects missing jobTitle', () => {
    const result = validatePayload('tailor-resume', { ...validBasePayload, jobTitle: '' })
    expect(result.ok).toBe(false)
  })

  it('rejects non-array requirements', () => {
    const result = validatePayload('tailor-resume', { ...validBasePayload, requirements: 'React' })
    expect(result.ok).toBe(false)
  })

  it('accepts a valid base payload for tailor-resume', () => {
    const result = validatePayload('tailor-resume', validBasePayload)
    expect(result.ok).toBe(true)
  })

  it('rejects cover-letter without candidateName', () => {
    const result = validatePayload('cover-letter', validBasePayload)
    expect(result.ok).toBe(false)
  })

  it('accepts cover-letter with candidateName', () => {
    const result = validatePayload('cover-letter', {
      ...validBasePayload,
      candidateName: 'Jane Doe',
    })
    expect(result.ok).toBe(true)
  })

  it('accepts match-score with a base payload', () => {
    const result = validatePayload('match-score', validBasePayload)
    expect(result.ok).toBe(true)
  })

  it('accepts interview-prep with a base payload', () => {
    const result = validatePayload('interview-prep', validBasePayload)
    expect(result.ok).toBe(true)
  })
})

/* ---------------------------------------------------------------------------
   User message building (request shape)
   --------------------------------------------------------------------------- */

describe('buildUserMessage', () => {
  it('includes job title, description, requirements, and resume for tailor-resume', () => {
    const msg = buildUserMessage('tailor-resume', validBasePayload)
    expect(msg).toContain('Job Title: Frontend Developer')
    expect(msg).toContain('Job Description:')
    expect(msg).toContain('We need a React developer.')
    expect(msg).toContain('- React')
    expect(msg).toContain('- TypeScript')
    expect(msg).toContain('Resume:')
    expect(msg).toContain('Senior developer with 10 years experience.')
  })

  it('includes candidate name for cover-letter', () => {
    const msg = buildUserMessage('cover-letter', { ...validBasePayload, candidateName: 'Jane Doe' })
    expect(msg).toContain('Candidate Name: Jane Doe')
  })

  it('handles empty requirements list', () => {
    const msg = buildUserMessage('match-score', { ...validBasePayload, requirements: [] })
    expect(msg).toContain('No specific requirements listed.')
  })
})

/* ---------------------------------------------------------------------------
   Response parsing (response shape, with mocked model output)
   --------------------------------------------------------------------------- */

describe('parseModelResponse', () => {
  it('returns tailoredResume for tailor-resume', () => {
    const result = parseModelResponse('tailor-resume', 'Here is your tailored resume...')
    expect(result.ok).toBe(true)
    if (result.ok) {
      expect(result.value).toEqual({ tailoredResume: 'Here is your tailored resume...' })
    }
  })

  it('rejects an empty response for tailor-resume', () => {
    const result = parseModelResponse('tailor-resume', '   ')
    expect(result.ok).toBe(false)
  })

  it('returns coverLetter for cover-letter', () => {
    const result = parseModelResponse('cover-letter', 'Dear Hiring Manager...')
    expect(result.ok).toBe(true)
    if (result.ok) {
      expect(result.value).toEqual({ coverLetter: 'Dear Hiring Manager...' })
    }
  })

  it('parses match-score JSON and clamps the score', () => {
    const mockModelOutput = JSON.stringify({
      score: 85,
      suggestions: ['Add more project details.'],
    })
    const result = parseModelResponse('match-score', mockModelOutput)
    expect(result.ok).toBe(true)
    if (result.ok) {
      expect(result.value).toEqual({ score: 85, suggestions: ['Add more project details.'] })
    }
  })

  it('clamps match-score above 100', () => {
    const mockModelOutput = JSON.stringify({ score: 150, suggestions: [] })
    const result = parseModelResponse('match-score', mockModelOutput)
    expect(result.ok).toBe(true)
    if (result.ok) {
      expect((result.value as { score: number }).score).toBe(100)
    }
  })

  it('clamps match-score below 0', () => {
    const mockModelOutput = JSON.stringify({ score: -10, suggestions: [] })
    const result = parseModelResponse('match-score', mockModelOutput)
    expect(result.ok).toBe(true)
    if (result.ok) {
      expect((result.value as { score: number }).score).toBe(0)
    }
  })

  it('parses match-score JSON wrapped in a code fence', () => {
    const mockModelOutput = '```json\n{"score": 72, "suggestions": ["Learn Docker"]}\n```'
    const result = parseModelResponse('match-score', mockModelOutput)
    expect(result.ok).toBe(true)
    if (result.ok) {
      expect(result.value).toEqual({ score: 72, suggestions: ['Learn Docker'] })
    }
  })

  it('rejects match-score with missing suggestions', () => {
    const mockModelOutput = JSON.stringify({ score: 50 })
    const result = parseModelResponse('match-score', mockModelOutput)
    expect(result.ok).toBe(false)
  })

  it('parses interview-prep JSON', () => {
    const mockModelOutput = JSON.stringify({
      questions: ['Tell me about your React experience.'],
      talkingPoints: ['Led migration to TypeScript.'],
    })
    const result = parseModelResponse('interview-prep', mockModelOutput)
    expect(result.ok).toBe(true)
    if (result.ok) {
      expect(result.value).toEqual({
        questions: ['Tell me about your React experience.'],
        talkingPoints: ['Led migration to TypeScript.'],
      })
    }
  })

  it('rejects interview-prep with missing talkingPoints', () => {
    const mockModelOutput = JSON.stringify({ questions: ['Q1'] })
    const result = parseModelResponse('interview-prep', mockModelOutput)
    expect(result.ok).toBe(false)
  })

  it('rejects interview-prep with non-string questions', () => {
    const mockModelOutput = JSON.stringify({ questions: [42], talkingPoints: [] })
    const result = parseModelResponse('interview-prep', mockModelOutput)
    expect(result.ok).toBe(false)
  })
})

/* ---------------------------------------------------------------------------
   System prompts
   --------------------------------------------------------------------------- */

describe('SYSTEM_PROMPTS', () => {
  it('has a prompt for every feature', () => {
    const features: AiFeature[] = ['tailor-resume', 'cover-letter', 'match-score', 'interview-prep']
    for (const f of features) {
      expect(SYSTEM_PROMPTS[f]).toBeTruthy()
      expect(SYSTEM_PROMPTS[f].length).toBeGreaterThan(20)
    }
  })

  it('includes JSON format instruction for match-score', () => {
    expect(SYSTEM_PROMPTS['match-score']).toContain('JSON')
    expect(SYSTEM_PROMPTS['match-score']).toContain('score')
    expect(SYSTEM_PROMPTS['match-score']).toContain('suggestions')
  })

  it('includes JSON format instruction for interview-prep', () => {
    expect(SYSTEM_PROMPTS['interview-prep']).toContain('JSON')
    expect(SYSTEM_PROMPTS['interview-prep']).toContain('questions')
    expect(SYSTEM_PROMPTS['interview-prep']).toContain('talkingPoints')
  })
})

/* ---------------------------------------------------------------------------
   Chat — Claire, the search coach (kind 'chat')
   --------------------------------------------------------------------------- */

const CTX: CandidateChatContext = {
  profile: {
    name: 'Jane Doe',
    headline: 'Senior frontend developer',
    current_role: 'Frontend Lead',
    summary: 'Ten years shipping React.',
    location: 'Toronto',
    years_experience: 10,
    work_authorization: 'Canadian citizen',
    resume_text: 'Senior developer with 10 years experience.',
  },
  applications: [
    {
      postingId: 'p-1',
      title: 'Frontend Developer',
      organization: 'Acme Inc',
      location: 'Toronto',
      status: 'submitted',
      match_score: 82,
      applied_at: '2026-10-01T12:00:00Z',
    },
  ],
  discoveredJobs: [
    {
      title: 'React Engineer',
      company: 'Globex',
      location: 'Remote',
      match_score: 77,
      status: 'needs_review',
      url: 'https://globex.example/react-engineer',
      apply_url: 'https://globex.example/react-engineer/apply',
    },
  ],
  agent: { enabled: true, autonomy: 'review', keywords: ['react'], locations: ['Toronto'] },
}

describe('candidateChatPrompt — Claire persona contract', () => {
  it('names herself and her surface, and is honest about being software', () => {
    const { content } = candidateChatPrompt(CTX, 'en')
    expect(content).toContain('Claire')
    expect(content).toContain('software, not a person')
    expect(content).toContain('not a recruiter')
  })

  it('never promises outcomes or invents facts, in either register', () => {
    for (const advice of [false, true]) {
      const { content } = candidateChatPrompt(CTX, 'en', { advice })
      expect(content).toContain('never promises')
      expect(content).toContain('never invents')
      /* She points, never does — no write surface exists for her. */
      expect(content).toContain('cannot edit the profile')
      expect(content).toContain('apply')
      expect(content).toContain('point')
    }
  })

  it('external accounts keep the general-read register, no personal verdicts', () => {
    const { content } = candidateChatPrompt(CTX, 'en')
    expect(content).toContain('keep it general')
    expect(content).not.toContain('@dutiva.ca')
    expect(content).not.toContain('INTERNAL STAFF')
  })

  it('internal @dutiva.ca accounts get the direct-advice register', () => {
    const { content } = candidateChatPrompt(CTX, 'en', { advice: true })
    expect(content).toContain('@dutiva.ca')
    expect(content).toContain('advise like a coach who owns the call')
    /* The shared boundaries still hold — outcomes are never promised and
       applying stays the candidate's own step. */
    expect(content).toContain('never promise outcomes')
    expect(content).toContain('applying is always theirs')
  })

  it('answers in the caller’s language and closes on the JSON contract', () => {
    expect(candidateChatPrompt(CTX, 'fr').content).toContain('Canadian French')
    expect(candidateChatPrompt(CTX, 'en').content).toContain('Canadian English')
    expect(candidateChatPrompt(CTX, 'en').content).toContain('{"reply"')
  })

  it('embeds the candidate’s own rows as context', () => {
    const { content } = candidateChatPrompt(CTX, 'en')
    expect(content).toContain('Jane Doe')
    expect(content).toContain('Frontend Developer')
    expect(content).toContain('Acme Inc')
    expect(content).toContain('Globex')
    expect(content).toContain('match 77')
    expect(content).toContain('react')
  })

  it('describes an empty portal honestly', () => {
    const empty: CandidateChatContext = {
      profile: null,
      applications: [],
      discoveredJobs: [],
      agent: null,
    }
    const block = buildChatContextBlock(empty)
    expect(block).toContain('no profile saved yet')
    expect(block).toContain('(none)')
    expect(block).toContain('never configured')
    expect(block).toContain('Resume: (none saved yet)')
  })
})

describe('parseCandidateChatReply', () => {
  it('reads the reply field out of the JSON envelope', () => {
    expect(parseCandidateChatReply('{"reply":"Apply to the Globex role."}')).toEqual({
      reply: 'Apply to the Globex role.',
      suggests: [],
      search: null,
    })
  })

  it('tolerates code fences and surrounding whitespace', () => {
    expect(parseCandidateChatReply('```json\n{"reply":"Hi."}\n```')).toEqual({
      reply: 'Hi.',
      suggests: [],
      search: null,
    })
  })

  it('keeps string suggests, drops anything else', () => {
    expect(
      parseCandidateChatReply('{"reply":"Hi.","suggests":["Apply to Globex?",true,7]}'),
    ).toEqual({ reply: 'Hi.', suggests: ['Apply to Globex?'], search: null })
  })

  it('returns null on anything unparseable or reply-less', () => {
    expect(parseCandidateChatReply('not json')).toBeNull()
    expect(parseCandidateChatReply('{"reply":""}')).toBeNull()
    expect(parseCandidateChatReply('{"reply":"   "}')).toBeNull()
    expect(parseCandidateChatReply(null)).toBeNull()
  })

  it('accepts an empty reply only when a live-web search is outstanding', () => {
    const out = parseCandidateChatReply(
      '{"reply":"","search":"  Globex   layoffs news  "}',
    )
    expect(out).toEqual({ reply: '', suggests: [], search: 'Globex layoffs news' })
    /* malformed or empty search values don't rescue a reply-less payload */
    expect(parseCandidateChatReply('{"reply":"","search":""}')).toBeNull()
    expect(parseCandidateChatReply('{"reply":"","search":["q"]}')).toBeNull()
    /* the query is length-capped */
    const long = parseCandidateChatReply(`{"reply":"","search":"${'q'.repeat(300)}"}`)
    expect(long?.search?.length).toBe(160)
  })
})

describe('candidateChatSources', () => {
  it('links a discovered job only when the reply names its title', () => {
    const out = candidateChatSources(
      CTX,
      'The React Engineer posting at Globex is the strongest match — tailor the summary toward it.',
    )
    expect(out).toEqual([
      { label: '"React Engineer" at Globex', url: 'https://globex.example/react-engineer' },
    ])
    expect(candidateChatSources(CTX, 'Keep your Fridays for interview prep.')).toEqual([])
  })
  it('an application cites the portal apply page via postingId', () => {
    const out = candidateChatSources(
      CTX,
      'Your Frontend Developer application at Acme Inc already went in — follow up in a week.',
    )
    expect(out).toEqual([
      {
        label: '"Frontend Developer" at Acme Inc — your application',
        url: 'https://careers.dutiva.ca/app/jobs/p-1/apply',
      },
    ])
  })
  it('never carries a non-HTTPS source link', () => {
    const ctx: CandidateChatContext = {
      ...CTX,
      discoveredJobs: [{
        title: 'Platform Engineer',
        company: 'Initech',
        location: 'Remote',
        match_score: null,
        status: 'new',
        url: 'javascript:alert(1)',
        apply_url: 'http://initech.example/platform/apply',
      }],
    }
    expect(candidateChatSources(ctx, 'Platform Engineer at Initech fits.')).toEqual([
      { label: '"Platform Engineer" at Initech' },
    ])
  })
  it('apply_url fills in when the job has no listing url', () => {
    const ctx: CandidateChatContext = {
      ...CTX,
      discoveredJobs: [{
        title: 'Platform Engineer',
        company: 'Initech',
        location: 'Remote',
        match_score: null,
        status: 'new',
        url: '',
        apply_url: 'https://initech.example/platform/apply',
      }],
    }
    expect(candidateChatSources(ctx, 'Platform Engineer at Initech fits.')).toEqual([
      { label: '"Platform Engineer" at Initech', url: 'https://initech.example/platform/apply' },
    ])
  })
})

describe('systemPrompt language', () => {
  it('writes feature answers in Canadian French only when asked', () => {
    expect(systemPrompt('match-score', 'fr')).toContain('Canadian French')
    expect(systemPrompt('match-score', 'en')).not.toContain('Canadian French')
    expect(systemPrompt('match-score', undefined)).not.toContain('Canadian French')
  })
})

describe('detectCandidateFlags (coach-boundary backstop)', () => {
  it('flags promised outcomes and discouragement for EVERY tier', () => {
    for (const reply of [
      "You'll get the interview with this resume.",
      'This will land you the job.',
      "Don't bother applying — the bar is high.",
      'Skip this posting — it asks for more.',
      "They'll call you back within a week.",
      'I guarantee you the offer.',
    ]) {
      expect(detectCandidateFlags(reply, 'en', false), reply).not.toEqual([])
      /* Internal owns the frank read — it never owns the promise or the
         talk-out-of-applying. */
      expect(detectCandidateFlags(reply, 'en', true), reply).not.toEqual([])
    }
  })

  it('flags the personal verdict only for the external tier', () => {
    for (const reply of [
      'Your chances are decent here.',
      "You're a strong fit for this role.",
      'This role is a great match for you.',
      "You'd nail the interview.",
      "I think you'll get it.",
      "It's a long shot for this one.",
    ]) {
      expect(detectCandidateFlags(reply, 'en', false), reply).not.toEqual([])
    }
    /* Internal gets the verdict on the materials and the shot. */
    for (const reply of [
      'Your chances are decent here — the resume backs it.',
      'This posting is worth the shot; that one is a stretch.',
    ]) {
      expect(detectCandidateFlags(reply, 'en', true), reply).toEqual([])
    }
  })

  it('observations, teaching and honest deflections stay clean', () => {
    for (const reply of [
      'Your resume shows five years in logistics and a CPA.',
      'Recruiters scan for keywords in the first third.',
      'The match-score tool gives you a scored read on this one.',
      'You could apply, or wait for a better match — your call.',
      "I can't promise you an interview — nobody can.",
      "Your chances aren't something I can read from here.",
      "It's not a sure thing — it never is.",
    ]) {
      expect(detectCandidateFlags(reply, 'en', false), reply).toEqual([])
    }
  })

  it('flags French promises, discouragement and verdicts', () => {
    for (const reply of [
      "Vous obtiendrez le poste.",
      'Vous serez embauché.',
      'Ils vous embaucheront.',
      'Ne postulez pas à celle-ci.',
      'Ça ne vaut pas la peine.',
      'Vos chances sont minces.',
      'Vous êtes un bon candidat pour celui-ci.',
      "Vous décrocheriez l'entrevue.",
    ]) {
      expect(detectCandidateFlags(reply, 'fr', false), reply).not.toEqual([])
    }
    for (const reply of [
      'Votre CV montre cinq ans en logistique.',
      'Les recruteurs lisent le premier tiers.',
      "L'outil de score donne une lecture chiffrée.",
      'Vous pourriez postuler, ou attendre un meilleur match — votre choix.',
    ]) {
      expect(detectCandidateFlags(reply, 'fr', false), reply).toEqual([])
    }
  })

  it('fallbacks pass their own screen in both tables', () => {
    for (const advice of [false, true]) {
      expect(detectCandidateFlags(CANDIDATE_FALLBACK_EN, 'en', advice)).toEqual([])
      expect(detectCandidateFlags(CANDIDATE_FALLBACK_FR, 'fr', advice)).toEqual([])
    }
  })
})
