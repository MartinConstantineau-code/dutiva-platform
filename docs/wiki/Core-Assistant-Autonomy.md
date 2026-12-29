# Core assistant autonomy

You choose how much an assistant can do in each app. This is separate from [permission to read your information](Memory-and-AI.md). The underlying rules, not the AI model, enforce the choice and any organization limits.

| Choice | What it means |
|---|---|
| Off | No proactive assistant actions. |
| Suggest | The assistant can offer ideas. |
| Prepare | It can prepare eligible work for you to approve. |
| Act | Selected low-risk kinds can run automatically, within the permitted limits. |

In the core implementation, reading, organizing, reminders and drafting can be eligible for automatic action. Record changes, sending and money actions have a preparation ceiling; verdicts have a suggestion ceiling. These are maximum permissions, not a list of features available in every app. The separate Careers server auto-submit mechanism needs its own consent and evidence; it does not raise the shared core ceiling. Pausing stops unrequested runs, and an uncertain action outcome must not be hidden or automatically repeated. See the product-specific details below.

## More technical details

## Contents

- [The assistant's autonomy](#the-assistants-autonomy)

## The assistant's autonomy

[ADR-0047](../adr/0047-ai-speech-autonomy.md); `agent.rs`, feature
`agent`. The person chooses, per app (each product has its own vault),
how much its assistant may do. The core enforces it; no screen can run an
action the core would not.

| Method | What it does | Errors |
|---|---|---|
| `agent_settings()` | The level, whether the person has chosen (the first-use question is asked once), paused, the kinds allowed to act, the day's limit for each (25 unless set), and the kinds the organization lowers (`org_caps`). | — |
| `agent_set_level(level)` | `off`, `suggest` or `prepare`. Leaving `prepare` withdraws what is pending and has never been applied; a proposal whose application outcome is uncertain stays pending for explicit recovery. | `Rejected` (`unknown_level`) |
| `agent_set_paused(paused)` | Pausing stops runs and acting on its own; what is pending stays for the person. | — |
| `agent_set_act(kind, on)` / `agent_set_daily_max(max)` | Lets a kind run on its own (applied as soon as it is proposed, logged, undoable), and how many a day (at most 200). | `Rejected` (`unknown_kind`, `above_ceiling`, `org_ceiling`, `out_of_range`) |
| `agent_effective(kind)` | How far a kind may go now: the level, `act` where allowed, never above the kind's ceiling or the organization's, `suggest` at most while paused. | `Rejected` (`unknown_kind`) |
| `agent_run()` / `agent_ask()` | A run the person didn't ask for (only at `prepare`, not paused): expires what waited 7 days and was never applied, makes the proposals it finds, applies those whose kind may act within the day's limit. Asked ("Look now", at `suggest` or above): proposals only, nothing acts. A proposal declined, done or undone is never made again. | — |
| `agent_proposals()` / `agent_log(limit)` | What waits, oldest first; every decided proposal, newest first (`done` with `decided_by` `person` or `rule`, `declined`, `expired`, `withdrawn`, `undone`, `failed`), `undoable` while the change can still be taken back. | — |
| `agent_mute(id)` / `agent_unmute(action)` | "Fewer like this": declines the proposal and stops its kind (its action) on this device, even when asked; what else of it waits is withdrawn. `agent_settings().muted` lists each with the words of the one it was said on. Unmuting suggests that kind again; what was declined stays declined. | `Rejected` (`not_found`, `not_pending`) |
| `agent_set_weekly(day)` | The weekly look's day, 1 (Monday) to 7, or none: on that day the first run looks as "Look now" does (proposals only, origin `weekly`, at `suggest` too; not while paused or at `off`), then as usual; `weekly_last` and `weekly_found` say when and how many. | `Rejected` (`out_of_range`) |
| `agent_later(id, days)` | "Later": the pending proposal waits out of sight for `days` (3 when 0, at most 30), then comes back, with seven more days before it expires; it is not made again meanwhile and stays out of the log. A proposal whose application outcome is uncertain cannot be snoozed out of sight. | `Rejected` (`not_found`, `not_pending`, `execution_uncertain`, `out_of_range`) |
| `agent_approve(id)` / `agent_decline(id)` / `agent_undo(id)` | Approving applies it through the product's own rules, which check it again: a refusal is kept on the proposal (`failed`, with its code), never half done. Declining changes no domain record; where the product filed server authority for the proposal, the local refusal stands only after that authority is withdrawn or confirmed already withdrawn, so an uncertain execution is not hidden. Undo takes it back. | `Rejected` (`not_found`, `not_pending`, `not_done`, `cannot_undo`, `org_ceiling`); server-backed declines can also return the product's sign-in, network or server errors |

Each proposal also carries its `origin` (`look`, a look the person
didn't ask for; `asked`, "Look now"; `weekly`, the weekly look; `chat`,
offered in a conversation)
and `later_until` (store migration 34), for "Why this?" and "Later" on
the shared screens, which build "Why this?" from the proposal alone: how
it came, the day and how many records it was made from, why its kind
waits, and when it expires. Store migration 59 adds the durable
application-attempt marker: once approval starts, a nonterminal failure or
crash leaves the proposal pending and automatic expiry, withdrawal,
settlement-by-implication and Later must not hide it; explicit approval
retries exact recovery, and explicit decline must satisfy the product's
withdrawal boundary before it stands. A **grouped** proposal lists its `steps`
(each an action and its words, `AgentStep`), applied together by one
approval: HR's new person's first weeks (`hr.onboarding`, below) and
Press's follow-ups of one campaign (`press.follow_ups`).

Library's proposals, both `organize`: an exact copy (the same original
BLAKE3 hash, `shelf@2`) that holds nothing of its own (no tags, notes,
collection or place left off) is moved to Recently deleted, the one kept
being the one with the most of these, then the oldest; three or more items
by one author (case and spacing aside) with no collection of that name get
one.

