# KindBudget — calm interface guide

## Design promise

Keep the user's attention on financial understanding rather than rewards, interruptions or
tools. Existing palettes, Plus Jakarta Sans display type, Lexend body type, accessibility
preferences, five tab labels/routes and focus/detail choice remain familiar. New capability
does not justify a new permanent tab or a denser dashboard.

## Screen hierarchy

| Screen | First thing | Next thing | Optional detail |
| --- | --- | --- | --- |
| Today | One large daily budget estimate | One contextual primary action | Current plan breakdown, other tools, full overview |
| Plan ahead | Simple screen title | Three clearly labelled navigation rows | Review action only when needed |
| Planned items | Add item | Dated, readable list | Past items, review/delete |
| Cash-flow preview | Starting cash and time period | Calculate after reviewing assumptions | Bill references, timeline, room checks |
| Goals and contributions | One goal and its remaining gap | Weekly pace if possible | Other goals and registered checks |

## Visual rules

- Work with the current theme, not a separate brand. Sage, sand, mist and low-stimulation
  color schemes retain their dark equivalents. Use theme surface/on-surface, primary/on-primary,
  and container pairs rather than hardcoded accents.
- Reserve the strongest display typography for a **single** important amount on the screen.
  Use the full amount and localized Canadian currency, not ellipsis or shortened thousands.
  Home uses the existing display-large typography and one softly tinted estimate surface.
  The next action is an open section, not a second decorative card.
- Use the existing 20dp page padding, 640dp content width cap, large rounded surfaces and
  generous vertical gaps. Planner menu uses a single grouped surface with thin dividers
  and navigational chevrons; planned item type selection uses a compact dropdown.
- Keep controls at least 48dp tall. Use actual, labelled text actions instead of an
  ambiguous unlabelled icon. Chevrons are decorative, not separate click targets.
- Avoid illustrations, badges, gradients, animated charts, competing primary buttons,
  decorative statistics and dense grids in decision-making areas. Existing rich
  retrospective insights remain separate. Do not use red or green alone to communicate risk.
- Use explicit headings for screen reader navigation, polite announcements for status, and
  visible words for confirmed/cached/error/shortfall states. Keep existing global
  dyslexia spacing, text scale, low-stim palettes and high contrast role pairs.
- Prefer a clear sentence over financial jargon. Never claim that a budget or forecast is a
  real-world available bank balance. Show important assumptions alongside results rather than
  hiding their limits in help pages.
- Use paired English and Canadian French strings. Allow multiline labels and vertical growth.
  Test actual French text and long monetary values at 200% system font; do not shrink to fit.

## Review workflow

Use Android Studio Compose previews in `TodayPreview.kt` and
`PersonalForecastScreen.kt` with synthetic examples. Inspect the real built app in at least
one small portrait viewport and one wide viewport, in every palette and dark theme.
Expand detail and tools, enable low stimulation, change system text scale, exercise
TalkBack, and inspect pending or disconnected data. A screenshot or preview is not sufficient
to certify runtime accessibility. Preserve the user's current layout over speculative redesigns.

The Phase 7 visual changes are intentionally limited to hierarchy, spacing, typography and
navigation treatment. There was no live Android runtime available for a before/after visual
comparison in the development workspace; the design follows the existing Compose source.
