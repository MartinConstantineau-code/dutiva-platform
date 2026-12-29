# ADR-0002: Separate identities per product; memory crosses only when the member carries it [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0046](../../adr/0046-identity-privacy-security.md).
**Date:** 2026-11-10
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness, Dutiva Invest, Dutiva Web (the HR
product), and every later Dutiva app.
**Answers:** [ADR-0001](0001-native-platform.md), open question 1 and
action item 8.

## Current reading

Separate product identities and vaults remain binding; [ADR-0035](0035-sign-in-and-consolidation.md) is a proposal, not authorization to federate or consolidate. [ADR-0026](0026-careers-native-app.md) records the existing HR/Careers shared-account and project exception; its continued scope needs founder resolution. [ADR-0030](0030-shared-model-store.md) permits only pinned public model assets and their minimal manifest to cross device containers. No member data, credentials or session may enter that store. Member-carried memory still requires explicit confirmation; the Press autonomy exception in ADR-0034 does not authorize cross-product transfers.

The dated text below preserves the original rationale and decision history; explicitly superseded statements are not independent requirements.

## Context

ADR-0001 left two questions open: whether people should have one Dutiva
identity across products, and whether memory may cross from one
product's vault to another. It called this "the natural next step for
the ecosystem, and the riskiest for privacy", to be decided before any
cross-domain feature.

What exists today:

- **Three products, three identities.**
  - Invest (`invest.dutiva.ca`) and Wellness (`wellness.dutiva.ca`) each
    have their own Supabase project, with GoTrue email one-time codes,
    invite-only access, and owner-only RLS.
  - Dutiva Web (`dutiva.ca`), the HR product, is a third project.
  - Nothing is shared at runtime between the new products. Invest's
    architecture says so; Wellness says there is no shared Dutiva SSO
    "because the wellness record is too sensitive to share a session
    graph with the HR product".
  - **One exception, temporary:** the legacy Wellness portal still runs
    inside Dutiva Web (`dutiva.ca/wellness`, the `dutiva-web` repo) until
    members are cut over to the standalone Wellness. Decision 4 is what
    that cutover completes.
- **Wellness can be sponsored by an organization.** Access can come
  through an employer's email domain (`portal_invite_domains`). Its fact
  sheet promises that a sponsoring organization "never sees that
  member's individual check-ins, habits, or journal entries", and there
  is no read path for an employer, ever.
- **The data differs in kind.**
  - Wellness holds health-adjacent self-tracking: check-ins, a journal,
    what Mira was allowed to remember.
  - Invest holds financial records and investing preferences.
  - Dutiva Web holds employment data.
  - Under Quebec's Law 25 and PIPEDA, information like Wellness's is
    sensitive, and using information for a purpose other than the one
    it was collected for needs consent for that purpose.
- **The native apps are separate store apps.** Each is sandboxed by the
  operating system, with its own encrypted store and its own key in the
  platform's secure store. One `Core` per product per device
  (ADR-0001).
- **The memory record** ([spec](../../specs/memory-record.md)) carries
  `domain`. Its `imported` source and its consent column already allow
  for a memory that came from somewhere else.

Forces:

- **Trust is the product.** A Wellness member must be able to believe
  that nothing they log reaches their employer, or their investing app,
  unless they move it themselves.
- **Convenience pulls the other way.** One sign-in and a companion that
  knows both your goals and your money are attractive, and other
  ecosystems offer them.
- **Correlation is the harm, more than display.** Even without showing
  anything, a shared identity lets anyone with access to it learn who
  uses which product: that this employee uses a wellness app, or that
  this Wellness member also invests. That fact is itself sensitive.
- **One developer.** Every identity system added is run, audited and
  breach-assessed forever.

## Decision

1. **Each product keeps its own identity.** One account per product, in
   that product's Supabase project. There is no shared Dutiva account,
   no single sign-on between products, and no shared session.
