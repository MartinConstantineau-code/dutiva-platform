# dutiva_mira

Mira, the Wellness avatar: an illustrated figure in her office, drawn in
code and animated every frame ([plan](../../docs/plans/mira-avatar.md),
release C1).

## The figure

The app uses only `package:dutiva_mira/dutiva_mira.dart`:

```dart
final mira = MiraController();                 // neutral, hands at rest, legs crossed, waist up
MiraFigure(
  controller: mira,
  insets: EdgeInsets.only(bottom: panelHeight), // she is framed in the box minus these
  semanticLabel: label,                          // a Msg; without one she is decorative
);
mira.setExpr(MiraExpression.thinking);          // and its gesture: a hand to her chin
mira.setView(MiraView.close);
mira.voice = speaker;                           // a MiraVoiceSource while she speaks
mira.voice = null;                              // her turn ends: hands back to rest
```

- `MiraExpression`, `MiraGesture`, `MiraPose`, `MiraView` (each with
  `tryParse`, which ignores names she does not know). Never use `calm` while
  she speaks: it closes her eyes.
- `VoiceFrame`: what the voice gives each frame (the core's `LipsyncFrame`):
  four mouth channels already blended, the accent, and the events since the
  last frame. `started` starts her hands; `sentences` and a line `ended` while
  the voice stays set move them on; clearing `MiraController.voice` rests them.
- `MiraFigure` ticks only while it can be seen (not in an inactive
  `IndexedStack` child, not where `TickerMode` is off). Its first frame lands
  on her targets, and so does the first after she is shown again. A change of
  size moves her framing at once, a change of `insets` eases it.
- Reduced motion (`MediaQuery.disableAnimations`): she blinks and her mouth
  follows the voice; breath is held, there is no sway, glance, talking hands,
  wave (a wave asked for shows as rest), nod or emphasis, her hands start no
  gesture as she speaks, and every change asked for lands at once.
- The keyboard close-up: with under 230 px of free height she is framed on
  her face, but only when the insets took most of the stage (under 60% of
  its height left); a small figure with no insets keeps its view.
- The figure is its own repaint layer: her frames repaint her, not the
  screen around her.
- Tests set `miraAnimates = false`: one still frame at her targets, no
  ticker, so `pumpAndSettle` settles.

## The rig

`lib/src/rig/` ports the prototype's `avatar/rig.js` expression by
expression: the tables, the eyes, blinks and glances, brows, the mouth from
the four channels, the jaw, arms, hands, legs and feet, breath, head and hair,
the camera and its framing. `MiraRig.tick(t, voiceFrame)` writes a
`MiraRigOutput` (a `MiraRigFrame`) that the art painter draws. Paths are built
from the numbers as the prototype prints them, and a part whose inputs did not
change keeps its paths, so a still frame repaints nothing.

It is checked against the prototype itself: `test/goldens/` holds strings
recorded from `rig.js` (see its README), compared exactly, and
`test/rig_spec_test.dart` holds the port spec's hand-derived values.
Departures from the prototype, all for the app: no pointer following; the
first frame (and the first after being hidden) lands on the targets; reduced
motion is stricter (above; the prototype kept breath, glances, nods and
eased changes); the free rectangle eases as a whole, not only its height; a
line `ended` while the voice stays set counts as a sentence end (the app
speaks one line per sentence); the prototype's breathing exercise, quiet
lines and slow-device step are not ported.

One frame at phone size costs about 0.12 ms of rig work and 0.3 ms to record
the picture on a laptop in debug mode (`test/frame_cost_test.dart` prints it);
the GPU's share needs a device.

## The still artwork

Nothing here is hand-drawn in Dart. `tool/gen_mira.dart` is a
line-for-line port of the prototype's three generators (`build.py`,
`face.py`, `room.py`: the same templates, CPython's Mersenne Twister bit
for bit, Python's `%.1f` rounding), and writes:

- `lib/src/art.g.dart`: the scene tree the painter draws. Groups, shapes,
  clips and gradients (bounding-box gradients already in user space); the
  **layers** the rig moves (`MiraLayer`), the **slots** whose geometry it
  writes every frame (`MiraSlot`), and every still subtree once
  (`MiraStill`, a cached picture per palette).
- `art/room.svg`, `art/figure.svg`: goldens with the day palette, viewable
  in any browser. On the first commit they were byte-identical to the
  prototype's two SVGs after the port spec's two normalisations:
  `dart run tool/gen_mira.dart --parity=<prototype>/dist/index.html`.

```bash
dart run tool/gen_mira.dart          # regenerate after a change in tool/mira/ or mira.json
dart run tool/gen_mira.dart --check  # fails if a generated file is stale
```

Colours are `MiraInk` roles from `packages/dutiva_design/tokens/mira.json`
(`gen_tokens`): her skin, hair and clothes are the same in both themes; the
room is the day room in light and the evening room (every surface times
dusk `#A09088`, lamps lit) in dark.

## Drawing it

```dart
final art = MiraArtPainter();                       // MiraFigure shares one for the process
final palette = MiraPalette.of(context);
art.paintRoom(canvas, palette);                     // the still room, one picture
art.paintFigure(canvas, palette, frame: rigFrame);  // Mira, as the rig places her
MiraGrain.paint(canvas, rect, await MiraGrain.image()); // the paper grain, last
```

`MiraRigFrame` is the rig's side: each layer's transform and opacity, each
slot's path and opacity for the frame. `MiraRigFrame.rest` draws the still
art alone. The room is decorative (exclude it from semantics); never put
text or controls straight on it (the contrast rule in the port spec).
