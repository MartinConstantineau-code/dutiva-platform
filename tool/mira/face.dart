// Mira's head: hair, face and features, drawn in head coordinates (the head
// group is scaled and placed by figure.dart). buildFace() returns defs, the
// hair that sits behind her body, and the head itself.
//
// A line-for-line port of the Mira handoff's avatar/face.py (2026-11-12;
// original artwork, no third-party art). Colours are references to
// packages/dutiva_design/tokens/mira.json, mapped by source line as in the
// port spec. The unused gradient gDark (face.py line 181) is not ported.
// The Python's names are kept (FACE, TORSO, P(), R()...), so the port reads
// line against line with its source.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'py.dart';

typedef Pt = (num, num);

/// What buildFace() returns: the three strings of face.py, plus the eight
/// strand path strings (fine detail a small figure may leave out) and the
/// face outline the jaw deforms.
class Face {
  const Face(this.defs, this.back, this.head, this.strands, this.outline);
  final String defs;
  final String back;
  final String head;
  final List<String> strands;
  final String outline;
}

Face buildFace(String SKL) {
  final D = <String>[];

  String P(
    String d, {
    String fill = 'none',
    String stroke = 'none',
    num sw = 1.5,
    String extra = '',
  }) => '<path d="$d" fill="$fill" stroke="$stroke" stroke-width="${pyStr(sw)}" $extra/>\n';

  String E(num cx, num cy, num rx, num ry, String fill, [String extra = '']) =>
      '<ellipse cx="${f1(cx)}" cy="${f1(cy)}" rx="${f1(rx)}" ry="${f1(ry)}" fill="$fill" $extra/>\n';

  void rad(String i, String col, num a0, [num a1 = 0]) => D.add(
    '<radialGradient id="$i"><stop offset="0" stop-color="$col" stop-opacity="${pyStr(a0)}"/>'
    '<stop offset="1" stop-color="$col" stop-opacity="${pyStr(a1)}"/></radialGradient>',
  );

  void sheen(String i, num x1, num y1, num x2, num y2, String col, num a) => D.add(
    '<linearGradient id="$i" gradientUnits="userSpaceOnUse" x1="${pyStr(x1)}" y1="${pyStr(y1)}" '
    'x2="${pyStr(x2)}" y2="${pyStr(y2)}"><stop offset="0" stop-color="$col" stop-opacity="0"/>'
    '<stop offset=".5" stop-color="$col" stop-opacity="${pyStr(a)}"/>'
    '<stop offset="1" stop-color="$col" stop-opacity="0"/></linearGradient>',
  );

  /// smooth curve through pts (Catmull-Rom), as path commands that follow an M at pts[0]
  String cr(List<Pt> pts) {
    var out = '';
    final n = pts.length;
    for (var i = 0; i < n - 1; i++) {
      final p0 = i > 0 ? pts[i - 1] : pts[i];
      final p1 = pts[i], p2 = pts[i + 1];
      final p3 = i + 2 < n ? pts[i + 2] : pts[i + 1];
      out +=
          ' C${f1(p1.$1 + (p2.$1 - p0.$1) / 6)} ${f1(p1.$2 + (p2.$2 - p0.$2) / 6)} '
          '${f1(p2.$1 - (p3.$1 - p1.$1) / 6)} ${f1(p2.$2 - (p3.$2 - p1.$2) / 6)} '
          '${f1(p2.$1)} ${f1(p2.$2)}';
    }
    return out;
  }

  String M(Pt p) => 'M${f1(p.$1)} ${f1(p.$2)}';

  Pt lerp(Pt a, Pt b, num u) => (a.$1 + (b.$1 - a.$1) * u, a.$2 + (b.$2 - a.$2) * u);

  String L(Pt p) => ' L${f1(p.$1)} ${f1(p.$2)}';

  /// a ribbon along pts, growing from nothing to an offset of (dx, dy)
  String band(List<Pt> pts, num dx, num dy) {
    final q = [
      for (final (i, p) in pts.indexed)
        (p.$1 + dx * math.min(1, i / 2.0), p.$2 + dy * math.min(1, i / 2.0)),
    ];
    return '${M(pts[0])}${cr(pts)}${L(q.last)}${cr(q.reversed.toList())} Z';
  }

  /// the patch of hair between two guide curves, from point i0 to i1
  String between(List<Pt> A, List<Pt> B, int i0, int i1) {
    final a = A.sublist(i0, i1 + 1), b = B.sublist(i0, i1 + 1);
    return '${M(a[0])}${cr(a)}${L(b.last)}${cr(b.reversed.toList())} Z';
  }

  final rr = PyRandom(21);

  /// n strands that flow between guide curves A and B (lists of matching points), from point i0 to i1
  String strands(
    List<Pt> A,
    List<Pt> B,
    int n, {
    int i0 = 0,
    int? i1,
    num u0 = .04,
    num u1 = .96,
    num wob = .04,
  }) {
    final end = i1 ?? A.length;
    var d = '';
    for (var k = 0; k < n; k++) {
      final u = u0 + (u1 - u0) * (k + rr.uniform(.2, .8)) / n;
      final ph = rr.uniform(0, 6.28), a0 = rr.uniform(.5, 1.1);
      final pts = [
        for (var i = i0; i < end; i++)
          lerp(A[i], B[i], math.min(.985, math.max(.015, u + wob * math.sin(i * a0 + ph)))),
      ];
      d += M(pts[0]) + cr(pts);
    }
    return d;
  }

  /// a ragged edge of hair tips from a to b
  String tips(Pt a, Pt b, int n, num depth, int seed) {
    final r2 = PyRandom(seed);
    final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
    // math.hypot: the inputs are integers, so the sum of squares is exact and
    // sqrt rounds it correctly, as hypot does.
    final ln = math.sqrt(dx * dx + dy * dy);
    var nx = -dy / ln, ny = dx / ln;
    if (ny < 0) {
      nx = -nx;
      ny = -ny;
    }
    var out = '';
    for (var k = 0; k < n; k++) {
      final t0 = k / n, t1 = (k + 1) / n;
      final tm = (t0 + t1) / 2 + r2.uniform(-.12, .12) / n;
      final dp = depth * r2.uniform(.55, 1.15);
      final tip = (a.$1 + dx * tm + nx * dp, a.$2 + dy * tm + ny * dp);
      final end = (a.$1 + dx * t1, a.$2 + dy * t1);
      out +=
          ' Q${f1(a.$1 + dx * (t0 + (tm - t0) * .6) + nx * dp * .25)} '
          '${f1(a.$2 + dy * (t0 + (tm - t0) * .6) + ny * dp * .25)} ${f1(tip.$1)} ${f1(tip.$2)} '
          'Q${f1(a.$1 + dx * (tm + (t1 - tm) * .4) + nx * dp * .25)} '
          '${f1(a.$2 + dy * (tm + (t1 - tm) * .4) + ny * dp * .25)} ${f1(end.$1)} ${f1(end.$2)}';
    }
    return out;
  }

  const HAIR = 'url(#gHair2)';
  // f:81
  const HLN = '@hairLine', HDK = '@hairStrandDark';
  const HLT = '@hairStrandLight', HHI = '@hairStrandHighlight';
  D.add(
    '<linearGradient id="gHair2" gradientUnits="userSpaceOnUse" x1="0" y1="150" x2="0" y2="452">'
    '<stop offset="0" stop-color="@hairTop"/><stop offset=".42" stop-color="@hairMid"/>'
    '<stop offset="1" stop-color="@hairBottom"/></linearGradient>',
  );
  D.add(
    '<linearGradient id="gHairSh" gradientUnits="userSpaceOnUse" x1="0" y1="330" x2="0" y2="452">'
    '<stop offset="0" stop-color="@hairShadow" stop-opacity="0"/>'
    '<stop offset="1" stop-color="@hairShadow" stop-opacity=".34"/></linearGradient>',
  );
  sheen('gShineL', 326, 176, 232, 238, '@hairShine', .5);
  sheen('gShineR', 338, 172, 394, 246, '@hairShine', .42);
  sheen('gShineM', 0, 296, 0, 400, '@hairShineLow', .2);

  // ------------------------------------------------------------------ guide curves, root to tip
  // the parting: hairline end and crown end
  const Pt P0 = (334, 202), P1 = (323, 160);
  const LA = <Pt>[
    P1, (298, 153.5), (262, 156), (230, 176), (210, 220), (202, 268), //
    (200, 312), (202, 354), (207, 394), (216, 426), (228, 447),
  ];
  const LB = <Pt>[
    P0, (316, 212), (294, 229), (270, 249), (249, 270), (239, 294), //
    (236, 322), (237, 352), (241, 382), (248, 410), (258, 434),
  ];
  const RA = <Pt>[
    P0, (346, 206), (358, 216), (366, 233), (370, 254), (372, 274), //
    (374, 296), (375, 330), (370, 368), (361, 404), (350, 434),
  ];
  const RB = <Pt>[
    P1, (346, 160), (369, 174), (387, 201), (395, 236), (400, 270), //
    (402, 304), (402, 340), (399, 380), (392, 414), (381, 441),
  ];

  // ------------------------------------------------------------------ hair behind her body
  var back = '';
  const BL = <Pt>[
    (300, 170), (262, 172), (236, 190), (222, 228), (216, 270), //
    (215, 312), (216, 356), (219, 396), (224, 426), (231, 444),
  ];
  const BR = <Pt>[
    (372, 440), (380, 414), (384, 380), (387, 340), (386, 300), (384, 268), //
    (379, 232), (370, 204), (354, 186), (334, 174), (300, 170),
  ];
  final d =
      '${M(BL[0])}${cr(BL)}${tips((231, 444), (266, 440), 3, 5, 1)} L270 418 L334 418 L338 440'
      '${tips((338, 440), (372, 440), 3, 5, 2)}${cr(BR)} Z';
  back += P(d, fill: HAIR);
  back += P(d, fill: '@hairShadow', extra: 'opacity=".3"');
  back += P(d, fill: 'url(#gHairSh)');
  back += P(
    'M262 372 C266 392 266 416 260 438 M252 380 C254 400 252 420 247 436 M340 372 C336 392 336 416 342 438 M350 380 C348 400 350 420 355 436',
    stroke: HDK,
    sw: 1.2,
    extra: 'opacity=".45"',
  );

  // ------------------------------------------------------------------ head
  var H = '';
  H += '<g id="locks"></g>';
  H += '<g id="earL"></g>';
  // Strands all come from one random sequence, so they are made here in a fixed order, whatever order the pieces are drawn in.
  final SL = [
    strands(LA, LB, 20),
    strands(LA, LB, 5, i0: 2, u0: .12, u1: .88),
    strands(LA, LB, 12, u0: .06, u1: .9),
    strands(LA, LB, 12, i0: 1, i1: 5, u0: .06, u1: .92, wob: .02),
  ];
  final SR = [
    strands(RB, RA, 12),
    strands(RB, RA, 3, i0: 2, u0: .2, u1: .8),
    strands(RB, RA, 8, u0: .08, u1: .85),
    strands(RB, RA, 6, i0: 1, i1: 5, u0: .1, u1: .85, wob: .02),
  ];
  // The near side of her hair is drawn twice from the same piece: once behind the ear and the face, and again in front of the
  // face but only above the ear. That lets it lie over her temple and still pass behind her ear.
  final dR =
      '${M(P0)}${cr(RA)}${tips((350, 434), (381, 441), 3, 4.5, 4)}${cr(RB.reversed.toList())}'
      ' L${f1(P0.$1)} ${f1(P0.$2)} Z';
  var RS = P(dR, fill: HAIR);
  RS += P(band(RA, 7, -2), fill: '@hairShadow', extra: 'opacity=".2"');
  RS += P(between(RB, RA, 7, 10), fill: 'url(#gHairSh)', extra: 'opacity=".7"');
  RS += P(between(RB, RA, 1, 4), fill: 'url(#gShineR)');
  RS += P(between(RB, RA, 5, 8), fill: 'url(#gShineM)');
  RS += P(SR[0], stroke: HDK, sw: .9, extra: 'opacity=".4"');
  RS += P(SR[1], stroke: HDK, sw: 1.8, extra: 'opacity=".26"');
  RS += P(SR[2], stroke: HLT, sw: .9, extra: 'opacity=".4"');
  RS += P(SR[3], stroke: HHI, sw: 1, extra: 'opacity=".45"');
  RS += P(dR, stroke: HLN, sw: 1.9);
  H += '<g id="hairSide">$RS</g>';

  // ------------------------------------------------------------------ ear
  // It grows out from behind the cheek: the face is drawn over its front edge and it is fixed to the head, so the two cannot come apart.
  // Outside in: the rim (helix), the groove inside it, the inner ridge (antihelix) that forks at the top, the bowl (concha) with the
  // small flap in front of it (tragus), and the lobe with her earring. Light comes from the window, so the rim is lit and the bowl is in shade.
  const EAR =
      'M361 287 C362.2 279 369 272.6 377.2 272.6 C384.6 272.6 389.6 279.2 389.9 288.4 C390.1 296.6 388.4 304.4 385.4 311 '
      'C384 314 382.2 316.6 381.4 319.6 C380.8 322.2 381 324.4 380 327 C378.4 331 374.6 333.6 370.4 333.2 C365.6 332.8 361.4 329.6 358.8 324.8 L355 300 Z';
  // the inner edge of the rim: up the front, over the top, down the back
  const RIM =
      'C372.6 288 372.3 284.6 372.8 281.6 C373.6 278 375.6 276.2 378 276.2 C383.2 276.2 386.4 281.4 386.6 288.6 C386.8 296 385.2 303 382.8 309.2';
  const GROOVE =
      'M362 290.6 L371.6 290.6 $RIM C381.8 311.8 380.4 313.6 378.4 313.2 L377 312 L372.6 313.6 L362 313.6 Z';
  const RIDGE =
      'M374.6 281.6 L375.4 279.8 C378.6 280.6 381.4 283.6 382.7 287.4 C384 291.4 384.1 296.4 383.2 301.2 C382.4 305.4 380.8 309.4 378.6 312.6 '
      'C377 314.8 374.6 316.2 372 315.6 L370 314 L372 300 L371.6 290.8 L371.6 287.9 C373.8 288.1 376 287.9 377.4 287.2 C378.7 286.5 378.7 285 377.6 283.9 C376.7 283 375.6 282.1 374.6 281.6 Z';
  const BOWL =
      'M360 291.6 L366 291.4 C369.4 290.2 373.2 289.8 376.2 290.4 C378 290.8 379.2 291.6 379.6 293.2 C380.4 296.8 380 301.2 378.8 304.8 '
      'C377.8 307.8 376 310.4 373.8 312.2 C372.2 313.5 371.4 314.6 370.8 315.6 C369.8 317.2 367.8 317.4 366.4 316.2 C365.2 315.2 364.7 313.4 364.2 311.4 L360 311.4 Z';
  const TRAG = 'C371.4 293.8 373.1 297 373 300.6 C372.9 304.4 371.2 308 367.8 310';
  D.add('<clipPath id="clipEar"><path d="$EAR"/></clipPath>');
  D.add(
    '<linearGradient id="gEar" gradientUnits="userSpaceOnUse" x1="364" y1="0" x2="390" y2="0">'
    '<stop offset="0" stop-color="@earShade"/><stop offset=".5" stop-color="@earMid"/>'
    '<stop offset="1" stop-color="@earLit"/></linearGradient>',
  );
  D.add(
    '<linearGradient id="gConcha" gradientUnits="userSpaceOnUse" x1="366" y1="0" x2="381" y2="0">'
    '<stop offset="0" stop-color="@earBowlDeep"/><stop offset="1" stop-color="@earBowl"/>'
    '</linearGradient>',
  );
  D.add(
    '<linearGradient id="gEarOcc" gradientUnits="userSpaceOnUse" x1="365.5" y1="300" x2="373" y2="301.5">'
    '<stop offset="0" stop-color="@earOcclusion" stop-opacity=".36"/>'
    '<stop offset="1" stop-color="@earOcclusion" stop-opacity="0"/></linearGradient>',
  );
  D.add(
    '<radialGradient id="gEarDeep"><stop offset="0" stop-color="@earDeep" stop-opacity=".6"/>'
    '<stop offset="1" stop-color="@earDeep" stop-opacity="0"/></radialGradient>',
  );
  D.add(
    '<radialGradient id="gEarSh"><stop offset="0" stop-color="@hairShadow" stop-opacity=".38"/>'
    '<stop offset="1" stop-color="@hairShadow" stop-opacity="0"/></radialGradient>',
  );
  // the front copy of the hair is kept above this line, which runs just over the top of the ear
  D.add(
    '<clipPath id="clipHairTop"><path d="M280 100 H460 V271.3 H378.5 C371.9 271.3 366.2 273.8 362.9 282 L361 290 L280 290 Z"/></clipPath>',
  );
  // the ear's soft shadow on the hair behind it
  H += E(
    387.5,
    306,
    12,
    30,
    'url(#gEarSh)',
    'transform="translate(367 0) scale(.82 1) translate(-367 0)"',
  );
  // drawn at full width, then narrowed toward the cheek so it lies flatter against her head
  H += '<g id="earR" transform="translate(367 0) scale(.82 1) translate(-367 0)">';
  H += P(EAR, fill: 'url(#gEar)');
  H += '<g clip-path="url(#clipEar)">';
  // groove inside the rim, in the rim's shade
  H += P(GROOVE, fill: '@earGroove', extra: 'opacity=".3"');
  // inner ridge, lit again
  H += P(RIDGE, fill: 'url(#gEar)');
  // the bowl, darkest toward the opening
  H += P(BOWL, fill: 'url(#gConcha)');
  H += E(371.5, 303.5, 6.5, 9, 'url(#gEarDeep)');
  // the flap in front of the opening
  H += P('M360 293 L368.2 293 $TRAG L360 310 Z', fill: '@earTragus');
  // the cheek shades the ear where they meet
  H += P(EAR, fill: 'url(#gEarOcc)');
  H += E(375.6, 325, 3.4, 4, 'url(#gLite)', 'opacity=".6"');
  H += P(
    'M371.6 290.6 $RIM',
    stroke: '@earRimLine',
    sw: 1,
    extra: 'opacity=".7" stroke-linecap="round"',
  );
  H += P(
    'M376.2 290.4 C378 290.8 379.2 291.6 379.6 293.2 C380.4 296.8 380 301.2 378.8 304.8 C377.8 307.8 376 310.4 373.8 312.2',
    stroke: '@earBowlLine',
    sw: .9,
    extra: 'opacity=".55" stroke-linecap="round"',
  );
  H += P('M368.2 293 $TRAG', stroke: SKL, sw: 1.2, extra: 'stroke-linecap="round"');
  H += P(
    'M373.6 275 C380.4 272.8 386.8 277.6 388.1 286.4',
    stroke: '@earRimLight',
    sw: 1.2,
    extra: 'opacity=".58" stroke-linecap="round"',
  );
  H += P(
    'M382.2 290 C383 294.4 382.8 299 381.8 303.4',
    stroke: '@earRidgeLight',
    sw: 1,
    extra: 'opacity=".5" stroke-linecap="round"',
  );
  H += '</g>';
  H += P(EAR, stroke: SKL, sw: 1.8);
  H += E(372, 328.3, 3.3, 2.7, '@earLobeShadow', 'opacity=".32"');
  H +=
      '<circle cx="371.6" cy="326.8" r="2.9" fill="@jewelleryEarring" stroke="@jewelleryLine" stroke-width="1"/>'
      '<circle cx="370.7" cy="325.9" r="1" fill="@jewelleryGlint"/>';
  H += '</g>\n';
  // face: an oval that narrows to a soft chin, turned a little away from the window
  const FACE =
      'M237 264 C236 224 264 196 300 196 C338 196 371 224 370 266 C370 290 367 308 359 326 C351 346 338 366 321 380 '
      'C313 386.5 305 392 297 392.5 C289.5 392.5 282 388 275 382 C260 369 251 349 245 327 C239 312 237 288 237 264 Z';
  // the three copies of the outline carry ids: the script lowers the chin as she speaks
  D.add('<clipPath id="clipFace"><path id="faceClip" d="$FACE"/></clipPath>');
  D.add(
    '<radialGradient id="gSkin2" cx=".56" cy=".4" r=".68"><stop offset="0" stop-color="@skinFaceLit"/>'
    '<stop offset=".6" stop-color="@skinFace"/><stop offset="1" stop-color="@skinFaceEdge"/>'
    '</radialGradient>',
  );
  D.add(
    '<linearGradient id="gFaceSh" gradientUnits="userSpaceOnUse" x1="234" y1="0" x2="292" y2="0">'
    '<stop offset="0" stop-color="@skinFaceShadow" stop-opacity=".4"/>'
    '<stop offset=".55" stop-color="@skinFaceShadow" stop-opacity=".12"/>'
    '<stop offset="1" stop-color="@skinFaceShadow" stop-opacity="0"/></linearGradient>',
  );
  D.add(
    '<linearGradient id="gJawSh" gradientUnits="userSpaceOnUse" x1="0" y1="354" x2="0" y2="396">'
    '<stop offset="0" stop-color="@skinFaceShadow" stop-opacity="0"/>'
    '<stop offset="1" stop-color="@skinFaceShadow" stop-opacity=".26"/></linearGradient>',
  );
  rad('gSoft', '@skinSoft', .34);
  rad('gLite', '@skinLight', .6);
  rad('gBlush2', '@skinBlush', .3);
  // gDark (f:181) is never referenced: not ported.
  H += P(FACE, fill: 'url(#gSkin2)', extra: 'id="faceFill"');
  H += '<g clip-path="url(#clipFace)">';
  H += '<rect x="226" y="190" width="70" height="210" fill="url(#gFaceSh)"/>';
  H += '<rect x="226" y="352" width="150" height="48" fill="url(#gJawSh)"/>';
  // hollow under the near cheekbone
  H += E(350, 340, 14, 28, 'url(#gSoft)', 'transform="rotate(18 350 340)" opacity=".5"');
  // forehead
  H += E(322, 238, 36, 22, 'url(#gLite)');
  // near cheekbone
  H += E(343, 311, 15, 9, 'url(#gLite)', 'opacity=".65"');
  // chin
  H += E(298, 382, 11, 6, 'url(#gLite)', 'opacity=".5"');
  // the fringe shades the forehead
  H += P(band(LB.sublist(0, 7), 7, 6), fill: '@hairCastOnSkin', extra: 'opacity=".28"');
  H += P(band(RA, -5, 3), fill: '@hairCastOnSkin', extra: 'opacity=".18"');
  H += '</g>';
  H += P(FACE, stroke: SKL, sw: 1.9, extra: 'id="faceLine"');
  H += '<g id="feat">';
  H +=
      '<g id="blush">${E(254, 326, 17, 12, 'url(#gBlush2)')}${E(345, 327, 21, 13, 'url(#gBlush2)')}</g>';
  // eye sockets
  H +=
      E(268.5, 279.5, 21, 9.5, 'url(#gSoft)', 'opacity=".6"') +
      E(332.5, 279.5, 23, 9.5, 'url(#gSoft)', 'opacity=".6"');
  H +=
      E(268.5, 302, 16, 4.6, 'url(#gSoft)', 'opacity=".32"') +
      E(332.5, 302, 17.5, 4.6, 'url(#gSoft)', 'opacity=".32"');
  D.add(
    '<radialGradient id="gIris" cx=".5" cy=".62" r=".6"><stop offset="0" stop-color="@eyeIrisLight"/>'
    '<stop offset=".55" stop-color="@eyeIris"/><stop offset="1" stop-color="@eyeIrisRim"/>'
    '</radialGradient>',
  );
  D.add(
    '<radialGradient id="gWhite" cx=".5" cy=".5" r=".62"><stop offset="0" stop-color="@eyeWhite"/>'
    '<stop offset=".7" stop-color="@eyeWhiteMid"/><stop offset="1" stop-color="@eyeWhiteEdge"/>'
    '</radialGradient>',
  );
  for (final (s, x) in [('L', '268.5 290) scale(.95 1.06'), ('R', '332.5 290) scale(1.06')]) {
    H +=
        '<g id="eye$s" transform="translate($x)">\n'
        '  <path id="eld$s" fill="@eyeLid" opacity=".28"/>\n'
        '  <path id="ecr$s" fill="none" stroke="@eyeCrease" stroke-width="1.2"/>\n'
        '  <path id="ew$s" fill="url(#gWhite)"/>\n'
        '  <g clip-path="url(#clip$s)"><circle id="etd$s" r="2.5" fill="@eyeTearDuct" opacity=".85"/>\n'
        '  <g id="ir$s"><circle r="7.8" fill="url(#gIris)"/>'
        '<path d="M-6.3 2.4 A6.8 6.8 0 0 0 6.3 2.4 A8.1 8.1 0 0 1 -6.3 2.4 Z" fill="@eyeIrisGlow" opacity=".55"/>'
        '<circle r="7.8" fill="none" stroke="@eyeIrisLine" stroke-width="1.3" opacity=".85"/>'
        '<circle r="3.2" fill="@eyePupil"/><circle cx="2.7" cy="-3.1" r="2.05" fill="@eyeCatchlight"/>'
        '<circle cx="-2.8" cy="2.9" r=".95" fill="@eyeCatchlight" opacity=".7"/></g>\n'
        '  <path id="esh$s" fill="@eyeLidShadow" opacity=".28"/></g>\n'
        '  <path id="eb$s" fill="none" stroke="@eyeLowerLine" stroke-width="1.1" opacity=".7"/>\n'
        '  <path id="el$s" fill="@eyeLash"/>\n'
        '  <path id="ela$s" fill="none" stroke="@eyeLash" stroke-width="1"/>\n'
        '</g>';
  }
  const BROW =
      'M-16 2.2 C-10 -2.4 -2 -4.9 6 -5.3 C11 -5.3 16 -3.2 20.5 1.2 C16 -1.2 11.5 -2.3 7 -2.1 C1 -1.7 -8 1.6 -14.5 5.6 C-16.4 4.8 -17 3.4 -16 2.2 Z';
  const BRH =
      'M-13.5 4.4 L-11.5 0.4 M-10 2.9 L-7.6 -1.5 M-6.2 1.6 L-3.6 -2.6 M-2 0.5 L1 -3.6 M3 -0.6 L6.4 -4.2 M8 -1.6 L12 -3.8 M12.6 -1.4 L16.4 -1.8';
  for (final (s, tr, sc) in [
    ('L', '268 268.5', 'scale(-.92 1)'),
    ('R', '334 268.5', 'scale(1.03 1)'),
  ]) {
    H +=
        '<g id="br$s" transform="translate($tr)"><g${sc.isNotEmpty ? ' transform="$sc"' : ''}>'
        '${P(BROW, fill: '@browFill', extra: 'opacity=".9"')}'
        '${P(BRH, stroke: '@browHair', sw: .9, extra: 'opacity=".45"')}</g></g>';
  }
  // nose: lit from the window side, so its soft shadow falls on the far side
  H += '<g id="nose">';
  H += P(
    'M296.5 280 C294.5 294 292 310 289.5 322 C289 326 289.6 329.5 291 331.5 C292.4 324 294.6 315 296.2 306 C297.4 297 297.6 288 296.5 280 Z',
    fill: '@noseShadow',
    extra: 'opacity=".2"',
  );
  H += P(
    'M300.6 288 C301 300 301 310 300.2 318',
    stroke: '@noseBridgeLight',
    sw: 2.6,
    extra: 'opacity=".28"',
  );
  H += E(300.5, 342, 9, 2.4, '@noseCastShadow', 'opacity=".16"');
  H += E(300.5, 327, 3.8, 3, '@noseTipLight', 'opacity=".55"');
  H += P('M293.6 308 C292.2 316 290 323 288.8 328', stroke: SKL, sw: 1.2, extra: 'opacity=".45"');
  H += P(
    'M288.8 328 C286.6 331 287.6 335.4 291 336.6 C293.4 335 295.4 336.6 296.6 338.4 C299 340.4 303 340.4 305.4 338.2 C308 335.6 312 337.4 314.2 335.4 C317 332.6 316.2 327.6 313.2 325',
    stroke: SKL,
    sw: 1.4,
  );
  H += P(
    'M291.6 336.2 C292.6 334.4 295.2 334.8 296.2 337.2 C294.6 338 292.6 337.6 291.6 336.2 Z',
    fill: '@noseNostril',
    extra: 'opacity=".8"',
  );
  H += P(
    'M305.8 337.6 C306.8 334.6 311 334.2 313 336 C311 338.6 307.6 339 305.8 337.6 Z',
    fill: '@noseNostril',
    extra: 'opacity=".8"',
  );
  H += '</g>';
  // folds from nose to mouth corners show only in a broad smile; the script draws them
  H +=
      '<path id="nlL" fill="none" stroke="@skinFold" stroke-width="1.2"/>'
      '<path id="nlR" fill="none" stroke="@skinFold" stroke-width="1.2"/>';
  H +=
      '<g id="mouth" transform="translate(300 356)">\n'
      '  <ellipse cx="0" cy="-10" rx="3" ry="4.4" fill="url(#gSoft)" opacity=".4"/>\n'
      '  <ellipse id="mch" cx="0" cy="16" rx="13" ry="4" fill="url(#gSoft)" opacity=".55"/>\n'
      '  <path id="mf" fill="@mouthInside"/>\n'
      '  <g clip-path="url(#clipM)"><path id="teeth" fill="@mouthTeeth"/>'
      '<ellipse id="tongue" cx="0" cy="20" rx="9" ry="5" fill="@mouthTongue"/></g>\n'
      '  <path id="lipl" fill="@mouthLowerLip"/><path id="lph" fill="@mouthLipShine" opacity=".6"/>\n'
      '  <path id="lipu" fill="@mouthUpperLip"/>\n'
      '  <path id="ml" fill="none" stroke="@mouthLine" stroke-width="1.4"/>\n'
      '  <path id="mcr" fill="none" stroke="@mouthCorner" stroke-width="1.8" opacity=".3"/>\n'
      '</g>';
  H += '</g>';
  // ------------------------------------------------------------------ hair in front of the face
  H += '<g id="hairFront">';
  final dL =
      '${M(P1)}${cr(LA)}${tips((228, 447), (258, 434), 3, 4.5, 3)}${cr(LB.reversed.toList())}'
      ' L${f1(P1.$1)} ${f1(P1.$2)} Z';
  H += P(dL, fill: HAIR);
  // depth: darker where hair turns under, next to the face
  H += P(band(LB, -9, -3), fill: '@hairShadow', extra: 'opacity=".24"');
  H += P(between(LA, LB, 7, 10), fill: 'url(#gHairSh)', extra: 'opacity=".7"');
  // the shine where hair bends over the top of the head, and a quieter one lower down
  H += P(between(LA, LB, 1, 4), fill: 'url(#gShineL)');
  H += P(between(LA, LB, 5, 8), fill: 'url(#gShineM)');
  // strands: fine dark and light hairs, and a few heavier lines that split the hair into locks
  H += P(SL[0], stroke: HDK, sw: .9, extra: 'opacity=".4"');
  H += P(SL[1], stroke: HDK, sw: 1.8, extra: 'opacity=".26"');
  H += P(SL[2], stroke: HLT, sw: .9, extra: 'opacity=".42"');
  H += P(SL[3], stroke: HHI, sw: 1, extra: 'opacity=".5"');
  H += P(dL, stroke: HLN, sw: 1.9);
  H += '</g>';
  // The near side again, in front of the face, but only above her ear. The cut-out stays fixed to the head while the hair slides
  // under it with the rest of the hair, so the hair always meets the top of the ear cleanly.
  H += '<g clip-path="url(#clipHairTop)"><g id="hairFrontR">$RS</g></g>';
  // (the cut-out for that outline is the hair's own shape plus the width of its outline along the edge next to the face)
  final rim = [for (final (x, y) in RA.sublist(2, 8)) (x - .9, y)];
  D.add(
    '<clipPath id="clipHairR"><path id="hairRclip" d="$dR '
    '${M(RA[2])}${cr(RA.sublist(2, 8))}${L(rim.last)}${cr(rim.reversed.toList())} Z"/></clipPath>',
  );
  H +=
      '<g clip-path="url(#clipFace)"><g clip-path="url(#clipHairR)">'
      '${P('M378.5 271.3 C371.9 271.3 366.2 273.8 362.9 282', stroke: HLN, sw: 1.9)}</g></g>';
  final part = 'M${f1(P0.$1)} ${f1(P0.$2)} C330 186 327 174 ${f1(P1.$1)} ${f1(P1.$2)}';
  H += '<g id="hairPart">${P(part, stroke: '@hairShadow', sw: 1.7, extra: 'opacity=".5"')}</g>';
  return Face(D.join('\n'), back, H, [...SL, ...SR], FACE);
}
