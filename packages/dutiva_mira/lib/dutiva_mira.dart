/// Mira, the Wellness avatar: an illustrated figure in her office, drawn in
/// code and animated every frame (docs/plans/mira-avatar.md, release C1).
///
/// The app puts a [MiraFigure] on screen and drives it with a
/// [MiraController]: her expression, gesture, pose and view, and the voice
/// speaking for her ([MiraVoiceSource], read once a frame as a
/// [VoiceFrame]: the mouth channels the core's lipsync computes, and the
/// line's events). The figure is a port of the prototype's rig
/// (avatar/rig.js), checked against strings recorded from it.
///
/// Her still artwork is generated, never hand-edited: `tool/gen_mira.dart`
/// ports the prototype's generators and writes `src/art.g.dart`; her colours
/// are `MiraInk` roles resolved by `MiraPalette` (package:dutiva_design,
/// `tokens/mira.json`), the day room in the light theme and the evening room
/// in the dark. The art layer is `package:dutiva_mira/art.dart`.
library;

export 'src/controller.dart' show MiraController;
export 'src/names.dart' show MiraExpression, MiraGesture, MiraPose, MiraView;
export 'src/voice.dart' show MiraVoiceSource, VoiceFrame;
export 'src/widget.dart' show MiraFigure, miraAnimates, warmMiraArt;