HR's proposals (Ellis's, ADR-0047)
are all `record`, a task or a due date the whole team sees, so none ever
runs alone. They come from the active organization's records on the
device, and only for a member who may write tasks: a certification or
document expiring within 30 days (or already) gets a `renewal` task due
that day (high within 7 days); a policy marked `needs_review` or
`missing`, or last reviewed longer ago than the organization's
`policy_review_days`, a `policy` task due in 14 days; a person's latest
review whose next date is within 14 days, a `review` task; an unfinished
task past its due date, a new date 7 days on; and a person who starts
within 14 days (or started in the last 7), active, with no unfinished task
in their name, their first weeks as one grouped proposal
(`hr.onboarding`): their first day prepared (the day before), the
policies gone over (a week in), a 30-day check-in and, with a probation
end date, its review, each an `onboarding` task (a date already past
becomes today). Approving writes the steps whose title no unfinished task
has; undo cancels the ones still untouched. A task's title is written in
the organization's `default_language` (`EN`, `FR`, or both), and none is
proposed while an unfinished task of that title exists. Approving writes
it through `hr_save_task` (queued like any edit); undo cancels a task not
yet touched, never deletes it, and puts a moved date back while the task
still has the new one.

Asked ("Look now"), any kind is proposed, a `verdict` too: its ceiling is
a suggestion the person asked for, so a `verdict` never appears unasked. A
refusal by the product's own rules (`Rejected`, `InvalidHr`,
`InvalidSentinel`, `InvalidCareers`, `InvalidShelf`) is kept on the
proposal as `failed`; offline or a store failure leaves it pending.
Declining lets the product do its part: Sentinel dismisses its review
queue's item, Careers skips the package.

Sentinel's (Vigil's, `sentinel_book.rs`): a risk-accept lapsing within 14
days, accepted again for 90 with the same reason (`verdict`, an owner's or
admin's; undone by revoking it); an attestation lapsing within 14 days
with no later one, attested again (`record`; undone by removing it); a
finding `new` or `reopened`, never triaged, for 7 days, acknowledged
(`verdict`); and each pending item of the server's review queue, by what
accepting it changes (a risk-accept `verdict`, a memory `record`, the
rest `record`), accepted online or dismissed.

Invest's (Tally's, `trades.rs`): a check-up's questions due, a decision
due to look back on (both `remind`: done is opening it), a draft older
than seven days, cancelled (`money`), and, with the Charter in breach on
a position above its limit, a draft sale back to the limit from the
account holding the most, whole units but for crypto, in the holder's
last order's mode (`money`; undone by cancelling the draft while it
waits). Nothing places a trade: the draft waits for the holder's OK and
their broker.

