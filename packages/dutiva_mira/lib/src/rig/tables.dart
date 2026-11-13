/// The prototype rig's tables (avatar/rig.js), kept as they are: a tuning
/// change here is deliberate and its test says so.
library;

import '../names.dart';

/// The eleven expression channels, in this order.
abstract final class Ch {
  static const brow = 0, concern = 1, lid = 2, squint = 3, smile = 4, open = 5;
  static const wide = 6, tilt = 7, gx = 8, gy = 9, asym = 10;
  static const count = 11;
}

/// Each expression's channels (a channel it omits is 0).
const miraExpressions = <MiraExpression, List<double>>{
  // In [Ch] order: brow, concern, lid, squint, smile, open, wide, tilt, gx, gy, asym.
  MiraExpression.neutral: [0, 0, 1, 0, .3, 0, 0, 0, 0, 0, 0],
  MiraExpression.smile: [.15, 0, 1, .35, .8, 0, .15, 2, 0, 0, 0],
  MiraExpression.joy: [.5, 0, 1, .75, 1, .45, .35, -2.5, 0, 0, 0],
  MiraExpression.empathy: [.1, .9, .9, .1, .12, 0, 0, 6, 0, 0, 0],
  MiraExpression.thinking: [.3, .1, .95, .15, .1, 0, -.45, -4, .7, -.7, .8],
  MiraExpression.calm: [0, 0, 0, 0, .5, 0, 0, 0, 0, 0, 0],
  MiraExpression.listening: [.25, .2, 1, .12, .45, 0, 0, -3.5, 0, 0, 0],
};

/// The gesture an expression brings with it (`smile` brings none).
const miraExpressionGesture = <MiraExpression, MiraGesture>{
  MiraExpression.thinking: MiraGesture.chin,
  MiraExpression.empathy: MiraGesture.heart,
  MiraExpression.joy: MiraGesture.both,
  MiraExpression.calm: MiraGesture.rest,
  MiraExpression.listening: MiraGesture.rest,
  MiraExpression.neutral: MiraGesture.rest,
};

/// An arm pose: shoulder, elbow, upper-arm length factor, forearm length
/// factor, wrist (degrees, positive away from the body), finger spread,
/// finger curl (1 straight, .5 fully curled), palm flip (-1 back, 1 palm).
typedef ArmPose = List<double>;

const restArms = (
  l: <double>[8, -44.5, 1, 1, -38.5, .1, .82, -1],
  r: <double>[9, -48.3, 1, 1, -35.7, .1, .82, -1],
);

/// The arms each gesture names; an arm it does not name rests.
const miraGestures = <MiraGesture, ({ArmPose? l, ArmPose? r})>{
  MiraGesture.rest: (l: null, r: null),
  MiraGesture.openR: (l: null, r: [14, 98, 1, .8, 10, .7, 1, 1]),
  MiraGesture.openL: (l: [10, 96, 1, .82, 10, .7, 1, 1], r: null),
  MiraGesture.both: (l: [8, 92, 1, .8, 12, .65, 1, 1], r: [14, 100, 1, .8, 10, .7, 1, 1]),
  MiraGesture.heart: (l: null, r: [35, -146, 1, .92, -7, .15, .95, -1]),
  MiraGesture.chin: (l: [35, -176.3, .3, .95, 6.3, 0, .5, -1], r: null),
  MiraGesture.wave: (l: null, r: [50, 120, 1, 1, 0, .8, 1, 1]),
};

/// Her hands move on with each sentence while she speaks; with an
/// empathetic line they stay small and close. One counter serves both.
const speakingCycle = [MiraGesture.openR, MiraGesture.rest, MiraGesture.both, MiraGesture.openL];
const speakingCycles = <MiraExpression, List<MiraGesture>>{
  MiraExpression.empathy: [
    MiraGesture.heart,
    MiraGesture.rest,
    MiraGesture.openL,
    MiraGesture.rest,
  ],
};

/// Shoulders (L is screen left), and the limb lengths and radii.
const shoulderL = (x: 236.0, y: 390.0), shoulderR = (x: 366.0, y: 389.0);
const upperArm = 104.0, forearm = 86.0;
const shoulderRadius = 19.0, elbowRadius = 16.0, wristRadius = 12.0;

/// The light's direction (from the window, upper right).
const lightX = -.349, lightY = .937;

/// A leg pose: knee x, knee y, ankle x, ankle y, foot angle (degrees), foot
/// length factor, knee-forward (1 a bent seated leg, 0 straight).
typedef LegPose = List<double>;

const hipL = (x: 267.0, y: 614.0), hipR = (x: 333.0, y: 614.0);

/// Leg poses; `standing` is used whenever the view is standing.
const legPoses = <String, ({LegPose l, LegPose r})>{
  'crossed': (l: [279, 676, 287, 812, 3, .4, 1], r: [262, 660, 232, 758, 44, .92, 1]),
  'planted': (l: [268, 662, 270, 812, 8, .4, 1], r: [332, 662, 330, 812, -6, .4, 1]),
  'standing': (l: [268, 780, 270, 925, 9, .4, 0], r: [332, 780, 330, 925, -9, .4, 0]),
};

/// Each view's framing: canvas width shown, and the rows y0..y1.
const miraViews = <MiraView, ({double w, double y0, double y1})>{
  MiraView.close: (w: 272, y0: 148, y1: 456),
  MiraView.half: (w: 410, y0: 146, y1: 638),
  MiraView.seated: (w: 540, y0: 138, y1: 864),
  MiraView.standing: (w: 540, y0: 42, y1: 872),
};

/// The fingers in hand space (F0 on the thumb side): base, length, width,
/// angle and its change with spread.
const fingers = [
  (x: 9.5, y: 29.6, len: 27.5, w: 3.3, a: -1.5, s: -12.0),
  (x: 3.1, y: 31.2, len: 30.5, w: 3.4, a: -.5, s: -4.0),
  (x: -3.3, y: 30.4, len: 28.5, w: 3.25, a: .6, s: 5.5),
  (x: -9.5, y: 27.8, len: 22.5, w: 2.9, a: 2.2, s: 15.0),
];

/// The jaw: the drop at full opening, and the rows it moves between.
const jawDrop = 3.4, jawTop = 326.0, jawChin = 392.5;

/// Easing rates, per second.
abstract final class Rate {
  static const expression = 9.0, mouth = 24.0, talk = 12.0, arm = 7.0, leg = 4.5;
  static const stand = 4.5, camera = 5.0, breath = 3.0, hair = 5.0;
}