2. **No server-side link between products, ever, by default.** No table,
   job, report, analytics event, log line or staff query joins one
   product's people with another's: not by user id, email, device id or
   any derived key. Each project's service keys reach only that project.
3. **Memory crosses only when the member carries it, one item at a
   time.** A member can send one memory (or one piece of text) from one
   Dutiva app to another through the operating system's share sheet.
   - **On send:** the sending app shows the exact text and names the
     destination.
   - **On receipt:** the receiving app shows what arrived and asks the
     member to keep it.
   - **Once kept:** it becomes a new memory in the receiving vault
     (`source = 'imported'`, confirmed by that act). Assistant consent is
     unset until the member allows it there.
   - **No back-link:** it carries no reference to the product, row or
     account it came from (`provenance = []`). It is a copy, not a link:
     editing or deleting one never touches the other.
4. **Wellness is never joined with Dutiva Web.** Not by single sign-on,
   not by shared memory, not by the share-sheet copy above: the HR
   product does not receive shared memories. An employer sponsoring
   Wellness gets no identity signal from it. The legacy portal inside
   Dutiva Web is the one place this does not yet hold; the cutover to
   standalone Wellness ends it, and the legacy portal's records are not
   carried into any other product on the way.
5. **The apps share no device container.** No shared keychain access
   group or app group between Dutiva apps, so one app's store, key or
   session is never readable by another.
6. **The same person may use the same email in two products.** That is
   their choice and it stays visible only inside each product. The
   separation is enforced by rule 2 and by access control, not by
   hiding email addresses from Dutiva itself. This ADR says so plainly
   instead of implying more.

## Options considered

### Option A: One Dutiva identity, shared memory by opt-in

One auth project for every product; each product trusts it. The memory
engine can read across vaults where the member opts in, per category.

| Dimension | Assessment |
|---|---|
| Complexity | High: a central identity service, migration of every existing account, per-category consent across products |
| Cost | A new always-on service, its security reviews, and a breach surface that covers every product at once |
| Privacy | Weakest: a single graph of who uses what, held by the company that also sells the HR product |
| Member value | Highest: one sign-in, an assistant that sees across domains |
| Legal | A privacy impact assessment for the whole graph; consent for every cross-purpose use |

**Pros:** convenience; the "ecosystem" story; one place to manage an
account.
**Cons:** creates the correlation it would then have to protect;
contradicts Wellness's stated reason for having no shared SSO; one
breach or one mistaken query exposes every product.

### Option B: Separate identities, nothing ever crosses

Today's model, frozen.

| Dimension | Assessment |
|---|---|
| Complexity | None added |
| Cost | None added |
| Privacy | Strongest |
| Member value | Lowest: a member who wants their goals in both apps types them twice |
| Legal | Simplest |

**Pros:** nothing to build or assess.
**Cons:** refuses a member's own wish to move their own information; the
ecosystem stays a set of strangers.

### Option C: Separate identities; the member carries single items (chosen)

Option B, plus decision 3: a member-initiated, per-item, visible copy
through the operating system's share sheet.

| Dimension | Assessment |
|---|---|
| Complexity | Low: a share action in the sender, a receive screen in the receiver, an `imported` memory |
| Cost | No new service |
| Privacy | Strong: no server ever learns that two accounts belong to one person; each copy is the member's own act, seen in full before it is sent and before it is kept |
| Member value | Moderate: moving a memory takes a few taps, not zero |
| Legal | Each copy is a disclosure the member makes themselves, for a purpose they choose, in the moment |

**Pros:** gives members the useful part of cross-domain memory (their own
facts, in another app) without creating a correlation graph; uses OS
mechanisms that are already private and audited; nothing to migrate.
**Cons:** no single sign-in; no assistant that reasons across domains;
copies drift apart when one is edited (by design).

### Option D: A federated Dutiva sign-in with pairwise identifiers (deferred)

A Dutiva identity provider (OIDC) that each product accepts, issuing a
different, unlinkable subject identifier per product. One sign-in for
the member; no product learns the person's identifier in another.