Careers' (Claire's, `careers_more.rs`): each package the server's agent
prepared that waits, sent online by the candidate's approval or skipped
(`send`). Applying on their behalf (`auto_submit`) runs on the server
only with their recorded consent (above); giving and withdrawing it are
noted in the log (`agent_note`).

Wellness's (Mira's, `journal.rs`), each finished by the member in the app
(approving only opens it), nothing sent: on a Sunday with no letter kept
and a week holding something Mira may read, the Sunday letter (`draft`);
in a week with two low-battery days (the day's mode `low`, or energy 2 or
less), a low-battery version for each habit without one, once per habit
(`organize`); with the check-in reminder on and no check-in on four of
the last seven days it rang, a time that suits better (`remind`; the
reminder is read from the server, so skipped quietly offline).

Ops's (Helm's, `ops_work.rs`): the member's own task past due (or one
assigned to no one), moved seven days on (`record`; undone by putting the
date back while the task still has the new one); and, for a manager or
above, an approval someone else asked for that has waited seven days
(`remind`: done is opening it; the decision stays the member's). Press's
(Paige's, `press_desk.rs`): a pitch `sent` whose follow-up day has come
(`remind`; two or more of one campaign are one grouped reminder,
`press.follow_ups`), a campaign `active` or `paused` past its end, marked done
(`record`), and each pending item of the review queue (`record`; accepted
online or dismissed, as on its own screen). Nothing is sent or published.
A memory from the review queue waits for the person's explicit approval;
accepted on the server, its id stays in the proposal's undo record, and
undoing asks `press-ai` to forget that memory (online, RLS-checked as the
member's own).

**The assistant's own proposals in a conversation** wait in the same
queue: what Tally or Mira offered in a conversation kept on this device
(`chat.keep_memory`, `record`; `chat.watch`, `organize`), and each change the
Ellis proposed in a conversation that the member may make
(`hr.advisor_action`, `record`; not at `off`). Settled from either side:
kept or confirmed on its card, it is done here too; approved here, it is
kept in the conversation (a memory is kept by the core; a ticker to
watch opens the app's form) or run through `hr_run_action`; declined
here, it is dismissed there. A conversation's proposal no longer open is
withdrawn.

**The organization's ceiling** (HR, ADR-0047): an admin lowers a
kind for every member, `organizations.agent_ceiling` on the server
(`{"record": "off"}`; HR migration 0253), synced with the organization's
settings. The lowest of the person's level, the kind's own ceiling and
the organization's holds (`agent_effective`); a kind turned off is not
proposed, even when asked, what waits in it is withdrawn, and approving
one is refused (`org_ceiling`), as is letting a kind act that the
organization keeps below `act`. `agent_settings().org_caps` lists what it
lowers, for the settings screen to say so. Ops, Press and Sentinel carry the
same column in their backend migrations (`0007_organization_agent_ceiling` in
each backend tree).

| Method | What it does | Errors |
|---|---|---|
| `hr_agent_ceiling()` | The active organization's ceiling, as last synced: only the kinds it lowers, in kind order. None outside an organization. | — |
| `hr_set_agent_ceiling(caps)` | Replaces it (an admin's: `hr_writer` on the organization), queued with its settings; a level at or above the kind's own ceiling is dropped. What waits in a kind turned off is withdrawn at once. | `Rejected` (`unknown_kind`, `unknown_level`); `InvalidHr` (`no_organization`, `not_allowed`) |
| `ops_agent_ceiling()` / `press_agent_ceiling()` / `sentinel_agent_ceiling()` | The same for Helm, Paige and Vigil: the active organization's ceiling, as last synced. | — |
| `ops_set_agent_ceiling(caps)` / `press_set_agent_ceiling(caps)` / `sentinel_set_agent_ceiling(caps)` | The same for those products. An admin's change, patched to the organization row online; a level at or above the kind's own ceiling is dropped, and what waits in a kind turned off is withdrawn at once. | `Rejected` (`unknown_kind`, `unknown_level`); the product's `no_organization`, `not_allowed`/`admin_only` |
