# Core product rules: Wellness

Santé applies rules to check-ins, habits, journaling, community and Mira. A person’s choices about what Mira can read are part of those rules. See [Santé](Wellness-App.md).

## More technical details

## Contents

- [Check-ins](#check-ins)
- [The field guide](#the-field-guide)
- [Practices](#practices)
- [Habits and your days](#habits-and-your-days)
- [The journal, the letter and Your record](#the-journal-the-letter-and-your-record)
- [Your data](#your-data)
- [Gentle checks](#gentle-checks)
- [The community](#the-community)
- [Mira](#mira)
- [Mira's voice](#miras-voice)

## Check-ins

`checkin.rs` keeps Wellness's daily check-in: how the member is
arriving, in their own words. The server's table is `portal_checkins`
in Wellness's project, one row per member per day.

- **The day is the member's own**, as the device's local calendar reads
  it (`YYYY-MM-DD`). The web decides the day the same way. The app
  passes it; the core checks it is a real date.
- **What a check-in holds:** mood, energy and sensory load, each 1 to 5
  and optional (the app shows words, never the number), a note,
  trimmed, where an empty note is no note, and who may read it —
  "Mira may read" or "Just me" (`mira_reads`), the member's per-entry
  choice, the same two states as a journal page or a record item.
  Something must be said: a mood, an energy, a sensory load, a note,
  or a day mode already picked for the day.
- **Saving replaces** mood, energy, sensory load, note and who may read
  it, as the web's Save does, so clearing a scale clears it on the
  server too. The day's mode has its own synchronization queue and is
  never touched.
- **Visibility governs Mira's access, not storage.** The note still
  syncs to `portal_checkins` either way; "Just me" means Mira sees none
  of that check-in — no reflection is requested for it, its embedding
  is withdrawn, and the server must keep the row out of her contexts
  (the Sunday letter included). "Mira may read" is the default, and
  what rows written before the choice read as.
- **Queued by revision.** Each save bumps the day's `revision` and
  carries a durable operation UUID; the sync sends the latest and records
  the revision the server confirmed. A save made while one is in flight
  stays queued, so the member's last words always reach the server, and
  a retried lost response cannot overwrite them.
- **A refusal** keeps the day on the device with the server's content
  code (`refused`) or independent day-mode code (`mode_refused`) and
  stops resending that version; saving again retries. Both codes are
  transport state, never member-facing copy.
- **The pull** takes the server's 84 newest days (twelve weeks, what the
  mood chart reads). A day the device holds
  (queued or refused) keeps the member's words and takes only the
  server's day mode; any other day is replaced, and days the server no
  longer has are removed.

## The field guide

`guide.rs` keeps Wellness's field guide: the member's own notes on how
they work (Wellness `docs/FIELD_GUIDE.md`). The server's tables are
`portal_guide_lines` and `portal_guide_sections`.

- **Nine sections, fixed order,** each with its kinds of line
  (`section_kinds`, the default first): s1 note and reason, s2 reason,
  s3 and s5 sign and move, s4 move and note, s6 move, note and letter,
  s7 to s9 note. Both bindings expose `guide_section_kinds`, so apps
  offer only what the core accepts.
- **A line** is the member's words, trimmed, at most 4,000 characters.
  Only day-modes lines (s4) carry a mode, steady unless picked.
- **The hard-day card (s6)** is the member's alone: it can never be
  shared with Mira, and she never writes a line there.
- **Removing archives** a line, as the web does. New words re-affirm it;
  a line not affirmed for 120 days asks "Still true?".
- **Nothing is ever complete, due or missed.** There is no progress.
- **Links:** a line may point at one thing, a pause, an exercise, a
  path, a read, a habit or a record item: both a kind and a reference,
  or neither (half a link from the server reads as none). The app opens
  each one: a record item opens Your record at it.
- **Sign pairs:** in s5 a move may answer one sign. A pair to a sign that
  was removed reads as unpaired; the server sets it to null when the sign
  goes.
- **FG5** (`guide::suggest_link`, both bindings: `guide_suggest_link`):
  while a move is written, a habit whose name it names (three letters or
  more), else an exercise whose title it names (four or more), accents
  folded, else a pause it names ("breathe", "ground", "soften", in
  English or French), as the web.
- **Sync:** lines and section switches are queued by revision, like
  check-ins. Each waiting revision carries a durable operation UUID, so a
  retry after a lost response cannot apply an old line or consent revision
  over a later admission. A refusal is kept. The pull takes every live
  line, with its link and pair, and every switch; what the device holds
  stays.
- **The day's mode** (`set_day_mode`, in `checkin.rs`) goes out on its
  own queue (`mode_revision`): only `day` and `day_mode`, never the day's
  words, as the web's `setDayMode`. A mode alone is a check-in. Clearing
  it when nothing else was said removes the otherwise empty server row;
  the mode operation's durable receipt keeps a retried clear from
  deleting later content.

## Practices

`practice.rs` reads Wellness's catalogues (`portal_exercises`,
`portal_paths`, `portal_path_steps`) and writes the member's own rows
(`portal_exercise_runs`, `portal_path_enrollments`, owner RLS). Every
catalogue read is complete before use: exercises and paths are read in
UUID keyset pages, then sorted locally in catalogue order (category/id
for exercises, created-at/id for paths). Path steps are read as their own
UUID-keyset collection and attached by path, never through a capped
embedded resource; a malformed or duplicated page row fails closed rather
than presenting a partial catalogue.

- **Exercises:** the member chooses one, or keeps one Mira suggested. A
  run starts `accepted` and ends `done` with what they wrote: each
  answered step and its note, then the closing line, blank lines
  between (`compose_reflection`, the web's rule). Leaving records
  nothing more. A step invites writing for reflective kinds of exercise
  or when it asks a question (`Exercise::wants_writing`, sent to apps as
  `writing_en`/`writing_fr`).
- **Paths:** one active at a time. The client’s fresh read is only the
  polite pre-check: a partial unique server index on the member’s active
  enrolments is the verdict when two devices race. Enrolment history is
  read in keyset pages ordered by newest start and enrolment id until an
  empty page, because PostgREST can cap one response; a malformed or
  duplicated page row fails closed rather than presenting partial history.
  A step is checked when
  it happens through the server's atomic transition: the enrolment row is
  locked, the step validated, and the toggle merged into the server's
  current progress, so concurrent checks on two devices cannot overwrite
  one another. Checking the last finishes the path ("yours to revisit");
  only an active path changes. Progress only accumulates, and leaving is
  never a failure. The finish is dated by its finish: the
  read brings `finished_at` back (the finish write carries it when the
  last step is checked), so Story can name the moment; a finished path
  with no finish date names no moment.
- **The pauses** (breathe, ground, soften) are not here: the app holds
  them and never stores them.

## Habits and your days

`habits.rs` keeps the member's habits as the web's Today card has them
(`portal_habits`, `portal_habit_logs`): ticked or not on a day, with no
streaks and nothing missed. A habit may carry a low-battery version: on a
low-battery day it leads, and keeping it keeps the habit. Everything lands
on the device first; a sync sends habits, then ticks (a tick taken back
is a delete on the server), then pulls the live habits and the last
fortnight of ticks. Every waiting habit or tick revision carries a durable
operation UUID, so a retried lost response cannot undo a later archive or
untick. Habit rows and day ticks are independent synchronization groups:
`habits(day)` exposes each group's waiting/refused state separately as
transport metadata, while the combined `pending_sync` remains their union.
A completed habit whose tick is waiting or refused therefore stays visible
instead of disappearing with the completed-habits moment. Habits and ticks
use `InvalidCheckin` for their refusals, as the day's other entries do.

After a compare-write refusal, the next pull stores the authoritative habit
row or tick state in encrypted device-local copy fields. Those copies are
resolution evidence only: they are never extra habits or answers and are
never written back implicitly. Ordinary habit rows are read in keyset pages
ordered by id, and ordinary recent tick states in keyset pages ordered by
their composite habit/day key, because PostgREST can cap one response. The
conflicted habit is still read again by exact id, just as a conflicted tick
outside the ordinary fortnight is read by exact habit/day. Those targeted
reads do not widen ordinary retention. `habit_use_server_row` and
`habit_tick_use_server` reconcile to that
copy on the device without a network mutation; `habit_keep_local_row` and
`habit_tick_keep_local` either reconcile device-locally when the server
already has the same facts or mint a new operation over the authoritative
revision last read. Keeping an active local habit never reopens an
authoritative server archive. These methods are technical prerequisites only
and decide no member-facing resolution presentation.

`days.rs` reads the device for Today's glance and "Your days". It counts
only what was done; averages are tenths (34 is 3.4) and are shown behind
Details, never as a score. The low-battery line needs day modes.

## The journal, the letter and Your record

`journal.rs` keeps the member's private pages as the web's "Your days"
has them (`portal_journal_entries`). A page is private until the member
lets Mira read it; that consent is a time, cleared to take it back.
Sharing, unsharing, editing a shared page and deleting set the page's
`embed` flag, and its next push asks `portal-embed` to index or withdraw
it (best effort, as the web; the function checks the consent again).
Delete is final, as on the web. A sync sends what is queued, then pulls
every page; what the device still holds stays. "Your days" places a page on the
member-local calendar day captured when it was written (`local_day`, in
the device's IANA zone). Rows written before that contract keep `null`:
backfilling them from UTC would invent dates, so only they use historical
conversion through the device's IANA calendar rules where available; the
explicit fixed offset is only a portable fallback when no zone is available.

The Sunday letter (`portal_mira_letters`) is one per ISO week of the last
Sunday (`journal::letter_week_key`). With the letter on (a preference on
the device, as on the web), the first time the app opens on a Sunday Mira
writes it on the server (`mira-chat`, `kind: letter`) and the core keeps
it; the week after shows it on every device. A Sunday missed is not
caught up, and any failure is quiet. Whether the week is assembled on the
device for a local/own-model letter or in `mira-chat`'s server context, a
shared page is dated by its immutable captured `local_day`; only a legacy
`null` is converted through the applicable member IANA zone's historical
rules. The device's letter assembly keeps the SQL scan bounded: captured
days are compared directly, while legacy rows use a two-day-widened UTC
prefilter before exact conversion in Rust because no real zone offset moves
an instant by more than one calendar day. If no zone is available, the old
UTC prefix remains the non-throwing compatibility fallback.

`record.rs` keeps Your record (`portal_health_items`): five kinds, a
name, an optional note (the web's `detail.note`) and date. Its switch is
for Mira only; the provider notes list every item, by kind, because they
are the member's own document. Removing is final. Each waiting revision
carries a durable operation UUID, and the server's admission receipt makes
a retried lost response idempotent. Pages and items use `InvalidCheckin`
for their refusals, as the day's other entries do.

## Your data

`account.rs` is the web's "Your data" on You. The count is what this
device knows Mira may read. Stopping all sharing clears every page's
consent and every item's switch here at once; each page then goes out
with its `embed` flag, so the push withdraws it from Mira's index. A page
shared on another device since the last sync comes back with that sync
and is counted again, so the member sees it.

Consent to services outside Canada is online only, read and written on
`portal_members`, and the app never guesses it: unread, the switch
waits. The copy follows the web's `EXPORT_PLAN` table by table, filtering
each by its owner column(s) rather than trusting row-level security (read
policies also return other members' published posts). Every multi-row table
is read through deterministic keyset pages; an empty page is the only completion proof, and malformed or duplicated cursor evidence fails the copy rather than silently truncating it. Composite cursor values inside PostgREST `or`/`and` logic trees are quoted with ordinary single percent-encoding in the quotes: unquoted punctuation becomes logic syntax, while double encoding leaves typed values encoded instead of casting them.
It syncs first, so what was saved here is in it, and adds the memories kept
on this device only. Erasing is the server's; the device forgets only after
it worked.

## Gentle checks

`guide::gentle_checks(body, kind)` (both bindings: `guide_gentle_checks`)
runs the web's FG1, FG4 and FG7 on a field-guide line being written.
They are offers: each can be dismissed, none blocks saving.

- **FG1:** more than 20 words in a line that is not a note or a letter.
- **FG4:** grading words ("should", "lazy", "je devrais"…) with one
  kinder wording, the web's list in its order. The original is kept
  unless the member takes the rewrite.
- **FG7:** a diagnosis or a medicine named, which belongs in the
  member's record with its own sharing switch. The app offers to open
  Your record.
- **FG3:** a move that needs a good day to start (an hour, a workout,
  the whole house, two digits of minutes or kilometres). The app offers a
  low-battery version when the move is linked to a habit.

## The community

`community.rs` reads rooms and posts from the tables (RLS decides what a
member sees) and sends every post through Wellness's `community-submit`
edge function, as the web does.

- **The server decides every post:** published, held for review (shown
  to its author with its status), or not posted with its approved
  reason. The core never publishes; an answer it does not understand
  reads as held.
- **A crisis hold** comes back `crisis: true`. The app meets it with
  support (9-8-8, Mira), never a refusal. The server's mark decides a
  post; the core's own port of the detector (below, under Mira) marks a
  Mira turn before the network is asked.
- **Handles:** 3 to 24 characters, letters, numbers, spaces and `. _ -`,
  starting and ending with a letter, number or `_`; never a reserved word
  (`mira`, `dutiva`, `911`…), an email or a phone number. Checked here
  first; the server has the last word (`handle_taken`).
- **Posts** are 1 to 1,200 characters; report notes at most 280.
- **Search** sends the member's words in the request's query string, as
  the web does: the server has no search function. It is the one place
  member words go in a URL, and they are never stored.
- **Private notes** (`notes.rs`): only an established member may ask;
  a declined request stays quiet; who to write to is found from the post
  and who to block from the thread, so no member id reaches the app (an
  unblock key is the one opaque exception).
- **Photos** (`media.rs`): picked JPEG, PNG or WebP up to 5 MiB, always
  re-encoded before upload, so no location or device data leaves the
  device; the server holds every photo for a person first.
- **Edits and appeals:** an edit goes through `community-submit` like a
  new post and is decided again. A published post can be edited, and an
  expired hold can be edited and resubmitted; one waiting for a person,
  refused, hidden or removed cannot (`not_editable`). An appeal names its
  subject (a post, a note or a note request) and reaches the founder's
  review queue.
- **Live updates** (`live.rs`): three topics, as the web has them
  (`space:<id>` on `community_posts`, `note-thread:<id>` on
  `community_note_messages`, `member:<id>` on both note tables). An id is
  a plain identifier, never a filter; a malformed one is refused before
  the session is asked. The channel is private, joined with the member's
  token and kept alive every 25 s. A refusal, a close or a lost
  connection ends the watch; it never retries on its own, and the apps
  keep a 45 s poll while it is down. Checked against a local socket
  server in the tests; not yet against Wellness's Realtime.
- **Identity:** the member appears only by their handle. The core marks
  their own posts (`mine`) and drops every author id before a post
  leaves it. Nothing from the community reaches Mira.

## Mira

`mira.rs` reaches Mira through Wellness's `mira-chat` edge function, as
the web does. The server holds the conversation
(`portal_chat_threads`, `portal_chat_messages`), the model keys, the
safety guard and the crisis routing. One part of safety no longer
waits on it (ADR-0047): `safety.rs` detects a crisis in
the member's words on the device, before the network is asked. Online,
the server's reply and its safety mark still win.

- **A message** is the member's words, trimmed, at most 4,000
  characters, in `en` or `fr`. No consent flag is sent. The device's
  current IANA zone goes with chat, greeting, check-in-reflection and
  letter calls only so the server interprets "today" on the member's
  present calendar through travel and DST; the stored profile zone is
  the compatibility fallback when a client cannot name one, and a
  malformed zone is refused rather than silently misdated.
- **The reply streams** as server-sent events (`data: <json>` lines):
  `member`, `delta`, `busy`, `restart`, `replace`, `done`, or `error`.
  `SseParser` reads them however the bytes arrive, even split inside a
  character. A stream that ends without `done` is a failure. A `delta`
  or `replace` may carry `"safety": true`, the server's mark of a
  safety reply (`MiraEvent::Delta`'s and `Replace`'s `safety`; only
  `true` counts, absent is false). Progressive `delta`s render and
  feed sentence-at-a-time device/platform speech: every model chat
  reply finishes with a `replace` carrying the exact persisted bytes,
  so trimming, guard and route-append decisions cannot drift between
  the wire and the trusted artifact. See
  [Safety replies](Voice.md#safety-replies-the-servers-mark).
- **A failed turn takes the member's message back** (the server stored
  it first), so trying again never asks twice. A stopped turn does not:
  the server keeps writing and saves the reply.
- **Proposals** are only proposals. A memory is written only when the
  member keeps it (`model_proposed`, confirmed now, with the message as
  provenance); a guide line only in the member's final words. The
  message's `meta` records the answer.
- **Sources** (`meta.sources`): the knowledge a knowledge-backed reply
  named, as `MiraSource`s on the message (slug, title, `member`,
  `corpus` or `topic`, and the corpus's `sourceLabel`/`sourceUrl` under
  the wire's camelCase). A member's message never carries them,
  whatever its meta holds; an entry of another kind, or with no slug or
  title, is dropped and the rest keep the reply's order.
- **A crisis turn never waits on the network** (`safety.rs`, feature
  `safety`, pure): `crisis_signal(text)` is the core's port of the
  server's `detectCrisis` — self-harm and harm-to-others, English and
  French — checked on the device before the words are sent. Every
  pattern tests the raw text and a normalized form (NFKC; zero-width
  characters and soft hyphens stripped; curly apostrophes
  straightened; leetspeak only inside tokens that also carry a letter,
  so `988` stays as it is; spaced single letters collapsed). The
  patterns are ECMAScript syntax; Rust's `regex` reads them after a
  documented character-class widening (the letter class comes from the
  data, counting accented letters as letters where JavaScript's `\w`
  would not), and the French right-boundary check is done in code —
  the same answers, case for case. `thread_crisis(recent)` marks the
  turn when a signal sits anywhere in the thread's last `window`
  messages (the data holds 4). `think_source(signal, device_ok,
  online)` is the seam a later device model enters through; a crisis
  turn is never a model's. Free functions in both adapters:
  `crisis_signal`, `crisis_window`, `thread_crisis`, `think_source`.
  `tool/gen_crisis.dart` writes `export/crisis.json` for the server —
  self-describing, with the contract cases answered by the Rust rule
  itself — and `--check` fails on a stale export.
- **An unsent crisis turn is held in the vault** (`mira_unsent`,
  `mira_unsent_photos`, migration 9; Wellness only): the app holds the
  turn with `mira_hold_unsent(thread, text, lang, photos, signal)`
  *before* the send is tried, so the member's words, their language,
  up to `MAX_PHOTOS` photos as blobs and the crisis flags survive a
  close, a force-stop and a restart in the encrypted store, beside
  everything else the vault keeps. One hold per thread (`thread_id`
  the key); a new hold replaces the old. Only a crisis turn is held —
  `mira_hold_unsent` refuses a signal that is none, and an ordinary
  failed send still goes back to the composer. `mira_unsent(thread)`
  reads it — the thread's, or the newest held one with none named —
  and the app reads it before any network call. `mira_retry_unsent`
  owns the resend: the thread's newest page is read first, and when
  its last member message is the held text written after `held_at` —
  a send whose response was lost — the hold clears instead of going
  twice; a sent or confirmed hold clears, a failed or stopped one
  stays. Past `UNSENT_MAX_AGE_SECS` (one day, the core's named limit)
  nothing goes by itself — `stale` on the read, `force` (the member's
  "Send now") the one way through. `mira_clear_unsent` forgets the
  hold: on the send landing, on the member's "Remove", and on the
  thread's own delete — and `Store::wipe` takes every hold with
  everything else on sign-out and on erasure. Holds never sync.
  Mira opened offline has no thread — the server names it — so a
  crisis turn then holds under `UNSENT_NO_THREAD` (the empty id), which
  hold, read, clear and retry all accept: the card never waits on a
  thread. `mira_thread` adopts it: once the server names the thread the
  hold moves onto it with its photos and its original `held_at` (the
  day limit counts from the writing), keeping the newer hold if the
  thread already had one; a retry on the empty id asks for the thread
  first, then goes on there.
- **Her greeting** (`mira_greeting`) is one guarded line for the member
  arriving, asked each time Today opens and never stored. She mentions
  only today's or yesterday's check-in, and is gentle after a heavy
  record: the server decides.
- **Her reflection on a saved check-in** (`mira_checkin_reflection`) is
  one guarded line beside the check-in after a save, from the saved
  check-in (mood, energy and sensory load as 1 to 5, the note in the
  member's words) — words, never numbers, never a score. Nothing is
  stored, no thread is touched, no memory is written; a failure leaves
  the save standing and the reflection absent. It is asked only when
  the check-in is "Mira may read": a "Just me" check-in asks for none,
  as requesting it would send the note against the member's choice. A
  note that trips the device's crisis rule never leaves the device: the
  core answers `None` and the app's support card answers instead.
- **Online only,** and Wellness only: the preview and Invest have no Mira.

## Mira's voice

`voice.rs` and `call.rs` hold the rules of [Mira's voice](Voice.md);
the apps only listen and speak.

- **The member's own provider** (`own_voice.rs`, ADR-0047). Its
  address uses the same authority rule as an own model: no embedded
  userinfo, empty host, invalid port or unbracketed IPv6 host. While its
  voice switch is on, `voice_caps` says the service speaks and
  `voice_server_voice` names `own@1`, so the plan and the player work
  unchanged; `own_speech` asks the provider for each sentence as 16-bit
  PCM (read at 24 kHz, the `OpenAI` audio API's rate) or a WAV, and
  estimates each one's lip track from its words. While its ears switch
  is on, `transcribe` sends the phrase there instead of `portal-voice`.
  It needs no Dutiva cloud AI (ADR-0049's invite list doesn't apply);
  a safety reply never plays in it (the plan's safety sources never
  list the service).

- **Where to listen** (`listen_route`): on the device, then Dutiva's
  service, then the platform's recognizer only with consent to services
  outside Canada, otherwise nowhere. C1's `speak_route` is gone (no app
  asked it once Wellness moved to the plan below), from the core and
  both bindings.
- **The speaking plan** (ADR-0047; Wellness asks it for every call). The
  app reports `SpeakFacts` for the call's language (the pack's voice,
  the voice `portal-voice` speaks now, a platform voice; the device
  engine's installed voice and its device check) and `speak_plan` gives the call's
  `SpeakPlan`: one voice, and ordered `SpeakSource`s by stable names
  (`recorded`, `local`, `server`, `platform`, `captions`). A call in
  June's voice is `recorded` (only when the pack is in the same voice,
  `voices_match`), `server`, `captions`: never the platform voice, so a
  line that fails finishes in captions. Without June it is `platform`,
  `captions`. `local` is chosen only when the device engine's voice is installed and the reported `local_voice_ok` check passes; a local call has no server fallback (two engines are two voices).
  `line_source(plan, caption, pack_keys, is_safety)` picks per line:
  `recorded` only when the line's key is in the pack; a safety reply
  plays from the recording in any call, else the platform voice reads
  it, else captions, never the server or a device engine. What makes a
  sentence a safety one is the server's mark, carried by the call
  (below). The pack's voice is reported only through `pack_voice`
  (`recipe_problems` empty: a recipe that parses, is sound and approved,
  and is for the pack's voice); no recipe, no pack.
- **Exact speech** (`speech.rs`): every exact source hands over
  `SpeechPart`s, one per sentence (index, voice, version 1 track, PCM,
  sample rate), so nothing downstream knows the source. `read_wav`
  takes 16-bit PCM mono at 8 to 48 kHz only. `SpeechStream` is fed
  `portal-voice`'s answer as it arrives (`push_bytes`, `push_line`) or
  parts made on the device (`push_wav`, `push_part`), ends with
  `finish`, and is pulled with `next_part`: parts must be in order from
  0 and in the stream's voice, and the first problem stops it (the parts
  before it still come out). `push_bytes` remembers how far it looked
  for a line break, so a long line in small chunks is scanned once. The
  wire format: one JSON object per line,
  `{"v":1,"index":0,"voice":"june@1","track":{...},"wav":"<base64>"}`
  per sentence, then `{"v":1,"end":true,"parts":n}`, or
  `{"v":1,"error":"<code>"}` instead of the rest. A voice is data:
  `VoiceId` (`june@1`) and `VoiceRecipe` (the clip's SHA-256, model and
  version, settings, seed, the listening result that approved it).
- **The track's optional keys**: `voice` and `timing` (`model` or
  `listened`; another kind reads as none) are read and kept; other
  unknown keys are ignored, so a version 1 track parses unchanged.
  `track_json` writes a track back.
- **What is said aloud** (`spoken_text`): the words, never the markdown.
  **Sentences** (`next_sentence`): one ends at `.`, `!`, `?` or `…`
  (with any closing marks) before a space, or at a line break. Both
  live in `lipsync.rs` (so a line can place its parts by them) and are
  re-exported from `voice`; `sentence_starts` gives where each sentence
  of a line starts, as `next_sentence` splits it.
- **The call** (`Call`): open mic or tap-to-talk; 2.2 s of quiet ends a
  phrase; one silent try is listened to again, the second parks the
  call; a reply has 75 s; tapping while she speaks interrupts her; mute
  cancels the phrase and taps wait until unmuted. A call may open with
  her greeting (`Greet`, state `greeting`, the video call's): the screen
  is kept awake at once, the mic stays closed until she has said it (or
  a tap cuts it short), and the call then begins in the mode chosen
  meanwhile. A reply the server marks a safety reply
  (`ReplyDelta { safety }`, from `MiraEvent`) is one from the mark on:
  every sentence said after it is `Speak { safety: true }`, which the
  app asks `line_source` about as a safety line; her greeting never is.
  Both adapters expose it as `VoiceCall`, with one method per event
  (`start`, `greet`, `reply_delta(turn, text, safety)`...) and a flat
  `CallAction` for each action (`safety` on `speak`).
- **Her lips** (`lipsync.rs`, `LipsyncLine`): one sentence, spoken by
  the device voice (`device(caption, lang, pace)`) or shown as captions
  only (`silent(caption, lang)`). The app gives the voice
  `spoken_form()` (written forms such as `9-8-8` said in words), passes
  on the voice's start, word boundaries and end with its own monotonic
  seconds, and reads a flat `LipsyncFrame` per drawn frame: the mouth
  (`open`, `wide`, `tuck`, `tongue`), `accent`, `level`, the caption
  characters spoken so far (UTF-16, never going back), and `started`,
  `sentences`, `ended`, `ok`. A device line is loading, its mouth at
  rest, until its voice starts (or is passed over after 1.4 s): only
  then does a frame report `started`. It ends with the voice's own end,
  or at the hard limit `dur * k * 1.3 + 1.5`; unlike the prototype it
  never ends on "nothing is being spoken", a signal the bindings do not
  carry. The device voice's pace is learned from lines that run their
  course (`learned_pace()`) and carried to the next line by the app, in
  memory only. An exact line (`exact(caption, lang)`) takes speech
  parts (`add_part(track, at, index)`, `at` on the heard clock: the
  part's scheduled start plus its `skew`; `index` the part's), then
  `set_complete()`, and draws with `frame_heard(heard)`, the player's
  heard position; it learns no pace. A part's track is placed on the
  line by `place_part`: a track of the whole caption (a recorded line)
  is fitted to its spacing; any other is its sentence's (the server
  sends one per sentence, its caption indices within it) and is moved
  to where sentence `index` starts (`sentence_starts`), so a line of two
  sentences, such as her greeting, reveals each on its own words.
  Both adapters expose it as `LipsyncLine`, one lock around the core's
  line.
- **Pronunciation** (`pronounce.rs`): `say_as`, respellings and the
  lexicon are the core's data in both languages
  (`src/data/pronunciation.json`); `tool/gen_pronunciation.dart`
  exports them for the server.
- **Free functions** in both adapters: `voice_listen_route`,
  `voice_speak_plan`, `voice_line_source`, `voices_match`,
  `voice_recipe_problems`, `voice_pack_voice`, `voice_spoken_text`,
  `lipsync_spoken_form`, `lipsync_line_key`; and the `SpeechStream`
  object.
- **Wellness only;** `portal-voice` answers 503 until its service is
  configured (`Server("voice_not_configured")`). Generated speech also
  requires the server-issued one-use permit described in
  [Mira's voice](Voice.md#generated-speech-authorization). The native
  permit path is `voice_permit` followed by `synthesize_with_permit`;
  the compatibility `synthesize` path sends no permit and fails closed.