| Dimension | Assessment |
|---|---|
| Complexity | High: an identity provider, per-product federation, account linking for existing members |
| Cost | A new critical service; its availability gates every product's sign-in |
| Privacy | Moderate: products cannot correlate, but the provider itself holds the full graph |
| Member value | High for sign-in; nothing for memory on its own |
| Legal | A privacy impact assessment for the provider's graph |

**Pros:** the convenience of one sign-in, without handing products a
shared key.
**Cons:** the provider is exactly the graph that decision 2 forbids
elsewhere; it would have to sit outside the HR product's reach and be
audited as such.

## Trade-off analysis

- **Convenience vs correlation.** A and D buy one sign-in by creating a
  graph of who uses which product. For a company that also sells an HR
  product, that graph is the thing most worth not having. C keeps the
  convenience members most plausibly want (their own facts, where they
  need them) and drops the rest.
- **An assistant that knows everything vs one that knows its domain.**
  Cross-domain reasoning (Tally seeing Wellness check-ins) is the most
  valuable and the most dangerous capability on offer. Under C a member
  can still give Tally a specific fact by carrying it over; Tally never
  gets standing access to a health-adjacent record.
- **Copy vs link.** A link stays true when the original changes, but it
  is a standing connection between two vaults and two accounts. A copy
  goes stale, but it is fully the member's, in one vault, under that
  vault's rules: consent, review, expiry, deletion.
- **Build now vs later.** C is small and can wait until both native apps
  exist. A and D would have to be designed before more accounts exist,
  because migrating identities later is the expensive part. Choosing C
  now keeps D possible (below) without paying for it.

## Consequences

**Easier**

- Each product keeps a simple, single-project auth model and its own
  erasure: deleting your Wellness account touches nothing else, which
  also satisfies each store's in-app deletion rule per app.
- Privacy notices stay per product and true; nothing in one product's
  notice depends on another's.
- A breach of one project exposes one product.
- The memory record needs nothing new: `imported`, an empty
  `provenance`, and an unset consent already describe a carried copy.

**Harder**

- A person using two products signs in twice and manages two accounts.
- "Dutiva knows me" is not a promise any product can make; an
  assistant's reach stops at its own vault.
- Every new feature that wants another product's data has to pass this
  ADR, or replace it with a new one.

**To revisit**

- **One sign-in, if members ask for it in numbers:** Option D, under the
  conditions below.
- **A second carried type:** for example a goal or a habit, not only a
  memory. Same rules: one item, seen in full, kept by the member.

### What would have to be true to move to Option D

1. Pairwise identifiers: no two products ever see the same subject id.
2. The provider runs outside Dutiva Web's infrastructure, data and staff
   access, and Wellness accounts can never be federated with Dutiva
   Web.
3. A privacy impact assessment of the provider, with legal review, done
   and published in each product's notice before launch.
4. Linking stays optional per product: a member can keep a product's
   account unlinked forever.
5. A new ADR that supersedes decisions 1 and 2 of this one.

## Rules for code (binding until superseded)

- No cross-project query, foreign data wrapper, replication or shared
  service key between product projects.
- No analytics or telemetry event carries an identifier that is stable
  across products (no shared device id, advertising id or email hash).
- No shared keychain access group, app group or shared container
  between Dutiva apps.
- Only a confirmed memory can be sent; an unconfirmed draft has no share
  action, and neither has a memory kept on this device only.
- A carried memory is created only by the receiving app's own
  confirmation screen. It is `source = 'imported'`, `provenance = []`,
  `assistant_consent_at = null`, in the receiving domain.
- No screen marks a kept memory as carried: no origin line or badge.
- Dutiva Web never registers as a receiver for carried items, and never
  will (answered question 3).
- Each product's erasure deletes only that product's account and data.

## Action items

1. [ ] Copy the rules above into `AGENTS.md` in each product repo. Done
       for this repo, Invest and Wellness (2026-11-10); Dutiva Web to
       follow.
