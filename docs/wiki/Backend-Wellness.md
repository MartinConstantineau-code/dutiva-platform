# Backend: Wellness

Santé uses server functions for features such as assistant processing, account deletion and the social feed. The reference below describes safeguards on those requests; it does not grant new consent or prove a provider is enabled. See [Santé](Wellness-App.md).

## More technical details

## Contents

- [Wellness's edge functions](#wellnesss-edge-functions)
- [Wellness personal erasure](#wellness-personal-erasure)
- [Wellness's social-feed contract](#wellnesss-social-feed-contract)

## Wellness's edge functions

Wellness's server-side inference, embedding, speech and search-provider
calls refuse redirects before a target can receive member text or audio,
a search query or a configured bearer key; the configured provider
authority must answer the request itself. Mira's OpenAI-compatible/Puter
completions and embeddings are read through a 1 MiB declared/streamed
transport ceiling before JSON parsing, and the same ceiling is counted
across streamed SSE bytes before accumulation. This is edge-memory headroom
for malformed, compromised or hostile provider data, not output policy.
Mira's search/fetch provider responses are likewise capped at 256 KiB
before parsing; only short excerpts enter the prompt. Ambient judge
completions and non-Bedrock embedding responses are also read through the
1 MiB model transport ceiling before parsing. APNs, FCM OAuth and FCM
send error metadata are capped at 64 KiB; over-ceiling metadata is absent
evidence, never dead-token evidence. Generated-speech provider audio is
capped at 8 MiB while streaming; a declared over-ceiling body fails before
streaming and a lying stream errors after the ceiling rather than continuing
unbounded. Member-supplied web-push endpoints are not contacted unless they
are public-shaped HTTPS hostnames at most 2,048 characters long, without
credentials, a non-default port, an IP literal, a single-label or obvious
internal host; DNS rebinding remains outside the edge runtime's boundary.
Web-push, APNs, FCM OAuth and FCM send calls stop waiting after 10 seconds;
a stalled provider is transient evidence, not proof that a token is dead.
Mira's Bedrock ConverseStream accumulator counts text and tool arguments
toward one 1 MiB decoded-output ceiling and fails closed beyond it.
SDK-managed event/frame decoding before the adapter can inspect it, and
InvokeModel embedding body buffering, remain separate boundaries.

Journal excerpts in Mira's consent-scoped context use the member-local day
captured when a page was written. A legacy row without that capture is
converted from its stored instant with the request/stored member IANA zone's
historical daylight-saving and date-line rules; it is not dated by the UTC
prefix. Travel before the capture contract cannot be reconstructed, so the
current zone is only the best available legacy interpretation. Lookback
windows subtract calendar days after the member's current day is known, not
fixed 24-hour intervals across a daylight-saving boundary.

`portal-account`, `portal-embed`, `community-submit` and
`community-review` read at most 64 KiB of request JSON. Their legitimate
bodies are operation/source ids, actions, short member or staff text and
small routing fields; community media bytes use storage, not these JSON
envelopes. Oversize input is 413 `request_too_large` before authentication
or database work. This is an edge-memory ceiling, not a product input-size
policy. `community-submit` and `community-review` keep their testable
handlers in `handler.ts`; each `index.ts` is only the thin `Deno.serve`
adapter.

## Wellness personal erasure

Wellness erasure is the authenticated `POST /functions/v1/portal-account`
call. Media bytes are outside Postgres, so the function first removes the
caller's deterministic `member/<uid>` prefix in `community-media` and stops
before touching the account when that fails. Migration
`20261214000100_atomic_member_erasure.sql` makes `erase_member` the whole
database boundary (with its 20261214000200 operation receipt): it locks the member and community tables, refuses any
unknown public table carrying `user_id` as a schema gap (the bot-account
identity column is the recorded exception), deletes member rows and product
sync metadata and the `auth.users` identity together, verifies the
member-keyed and community relationship rows are gone, and commits only a
minimal
`portal_erasure_cleanups` receipt naming the media prefix.

The post-commit pass sweeps the media prefix again, catching a concurrent
device upload admitted just before the database locks. A failure is
`delete_incomplete` with `accountDeleted: true`, never success; the
receipt remains and every secret-called `community-moderate` sweep retries
it. The receipt is likewise kept for the 48-hour post-delete access-token
window and deleted only after a final empty sweep once it closes; that
final sweep is also what marks the operation receipt `complete`.

## Wellness's social-feed contract

The Wellness project owns the community schema and `community-submit`; this
repo owns only the client contract. The feed-specific rules are:

- `for_you_pool(max_age, lim, p_before, p_before_id)` returns published top-level
  square-audience posts in public or joined spaces, plus followed members'
  square posts, newest first with an id tie-breaker and blocked pairs out.
  `p_before` pages older posts; with `p_before_id`, equal-timestamp rows
  strictly behind that id stay included. A legacy bare timestamp call keeps
  timestamp-only semantics. The device, never the server, ranks For you.
- `following_pool(max_age, lim, p_before, p_before_id)` returns top-level posts
  in posting order across the square, joined rooms and followed members,
  with id breaking equal publication timestamps. Followers-only posts enter
  only through a quiet follow. `p_before_id` carries the cursor through an
  equal-timestamp page boundary; a legacy bare timestamp call keeps
  timestamp-only semantics. One client tap asks for one cursor page;
  nothing loads itself.
- `community_set_block(handle, blocked)` resolves the public handle
  server-side, writes the caller's block and drops follows both ways. No
  member id or notification crosses to the blocked member.
- A milestone post is `kind = milestone` with the member-chosen
  `milestone_on` date. `community-submit` accepts it only as a top-level
  post with a valid date; the client marks the vault milestone shared only
  after acceptance.
- `create_handle` requires `adult: true` and writes the declaration with
  its time. Handles made before the gate are treated as `adult_required`;
  submitting the same handle again records the declaration, while every
  other community write fails closed until it is recorded.
- `note_request` accepts either `recipientId` (the post-anchored flow)
  or `recipientHandle` (profiles and shared check-ins). Handle resolution
  happens in the edge function, then the same tier, block, rate-limit and
  moderation pipeline applies.