2. [x] When both native apps exist: the share action (a memory, as plain
       text) and the receive screen, in `dutiva_l10n`'s words in both
       languages, with widget tests that the receive screen shows the
       full text and keeps nothing until confirmed. Done 2026-11-11 in
       Invest and Wellness ([Carrying memories](../../wiki/Carrying-Memories.md)):
       the core's `carry_text` and `keep_carried`, `packages/dutiva_carry`,
       `CarryText`. Receiving works on Android; iOS needs a share
       extension.
3. [x] Allow the carried copy in the memory record spec (invariant 8,
       2026-11-10).
4. [x] Test the carried copy in the core's memory engine: confirmed,
       no assistant consent, out of the assistant's context, and sent to
       the server as `imported` with an empty provenance
       (`a_carried_copy_arrives_with_no_assistant_consent`, 2026-11-10).
5. [ ] Each product's privacy notice: say plainly that accounts are
       separate per product and that nothing moves between them unless
       the member sends it. Drafted in both languages for both products, with
       what each sentence rests on and the questions for legal review:
       [docs/drafts/privacy-separate-accounts.md](../../drafts/privacy-separate-accounts.md)
       (2026-11-11); publishing waits on item 6.
6. [ ] Legal review of decision 6 (the same email in two products) and of
       the carried copy against Law 25's rules for sensitive
       information. This record is not legal advice.
7. [ ] Wellness cutover: retire the legacy portal inside Dutiva Web
       (`dutiva.ca/wellness`), after which decision 4 holds everywhere.

## Answered questions

Decided 2026-11-10 by the founder.

1. **Does a carried memory say where it came from?** No. Once kept, it
   looks like any other memory the member kept: no "copied from" line,
   no badge, nothing stored to mark it. `source = 'imported'` stays in
   the record for the engine's rules, but no screen turns it into an
   origin. (The share sheet also takes text from any app, so the
   receiver could not truthfully name a source anyway.)
2. **Which memories can be sent?** Only confirmed ones, in every product:
   what the member wrote, and what an assistant (Mira, Tally) proposed
   once the member confirmed it. A draft the member has not confirmed
   cannot be sent.
3. **Can Dutiva Web ever receive a carried item?** Never. Decision 4
   stays absolute: an employee who wants to tell HR something writes it
   in Dutiva Web itself, so nothing from Wellness travels toward an
   employer, even by the member's own hand.
4. **Can a memory kept on this device only be sent?** No (2026-11-11,
   in building the share action; the founder may revisit). The member
   was told it never leaves the device, and the share sheet can send it
   anywhere. To carry it, they first move it off "this device only".

## Amended 2026-11-27: the direction is one opt-in Dutiva sign-in

The founder set the long-term direction: the apps become one ecosystem,
and a person will be able to use a single, opt-in Dutiva sign-in to enter
every app. Option D is now the target, not a deferred maybe.

What this changes today: nothing in the code. Each app still keeps its
own account and its own data, and the rules for code above stay binding.
The single sign-in is built only once a new ADR supersedes decisions 1
and 2, and that ADR meets the five conditions in "What would have to be
true to move to Option D", or says plainly which one it replaces and why.

What stays fixed in the direction itself:

- **Opt-in, per app.** A person can keep any app's account unlinked
  forever, and the app works the same either way (condition 4).
- **Each app's data stays its own.** One sign-in opens the apps; it
  does not pool what they hold. Anything that crosses between apps is a
  separate decision, the person's to make, under this ADR's rules.

Open, for the superseding ADR:

1. **Is HR inside the single sign-in?** Condition 2 keeps Wellness from
   ever being federated with the HR product, because HR is the employer's
   tool. "Every app" and condition 2 can't both hold as written.
2. **Where the provider runs,** and who at Dutiva can reach its graph of
   who uses which app.
3. **The privacy impact assessment and notices** (condition 3), before
   anything ships.
4. **Account linking** for people who already have separate accounts.

