// Mira's office: everything behind and around her that is not her figure.
// buildRoom() returns the defs and markup of the still background, plus the
// few room pieces that move (drawn in the figure's own svg).
//
// A line-for-line port of the Mira handoff's avatar/room.py (2026-11-12;
// original artwork, no third-party art). Colours are references to
// packages/dutiva_design/tokens/mira.json (`@name`, `@name*f` for shade()),
// mapped by source line as in the port spec; everything else (templates,
// number formats, random streams, operation order) is the Python's.
// The Python's names are kept (FACE, TORSO, P(), R()...), so the port reads
// line against line with its source.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'py.dart';

Map<String, String> buildRoom() {
  final D = <String>[], B = <String>[], F = <String>[];
  var seed = 5000;

  String jitR(String d, num amp) {
    seed += 1;
    return jit(d, amp, seed);
  }

  String P(
    String d, {
    String fill = 'none',
    String stroke = 'none',
    num sw = 1.5,
    num amp = 0,
    String extra = '',
  }) =>
      '<path d="${amp != 0 ? jitR(d, amp) : d}" fill="$fill" stroke="$stroke" '
      'stroke-width="${pyStr(sw)}" $extra/>\n';

  String R(
    num x,
    num y,
    num w,
    num h,
    String fill, [
    String stroke = 'none',
    num sw = 1.5,
    num rx = 0,
    String extra = '',
  ]) =>
      '<rect x="${f1(x)}" y="${f1(y)}" width="${f1(w)}" height="${f1(h)}" rx="${pyStr(rx)}" '
      'fill="$fill" stroke="$stroke" stroke-width="${pyStr(sw)}" $extra/>\n';

  // R() with keyword arguments, as the Python calls it.
  String Rk(
    num x,
    num y,
    num w,
    num h,
    String fill, {
    String stroke = 'none',
    num sw = 1.5,
    num rx = 0,
    String extra = '',
  }) => R(x, y, w, h, fill, stroke, sw, rx, extra);

  String E(
    num cx,
    num cy,
    num rx,
    num ry,
    String fill, {
    String stroke = 'none',
    num sw = 1.5,
    String extra = '',
  }) =>
      '<ellipse cx="${f1(cx)}" cy="${f1(cy)}" rx="${f1(rx)}" ry="${f1(ry)}" fill="$fill" '
      'stroke="$stroke" stroke-width="${pyStr(sw)}" $extra/>\n';

  // shade(col, f): the palette computes it; the text keeps the reference.
  String shade(String col, num f) => '$col*${pyStr(f)}';

  void lin(String i, String c0, String c1, [(num, num)? user]) {
    final u = user != null
        ? ' gradientUnits="userSpaceOnUse" x1="0" y1="${pyStr(user.$1)}" x2="0" y2="${pyStr(user.$2)}"'
        : ' x1="0" y1="0" x2="0" y2="1"';
    D.add(
      '<linearGradient id="$i"$u><stop offset="0" stop-color="$c0"/>'
      '<stop offset="1" stop-color="$c1"/></linearGradient>',
    );
  }

  void rad(String i, String col, num a0, [num a1 = 0]) => D.add(
    '<radialGradient id="$i"><stop offset="0" stop-color="$col" stop-opacity="${pyStr(a0)}"/>'
    '<stop offset="1" stop-color="$col" stop-opacity="${pyStr(a1)}"/></radialGradient>',
  );

  double cos(num a) => math.cos(a);
  double sin(num a) => math.sin(a);

  // r:46-48
  const WOOD_L = '@woodLight', WOOD_M = '@woodMid', WOOD_D = '@woodDark';
  const TERRA = '@accentTerracotta', MUST = '@accentMustard';
  const SAGE = '@accentSage', BLUE = '@accentBlue';
  const CHO = '@chairLine', SHW = '@wallHangingShadow';

  // ================================================================== wall
  lin('bWall', '@wallTop', '@wallBottom', (0, 722));
  rad('bGlow', '@windowGlow', 1);
  rad('bLampGlow', '@lampGlow', .5);
  rad('bWallSh', '@wallChairShadow', .3);
  D.add(
    '<radialGradient id="bVig" gradientUnits="userSpaceOnUse" cx="420" cy="330" r="1150">'
    '<stop offset="0" stop-color="@wallVignette" stop-opacity="0"/>'
    '<stop offset=".42" stop-color="@wallVignette" stop-opacity="0"/>'
    '<stop offset="1" stop-color="@wallVignette" stop-opacity=".24"/></radialGradient>',
  );
  B.add(R(-3000, -3000, 6600, 3722, 'url(#bWall)'));
  B.add(E(486, 290, 390, 370, 'url(#bGlow)'));
  B.add(R(-3000, -3000, 6600, 3722, 'url(#bVig)'));
  B.add(E(-8, 398, 150, 150, 'url(#bLampGlow)'));
  B.add(E(722, 548, 112, 112, 'url(#bLampGlow)'));

  // ================================================================== window, right of her
  const GX0 = 407, GX1 = 563, GY0 = 93, GY1 = 461;
  lin('bSky', '@windowSkyTop', '@windowSkyHorizon');
  rad('bSun', '@windowSun', .95);
  D.add(
    '<clipPath id="bcGlass"><rect x="${pyD(GX0)}" y="${pyD(GY0)}" width="${pyD(GX1 - GX0)}" '
    'height="${pyD(GY1 - GY0)}"/></clipPath>',
  );
  B.add('<g clip-path="url(#bcGlass)">');
  B.add(R(GX0, GY0, GX1 - GX0, GY1 - GY0, 'url(#bSky)'));
  B.add(E(534, 196, 86, 86, 'url(#bSun)'));
  B.add(
    P(
      'M424 216 C426 206 438 203 445 210 C451 202 466 205 467 216 C474 217 475 227 467 228 L428 228 C419 228 417 218 424 216 Z',
      fill: '@windowCloud',
      extra: 'opacity=".78"',
    ),
  );
  B.add(
    P(
      'M498 300 C500 293 509 291 514 296 C519 290 530 293 530 301 C535 302 535 309 530 310 L502 310 C495 310 494 302 498 300 Z',
      fill: '@windowCloud',
      extra: 'opacity=".62"',
    ),
  );
  B.add(
    P(
      'M508 138 C510 132 518 131 522 135 C527 130 537 133 537 140 C541 141 541 147 537 148 L512 148 C506 148 505 140 508 138 Z',
      fill: '@windowCloud',
      extra: 'opacity=".5"',
    ),
  );
  B.add(
    P(
      'M407 384 C426 358 448 352 470 364 C490 344 520 336 542 352 C552 346 560 348 563 352 L563 461 L407 461 Z',
      fill: '@windowHillFar',
      amp: .6,
    ),
  );
  for (final (cx, cy, rr_) in [
    (418, 408, 24),
    (448, 398, 27),
    (482, 410, 24),
    (516, 396, 29),
    (552, 408, 25),
  ]) {
    B.add(E(cx, cy, rr_, rr_ * .92, '@windowTrees'));
  }
  B.add(R(407, 408, 156, 53, '@windowTrees'));
  for (final (cx, cy) in [(440, 392), (508, 388), (474, 404), (546, 400)]) {
    B.add(
      P(
        'M${pyD(cx - 7)} ${pyD(cy)} q7 -6 14 0',
        stroke: '@windowTreeMark',
        sw: 1.6,
        extra: 'opacity=".8"',
      ),
    );
  }
  B.add(
    P(
      'M407 442 C416 428 430 426 440 436 C450 422 468 422 478 436 C488 426 504 426 514 438 C524 426 542 426 552 438 C556 434 560 434 563 436 L563 461 L407 461 Z',
      fill: '@windowHillNear',
      amp: .6,
    ),
  );
  B.add(P('M410 461 L466 93 L490 93 L434 461 Z', fill: '@windowSheen', extra: 'opacity=".2"'));
  B.add(P('M496 461 L552 93 L561 93 L505 461 Z', fill: '@windowSheen', extra: 'opacity=".15"'));
  B.add(
    Rk(GX0, GY0, GX1 - GX0, 5, '@windowGlassShade', extra: 'opacity=".22"') +
        Rk(GX0, GY0, 5, GY1 - GY0, '@windowGlassShade', extra: 'opacity=".16"'),
  );
  B.add('</g>');
  const WF = '@windowFrame', WL = '@windowFrameLine';
  B.add(
    '<path d="M398 84 L572 84 L572 470 L398 470 Z M${pyD(GX0)} ${pyD(GY0)} L${pyD(GX0)} ${pyD(GY1)} '
    'L${pyD(GX1)} ${pyD(GY1)} L${pyD(GX1)} ${pyD(GY0)} Z" fill-rule="evenodd" fill="$WF" '
    'stroke="$WL" stroke-width="1.5"/>\n',
  );
  B.add(
    R(482, GY0, 6, GY1 - GY0, WF, WL, 1.2) +
        R(GX0, 371, GX1 - GX0, 6, WF, WL, 1.2) +
        R(482.7, 371.7, 4.6, 4.6, WF),
  );
  B.add(
    P('M394 481 L576 481 L571 489 L399 489 Z', fill: '@windowSillShadow', extra: 'opacity=".4"'),
  );
  B.add(Rk(390, 468, 190, 12, '@windowSill', stroke: WL, sw: 1.5, rx: 3));

  // ================================================================== wall, left of her: a picture, a shelf, and a small print further out
  D.add('<clipPath id="bcArtA"><rect x="112" y="162" width="64" height="82"/></clipPath>');
  B.add(Rk(96, 154, 88, 106, SHW, extra: 'opacity=".3"', rx: 2));
  B.add(Rk(100, 150, 88, 106, WOOD_L, stroke: '@woodFrameLine', sw: 1.5, rx: 2));
  B.add(R(105, 155, 78, 96, '@pictureMat', '@pictureMatLine', 1));
  B.add('<g clip-path="url(#bcArtA)">');
  B.add(R(112, 162, 64, 82, '@picturePaper'));
  B.add(E(157, 187, 10.5, 10.5, '@pictureSun'));
  B.add(
    P(
      'M112 224 C126 200 142 204 154 216 C162 206 170 208 176 214 L176 244 L112 244 Z',
      fill: '@pictureHillFar',
      amp: .5,
    ),
  );
  B.add(
    P(
      'M112 234 C124 220 138 222 150 232 C160 224 170 226 176 232 L176 244 L112 244 Z',
      fill: '@pictureHillMid',
      amp: .5,
    ),
  );
  B.add(
    P('M112 242 C128 230 150 238 176 238 L176 244 L112 244 Z', fill: '@pictureHillNear', amp: .5),
  );
  B.add('</g>');
  B.add(R(112, 162, 64, 82, 'none', '@pictureInnerLine', 1));
  B.add(Rk(31, 180, 50, 66, SHW, extra: 'opacity=".28"', rx: 2));
  B.add(Rk(34, 176, 50, 66, '@pictureMat', stroke: '@printFrameLine', sw: 1.5, rx: 2));
  B.add(R(39, 181, 40, 56, '@printPaper', '@printPaperLine', 1));
  B.add(P('M59 232 C58 218 60 204 59 190', stroke: '@printStem', sw: 1.8, amp: .4));
  for (final (x, y, a) in [(59, 222, -1), (59, 212, 1), (59, 202, -1), (59, 194, 1)]) {
    B.add(
      P(
        'M${pyD(x)} ${pyD(y)} q${pyD(7 * a)} -9 ${pyD(13 * a)} -12 q${pyD(-5 * a)} 8 ${pyD(-13 * a)} 12 Z',
        fill: '@printLeaf',
        stroke: '@printStem',
        sw: 1,
        amp: .3,
      ),
    );
  }
  // shelf
  B.add(P('M92 331 L184 331 L179 341 L88 341 Z', fill: SHW, extra: 'opacity=".3"'));
  B.add(
    P(
      'M108 330 L108 345 M108 345 L119 331 M172 330 L172 345 M172 345 L161 331',
      stroke: '@inkBrown',
      sw: 1.7,
    ),
  );
  B.add(Rk(94, 322, 92, 8.5, '@shelfBoard', stroke: '@shelfBoardLine', sw: 1.4, rx: 1.5));
  B.add(P('M96 324 L184 324', stroke: '@shelfBoardLight', sw: 1.4, extra: 'opacity=".8"'));
  num x = 100;
  for (final (w, h, col, lab) in [
    (8, 40, TERRA, 1),
    (7, 35, MUST, 0),
    (9, 43, '@booksTeal', 1),
    (6, 33, '@booksCream', 0),
  ]) {
    B.add(Rk(x, 322 - h, w, h, col, stroke: shade(col, .68), sw: 1.1, rx: 1));
    if (lab != 0) B.add(R(x + 1.6, 322 - h + 6, w - 3.2, 3.2, shade(col, 1.55)));
    B.add(
      P(
        'M${f1(x + 1.4)} ${f1(322 - 5)} L${f1(x + w - 1.4)} ${f1(322 - 5)}',
        stroke: shade(col, .7),
        sw: 1,
        extra: 'opacity=".7"',
      ),
    );
    x += w + .6;
  }
  B.add(
    '<g transform="rotate(-11 ${f1(x + 1)} 322)">'
    '${Rk(x + 1, 322 - 37, 8, 37, SAGE, stroke: shade(SAGE, .68), sw: 1.1, rx: 1) + R(x + 2.6, 322 - 31, 4.8, 3.2, shade(SAGE, 1.5))}</g>',
  );
  B.add(
    P(
      'M171 306 C181 306 187 318 185 334 C183 350 189 362 185 378',
      stroke: '@shelfPlantStem',
      sw: 1.7,
      amp: .5,
    ),
  );
  for (final (lx, ly, a) in [
    (184, 326, 1),
    (185, 338, -1),
    (186, 350, 1),
    (187, 362, -1),
    (186, 372, 1),
  ]) {
    B.add(
      P(
        'M${pyD(lx)} ${pyD(ly)} q${pyD(5 * a)} -3 ${pyD(9 * a)} 3 q${pyD(-5 * a)} 5 ${pyD(-9 * a)} -3 Z',
        fill: '@shelfPlantLeaf',
        stroke: '@shelfPlantStem',
        sw: .9,
      ),
    );
  }
  for (final (lx, ly, ang, ln) in [
    (168, 304, -150, 17),
    (168, 302, -112, 19),
    (170, 302, -78, 18),
    (172, 304, -38, 17),
    (166, 306, -178, 13),
  ]) {
    final c = cos(radians(ang)), s = sin(radians(ang));
    final tx = lx + c * ln, ty = ly + s * ln;
    final nx = -s * ln * .3, ny = c * ln * .3;
    B.add(
      P(
        'M${f1(lx)} ${f1(ly)} C${f1(lx + c * ln * .3 + nx)} ${f1(ly + s * ln * .3 + ny)} '
        '${f1(lx + c * ln * .75 + nx)} ${f1(ly + s * ln * .75 + ny)} ${f1(tx)} ${f1(ty)} '
        'C${f1(lx + c * ln * .75 - nx)} ${f1(ly + s * ln * .75 - ny)} '
        '${f1(lx + c * ln * .3 - nx)} ${f1(ly + s * ln * .3 - ny)} ${f1(lx)} ${f1(ly)} Z',
        fill: '@shelfPlantLeaf',
        stroke: '@shelfPlantLeafLine',
        sw: 1,
      ),
    );
  }
  B.add(P('M159 306 L179 306 L176 322 L162 322 Z', fill: '@potFill', stroke: '@potLine', sw: 1.2));
  B.add(Rk(157.5, 303.5, 23, 4.5, '@potRim', stroke: '@potLine', sw: 1.1, rx: 1.5));
  B.add(
    P(
      'M150 322 C145 318 145 311 149 309 L149 305 L153 305 L153 309 C157 311 157 318 152 322 Z',
      fill: '@ceramicWhite',
      stroke: '@inkCeramic',
      sw: 1.1,
    ),
  );
  B.add(
    P(
      'M151 305 C150 297 152 292 149 286 M150.5 296 l5 -5 M150.5 292 l-5 -4',
      stroke: '@shelfTwig',
      sw: 1.1,
    ),
  );
  // round mirror, far right (wide screens)
  lin('bMirror', '@mirrorTop', '@mirrorBottom');
  D.add('<clipPath id="bcMir"><circle cx="800" cy="356" r="56"/></clipPath>');
  B.add(E(796, 361, 66, 66, SHW, extra: 'opacity=".28"'));
  B.add(E(800, 356, 64, 64, WOOD_L, stroke: '@woodFrameLine', sw: 1.5));
  B.add(E(800, 356, 56, 56, 'url(#bMirror)', stroke: '@mirrorLine', sw: 1.1));
  B.add(
    '<g clip-path="url(#bcMir)">'
    '${P('M752 420 L806 292 L826 292 L772 420 Z', fill: '@glint', extra: 'opacity=".55"')}'
    '${P('M790 420 L844 292 L851 292 L797 420 Z', fill: '@glint', extra: 'opacity=".4"')}</g>',
  );
  // the chair throws a soft shadow on the wall, away from the window
  B.add(E(250, 500, 190, 210, 'url(#bWallSh)'));

  // ================================================================== baseboard and floor
  B.add(R(-3000, 700, 6600, 23, '@baseboardFill'));
  B.add(
    P('M-3000 700 L3600 700', stroke: '@baseboardLine', sw: 1.4) +
        P('M-3000 705 L3600 705', stroke: '@baseboardGroove', sw: 1.2),
  );
  lin('bFloor', '@floorTop', '@floorBottom', (722, 1060));
  B.add(R(-3000, 722, 6600, 3000, 'url(#bFloor)'));
  B.add(P('M-3000 722.5 L3600 722.5', stroke: '@floorEdgeLine', sw: 2, extra: 'opacity=".6"'));
  B.add(Rk(-3000, 723, 6600, 9, '@floorEdgeShadow', extra: 'opacity=".13"'));
  const ys = [722, 745, 772, 805, 846, 897, 962, 1046, 1160, 1320, 1560];
  final fr_ = PyRandom(3);
  for (var i = 0; i < ys.length - 1; i++) {
    final y0 = ys[i], y1 = ys[i + 1];
    final per = 250 + i * 46;
    num x = -1500 + fr_.uniform(0, per);
    while (x < 2100) {
      final ln = per * fr_.uniform(.75, 1.25);
      if (fr_.random() < .34) {
        B.add(
          Rk(
            x,
            y0,
            ln,
            y1 - y0,
            fr_.choice(['@floorPlankLight', '@floorPlankDark', '@floorPlankWarm']),
            extra: 'opacity="${pyFixed(fr_.uniform(.1, .22), 2)}"',
          ),
        );
      }
      B.add(
        P(
          'M${f1(x)} ${f1(y0 + 1)} L${f1(x)} ${f1(y1 - 1)}',
          stroke: '@floorJoint',
          sw: 1.2,
          extra: 'opacity=".7"',
        ),
      );
      x += ln;
    }
    if (i != 0) {
      B.add(
        P(
          'M-3000 ${pyD(y0)} L3600 ${pyD(y0)}',
          stroke: '@floorRowLine',
          sw: 1.3,
          extra: 'opacity=".75"',
        ),
      );
    }
  }

  // ================================================================== rug
  const RC = 300, RY = 858;
  B.add(E(RC, RY + 4, 386, 70, '@rugShadow', extra: 'opacity=".28"'));
  for (final a in [for (var a = -24; a < 25; a += 4) a, for (var a = 156; a < 205; a += 4) a]) {
    final c = cos(radians(a)), s = sin(radians(a));
    B.add(
      P(
        'M${f1(RC + c * 378)} ${f1(RY + s * 64)} L${f1(RC + c * 394)} ${f1(RY + s * 69)}',
        stroke: '@rugFringe',
        sw: 2.6,
      ),
    );
  }
  B.add(E(RC, RY, 380, 66, '@rugBase'));
  B.add(E(RC, RY, 364, 60, 'none', stroke: '@rugBorder', sw: 9));
  B.add(E(RC, RY, 352, 55.5, 'none', stroke: '@rugBorderLight', sw: 2.6));
  B.add(E(RC, RY, 347, 54, '@rugField'));
  B.add(
    E(
      RC,
      RY,
      322,
      46.5,
      'none',
      stroke: '@rugDashes',
      sw: 5.5,
      extra: 'stroke-dasharray="15 11" stroke-linecap="butt"',
    ),
  );
  B.add(E(RC, RY, 300, 40.5, 'none', stroke: '@rugRingLine', sw: 1.6));
  B.add(E(RC, RY, 286, 37, '@rugCentre', extra: 'opacity=".85"'));
  B.add(E(RC, RY, 286, 37, 'none', stroke: '@rugDots', sw: 3, extra: 'stroke-dasharray="2 12"'));

  // sunlight from the window, lying across floor and rug
  String q(num s, num t) {
    final ax = 404 + 164 * s, ay = 738;
    final bx = 286 + 190 * s, by = 902;
    return '${f1(ax + (bx - ax) * t)} ${f1(ay + (by - ay) * t)}';
  }

  for (final (s0, s1) in [(0, .47), (.53, 1)]) {
    for (final (t0, t1) in [(0, .72), (.77, 1)]) {
      B.add(
        P(
          'M${q(s0, t0)} L${q(s1, t0)} L${q(s1, t1)} L${q(s0, t1)} Z',
          fill: '@windowSunPatch',
          extra: 'opacity=".52"',
        ),
      );
    }
  }

  // ================================================================== curtains: they run from above the view down to the floor
  const CU = '@curtainFill', CUL = '@curtainLine', CUS = '@curtainFold';

  String curtain(num x0, num x1, num b0, num b1, {num y0 = -700, num y1 = 704}) {
    const n = 4;
    final w = (b1 - b0) / n;
    var hem = '';
    num x = b1;
    for (var i = 0; i < n; i++) {
      hem += ' Q${f1(x - w / 2)} ${f1(y1 + (i % 2 == 0 ? 7 : -4))} ${f1(x - w)} ${f1(y1)}';
      x -= w;
    }
    final d =
        'M${f1(x0)} ${f1(y0)} L${f1(x1)} ${f1(y0)} L${f1(x1)} 300 C${f1(x1 + 1)} 480 '
        '${f1(b1 - 1)} 600 ${f1(b1)} ${f1(y1)}$hem C${f1(b0 + 1)} 600 ${f1(x0 - 1)} 480 '
        '${f1(x0)} 300 Z';
    var o = P(d, fill: CU, stroke: CUL, sw: 1.4);
    for (var k = 0; k < n; k++) {
      // soft shadow inside every other fold
      if (k % 2 == 0) {
        final xa = x0 + (x1 - x0) * (k + .5) / n;
        final xb = b0 + (b1 - b0) * (k + .5) / n;
        o += P(
          'M${f1(xa)} ${f1(y0)} L${f1(xa)} 300 C${f1(xa)} 480 ${f1(xb)} 600 ${f1(xb)} ${f1(y1 - 6)}',
          stroke: CUS,
          sw: (b1 - b0) / n * .62,
          extra: 'opacity=".4" stroke-linecap="butt"',
        );
      }
    }
    for (var k = 1; k < n; k++) {
      final xa = x0 + (x1 - x0) * k / n;
      final xb = b0 + (b1 - b0) * k / n;
      o += P(
        'M${f1(xa)} ${f1(y0)} L${f1(xa)} 300 C${f1(xa)} 480 ${f1(xb)} 600 ${f1(xb)} ${f1(y1 - 2)}',
        stroke: CUL,
        sw: 1.1,
        extra: 'opacity=".55"',
      );
    }
    o += P(
      'M${f1(b0 + 3)} ${f1(y1 - 12)} L${f1(b1 - 3)} ${f1(y1 - 12)}',
      stroke: CUL,
      sw: 1,
      extra: 'opacity=".6"',
    );
    return o;
  }

  B.add(curtain(366, 420, 362, 427));
  B.add(curtain(550, 604, 543, 608));

  // ================================================================== floor lamp, far left
  lin('bShade', '@lampShadeTop', '@lampShadeBottom');
  rad('bSh', '@floorShadow', .46);
  B.add(E(-8, 736, 56, 7, 'url(#bSh)'));
  B.add(
    P('M-8 452 L-8 726', stroke: '@lampPoleDark', sw: 5, extra: 'opacity=".9"') +
        P('M-8 452 L-8 726', stroke: '@lampPole', sw: 3),
  );
  for (final xf in [-42, 24]) {
    B.add(
      P('M-8 452 L${pyD(xf)} 738', stroke: WOOD_D, sw: 6) +
          P('M-8 452 L${pyD(xf)} 738', stroke: '@woodWarm', sw: 3.6),
    );
  }
  B.add(P('M-8 420 L-8 456', stroke: '@lampNeck', sw: 4));
  B.add(Rk(-13, 448, 10, 9, '@brassSwitch', stroke: '@brassLine', sw: 1.1, rx: 2));
  B.add(
    P(
      'M-31 352 L15 352 L27 420 L-43 420 Z',
      fill: 'url(#bShade)',
      stroke: '@lampShadeLine',
      sw: 1.5,
    ),
  );
  B.add(P('M-30 357 L14 357 M-41 414 L25 414', stroke: '@lampShadeBand', sw: 1.3));

  // ================================================================== bookcase, further left (wide screens)
  final rr = PyRandom(11);
  const BX0 = -312, BX1 = -124, BY0 = 232, BY1 = 724;
  B.add(Rk(BX0 - 5, BY0 + 8, BX1 - BX0, BY1 - BY0 - 8, SHW, extra: 'opacity=".25"'));
  B.add(Rk(BX0, BY0, BX1 - BX0, BY1 - BY0, '@woodWarm', stroke: WOOD_D, sw: 1.6, rx: 2));
  const PAL = [
    TERRA,
    MUST,
    SAGE,
    BLUE,
    '@booksPaper',
    '@booksPlum',
    '@booksSlate',
    '@booksBlush',
    '@booksGreen',
    '@booksSand',
  ];
  const nshelf = 5;
  const sh = (BY1 - BY0 - 8) / nshelf;
  for (var i = 0; i < nshelf; i++) {
    final top = BY0 + 8 + i * sh;
    final bot = top + sh - 8;
    B.add(R(BX0 + 8, top, BX1 - BX0 - 16, bot - top, '@bookcaseBack'));
    B.add(Rk(BX0 + 8, top, BX1 - BX0 - 16, 7, '@bookcaseShelfShadow', extra: 'opacity=".45"'));
    num x = BX0 + 11;
    const lim = BX1 - 11;
    final ih = bot - top;
    while (x < lim - 9) {
      final k = rr.random();
      if (k < .12 && lim - x > 40) {
        // a flat stack with something on it
        final sw_ = rr.uniform(30, 38);
        num y = bot;
        for (var j = 0, nj = rr.choice([2, 3]); j < nj; j++) {
          final hh = rr.uniform(6, 8.5);
          final col = rr.choice(PAL);
          B.add(
            Rk(
              x + rr.uniform(0, 3),
              y - hh,
              sw_ - rr.uniform(0, 4),
              hh,
              col,
              stroke: shade(col, .68),
              sw: 1,
              rx: 1,
            ),
          );
          y -= hh;
        }
        if (rr.random() < .7) {
          B.add(
            P(
              'M${f1(x + sw_ / 2 - 4)} ${f1(y)} l8 0 l2 -12 l-12 0 Z',
              fill: '@potFill',
              stroke: '@potLine',
              sw: 1,
            ),
          );
          for (final a in [-50, -90, -130]) {
            final c = cos(radians(a)), s = sin(radians(a));
            B.add(
              P(
                'M${f1(x + sw_ / 2)} ${f1(y - 12)} q${f1(c * 4 - s * 4)} ${f1(s * 4 + c * 4)} '
                '${f1(c * 13)} ${f1(s * 13)}',
                stroke: '@inkGreen',
                sw: 2.4,
              ),
            );
          }
        }
        x += sw_ + 3;
      } else if (k < .2 && lim - x > 26) {
        // a gap with a small object
        final cx = x + 11;
        B.add(
          P(
            'M${f1(cx - 5)} ${f1(bot)} C${f1(cx - 11)} ${f1(bot - 8)} ${f1(cx - 9)} ${f1(bot - 20)} '
            '${f1(cx - 3)} ${f1(bot - 22)} L${f1(cx + 3)} ${f1(bot - 22)} C${f1(cx + 9)} '
            '${f1(bot - 20)} ${f1(cx + 11)} ${f1(bot - 8)} ${f1(cx + 5)} ${f1(bot)} Z',
            fill: rr.choice(['@ceramicCream', '@accentSage', '@booksBlush']),
            stroke: '@inkBrown',
            sw: 1,
          ),
        );
        x += 25;
      } else {
        final w = rr.uniform(8, 14);
        final h = ih * rr.uniform(.56, .86);
        final col = rr.choice(PAL);
        final lean = rr.random() < .1 && lim - x > 30;
        var b = Rk(x, bot - h, w, h, col, stroke: shade(col, .66), sw: 1.1, rx: 1);
        if (rr.random() < .55) b += R(x + 1.6, bot - h + 7, w - 3.2, 4, shade(col, 1.5));
        if (rr.random() < .4) {
          b += P(
            'M${f1(x + 1.4)} ${f1(bot - 7)} L${f1(x + w - 1.4)} ${f1(bot - 7)}',
            stroke: shade(col, .66),
            sw: 1,
          );
        }
        if (lean) {
          B.add('<g transform="rotate(-9 ${f1(x)} ${f1(bot)})">$b</g>');
          x += w + 8;
        } else {
          B.add(b);
          x += w + .5;
        }
      }
    }
  }
  for (var i = 1; i < nshelf; i++) {
    final yb = BY0 + 8 + i * sh - 8;
    B.add(R(BX0 + 4, yb, BX1 - BX0 - 8, 8, '@bookcaseShelf', WOOD_D, 1.2));
  }
  B.add(R(BX0 + 2, BY1 - 9, BX1 - BX0 - 4, 9, '@bookcasePlinth', WOOD_D, 1.2));

  // ================================================================== sideboard and lamp, further right (wide screens)
  B.add(E(774, 742, 128, 9, 'url(#bSh)'));
  for (final xl in [676, 866]) {
    B.add(
      P(
        'M${pyD(xl)} 706 L${pyD(xl + 12)} 706 L${pyD(xl + 9)} 742 L${pyD(xl + 3)} 742 Z',
        fill: WOOD_M,
        stroke: WOOD_D,
        sw: 1.3,
      ),
    );
  }
  B.add(Rk(660, 608, 228, 100, '@sideboardBody', stroke: WOOD_D, sw: 1.6, rx: 4));
  B.add(Rk(656, 602, 236, 10, '@sideboardTop', stroke: WOOD_D, sw: 1.5, rx: 3));
  for (final xd in [668, 742, 816]) {
    B.add(Rk(xd, 620, 66, 80, '@woodWarm', stroke: '@sideboardDrawerLine', sw: 1.2, rx: 2));
    B.add(
      E(xd + (xd < 800 ? 58 : 8), 660, 2.6, 2.6, '@brassFill', stroke: '@brassKnobLine', sw: .8),
    );
  }
  B.add(
    P(
      'M708 602 C698 596 698 582 706 574 L706 566 L738 566 L738 574 C746 582 746 596 736 602 Z',
      fill: SAGE,
      stroke: '@inkGreen',
      sw: 1.3,
    ),
  );
  B.add(
    P(
      'M700 514 L744 514 L756 566 L688 566 Z',
      fill: 'url(#bShade)',
      stroke: '@lampShadeLine',
      sw: 1.5,
    ),
  );
  num y = 602;
  for (final (w, h, col) in [(58, 8, BLUE), (52, 7, '@booksPaper'), (46, 8, TERRA)]) {
    B.add(Rk(786 + (58 - w) / 2, y - h, w, h, col, stroke: shade(col, .68), sw: 1, rx: 1));
    y -= h;
  }
  B.add(
    P(
      'M800 ${f1(y)} C796 ${f1(y - 8)} 800 ${f1(y - 13)} 806 ${f1(y - 13)} L822 ${f1(y - 13)} '
      'C828 ${f1(y - 13)} 832 ${f1(y - 8)} 828 ${f1(y)} Z',
      fill: '@ceramicWhite',
      stroke: '@inkCeramic',
      sw: 1.1,
    ),
  );

  // ================================================================== shadows on the floor
  B.add(E(300, 846, 214, 27, 'url(#bSh)'));
  B.add(E(74, 844, 70, 10, 'url(#bSh)'));
  B.add(E(552, 838, 62, 11, 'url(#bSh)'));

  // ================================================================== side table with her mug and the tissues
  for (final (a, b_, c, d_) in [(29, 40, 30, 24), (108, 119, 124, 118)]) {
    B.add(
      P(
        'M${pyD(a)} 688 L${pyD(b_)} 688 L${pyD(c)} 842 L${pyD(d_)} 842 Z',
        fill: WOOD_M,
        stroke: WOOD_D,
        sw: 1.3,
      ),
    );
  }
  B.add(
    P(
      'M33 690 L28 838 M111 690 L120 838',
      stroke: '@sideTableLegLight',
      sw: 1.6,
      extra: 'opacity=".7"',
    ),
  );
  B.add(Rk(30, 764, 88, 7, '@woodWarm', stroke: WOOD_D, sw: 1.2, rx: 2));
  B.add(
    Rk(44, 757, 56, 4, BLUE, stroke: shade(BLUE, .68), sw: 1, rx: 1) +
        Rk(48, 752.6, 50, 4.4, '@booksPaper', stroke: '@inkCeramic', sw: 1, rx: 1),
  );
  B.add(Rk(14, 686, 120, 5, '@woodDark', extra: 'opacity=".45"'));
  B.add(Rk(8, 672, 132, 14, '@sideTableTop', stroke: WOOD_D, sw: 1.6, rx: 6));
  B.add(P('M16 676 L132 676', stroke: '@sideTableTopLight', sw: 1.6, extra: 'opacity=".8"'));
  B.add(P('M84 648 Q99 649 97 659 Q95 669 82 666', stroke: '@mugLine', sw: 2.2));
  B.add(P('M50 640 L86 640 L83 672 L53 672 Z', fill: '@mugFill', stroke: '@mugLine', sw: 1.6));
  B.add(P('M51.3 652 L84.8 652 L84.2 659 L51.9 659 Z', fill: TERRA, extra: 'opacity=".85"'));
  B.add(P('M56 644 L57.5 668', stroke: '@glint', sw: 2.2, extra: 'opacity=".8"'));
  B.add(Rk(96, 650, 36, 22, '@tissuesBox', stroke: '@tissuesBoxLine', sw: 1.5, rx: 2));
  for (final (dx, dy) in [(103, 657), (111, 664), (119, 657), (126, 664), (103, 667), (119, 667)]) {
    B.add(E(dx, dy, 1.3, 1.3, '@tissuesDots'));
  }
  B.add(
    P(
      'M106 650 C103 640 110 634 115 642 C119 633 126 640 122 650 Z',
      fill: '@tissuesTissue',
      stroke: '@tissuesTissueLine',
      sw: 1.2,
    ),
  );

  // ================================================================== basket for the big plant (its leaves move, so they are drawn with the figure)
  const BSK = 'M508 756 L590 756 L581 830 Q549 842 517 830 Z';
  B.add(P(BSK, fill: '@basketFill', stroke: '@basketLine', sw: 1.6));
  D.add('<clipPath id="bcBasket"><path d="$BSK"/></clipPath>');
  var wv = '';
  var row = 0;
  for (var y = 766; y < 836; y += 11, row++) {
    for (var k = -1; k < 9; k++) {
      final x0 = 506 + k * 11 + (row % 2 != 0 ? 5.5 : 0);
      wv += P(
        'M${f1(x0)} ${pyD(y + 3)} l5.5 -6 l5.5 6',
        stroke: '@basketWeave',
        sw: 1.5,
        extra: 'opacity=".75"',
      );
    }
  }
  B.add(
    '<g clip-path="url(#bcBasket)">$wv'
    '${P('M508 756 L524 756 L531 836 L517 830 Z', fill: '@basketShade', extra: 'opacity=".16"')}</g>',
  );
  B.add(Rk(503, 748, 92, 11, '@basketRim', stroke: '@basketLine', sw: 1.5, rx: 5));
  B.add(P('M509 752 L589 752', stroke: '@basketRimLight', sw: 1.6, extra: 'opacity=".8"'));

  // ================================================================== armchair
  lin('bChair', '@chairTop', '@chairBottom');
  lin('bChairD', '@chairDarkTop', '@chairDarkBottom');
  lin('bChairIn', '@chairInnerTop', '@chairInnerBottom');
  rad('bChairSh', '@chairHerShadow', .55);
  lin('bThrow', '@throwTop', '@throwBottom');
  for (final m in [0, 1]) {
    num f(num v) => m != 0 ? 600 - v : v;
    B.add(
      P(
        'M${pyD(f(198))} 712 L${pyD(f(210))} 712 L${pyD(f(205))} 800 L${pyD(f(199))} 800 Z',
        fill: '@chairBackLeg',
        stroke: '@chairBackLegLine',
        sw: 1.2,
      ),
    );
    B.add(
      P(
        'M${pyD(f(158))} 706 L${pyD(f(178))} 706 L${pyD(f(161))} 842 L${pyD(f(152))} 842 Z',
        fill: WOOD_M,
        stroke: '@chairLegLine',
        sw: 1.5,
      ),
    );
    B.add(
      P(
        'M${pyD(f(163))} 712 L${pyD(f(156))} 834',
        stroke: '@chairLegLight',
        sw: 2,
        extra: 'opacity=".75"',
      ),
    );
    B.add(
      P(
        'M${f1(f(152.8))} 831 L${f1(f(162.4))} 831 L${pyD(f(161))} 842 L${pyD(f(152))} 842 Z',
        fill: '@brassFill',
        stroke: '@brassLine',
        sw: 1,
      ),
    );
  }
  B.add(
    P(
      'M150 640 L150 400 C150 350 196 328 300 328 C404 328 450 350 450 400 L450 640 Z',
      fill: 'url(#bChair)',
      stroke: CHO,
      sw: 2.2,
    ),
  );
  B.add(
    P(
      'M178 624 L178 410 C178 374 216 356 300 356 C384 356 422 374 422 410 L422 624 Z',
      fill: 'url(#bChairIn)',
      stroke: '@chairInnerLine',
      sw: 1.4,
      extra: 'stroke-opacity=".55"',
    ),
  );
  B.add(
    P(
      'M188 366 C222 346 260 340 300 340 C340 340 378 346 412 366',
      stroke: '@chairSheen',
      sw: 3,
      extra: 'opacity=".5"',
    ),
  );
  B.add(
    P('M164 414 L164 610', stroke: '@chairSideShade', sw: 7, extra: 'opacity=".22"') +
        P('M437 414 L437 610', stroke: '@chairSideLight', sw: 4, extra: 'opacity=".32"'),
  );
  B.add(E(300, 498, 126, 156, 'url(#bChairSh)'));
  B.add(
    P(
      'M166 626 C166 612 180 606 196 606 L404 606 C420 606 434 612 434 626 L434 676 L166 676 Z',
      fill: '@chairSeat',
      stroke: CHO,
      sw: 2,
    ),
  );
  B.add(P('M192 613 L408 613', stroke: '@chairSeatLight', sw: 3, extra: 'opacity=".6"'));
  B.add(P('M170 664 L430 664', stroke: '@chairInnerLine', sw: 5, extra: 'opacity=".22"'));
  B.add(
    P(
      'M146 668 L454 668 C460 668 462 674 462 680 L462 700 C462 708 456 712 450 712 L150 712 C144 712 138 708 138 700 L138 680 C138 674 140 668 146 668 Z',
      fill: 'url(#bChairD)',
      stroke: CHO,
      sw: 2.2,
    ),
  );
  B.add(P('M196 704 L404 704', stroke: '@chairLine', sw: 1.4, extra: 'opacity=".5"'));
  const ARM =
      'M112 560 C112 532 130 518 150 518 C170 518 188 532 188 560 L188 700 C188 708 182 712 176 712 L124 712 C118 712 112 708 112 700 Z';
  for (final d_ in [ARM, mir(ARM)]) {
    B.add(P(d_, fill: 'url(#bChairD)', stroke: CHO, sw: 2.2));
  }
  const HL = 'M124 556 C124 542 136 532 150 532 C164 532 176 542 176 556';
  B.add(
    P(HL, stroke: '@chairArmLight', sw: 2.5, extra: 'opacity=".8"') +
        P(mir(HL), stroke: '@chairArmLight', sw: 2.5, extra: 'opacity=".8"'),
  );
  B.add(
    P('M121 566 L121 698', stroke: '@chairArmShade', sw: 5, extra: 'opacity=".2"') +
        P('M421 566 L421 698', stroke: '@chairArmShade', sw: 5, extra: 'opacity=".2"'),
  );
  B.add(
    P('M180 570 L180 698', stroke: '@chairSheen', sw: 2.5, extra: 'opacity=".3"') +
        P('M480 570 L480 698', stroke: '@chairSheen', sw: 2.5, extra: 'opacity=".3"'),
  );
  // a throw, folded in half and laid over the arm nearest the window
  for (var k = 0; k < 8; k++) {
    final xf = 431 + k * 5.5;
    B.add(
      P('M${f1(xf)} 612 L${f1(xf + (k % 2 != 0 ? .7 : -.7))} 621', stroke: '@throwFringe', sw: 2.2),
    );
  }
  B.add(
    P('M428 598 L472 598 L472 613 L428 613 Z', fill: '@throwFold', stroke: '@throwLine', sw: 1.4),
  );
  const TH = 'M425 604 L425 537 C426 522 437 513 450 513 C463 513 474 522 475 537 L475 604 Z';
  D.add('<clipPath id="bcThrow"><path d="$TH"/></clipPath>');
  B.add(P(TH, fill: 'url(#bThrow)', stroke: '@throwLine', sw: 1.5));
  B.add('<g clip-path="url(#bcThrow)">');
  for (final (yy, col, w_) in [(552, TERRA, 4), (560, MUST, 2), (582, TERRA, 4), (590, MUST, 2)]) {
    B.add(
      P(
        'M420 ${pyD(yy)} L480 ${pyD(yy)}',
        stroke: col,
        sw: w_,
        extra: 'opacity=".8" stroke-linecap="butt"',
      ),
    );
  }
  B.add(
    P(
      'M425 604 L425 537 C426 522 437 513 450 513 L450 521 C440 521 434 528 433 539 L433 604 Z',
      fill: '@throwShade',
      extra: 'opacity=".22"',
    ),
  );
  B.add(P('M427 538 C436 533 464 533 473 538', stroke: '@throwCrease', sw: 1.3));
  B.add('</g>');

  // ================================================================== pieces that move: shadow of her lap on the seat, the big plant's leaves, steam
  final kfg = D.length;
  rad('gSeatSh', '@chairSeatShadow', .55);
  F.add(
    '<ellipse id="seatSh" cx="300" cy="676" rx="122" ry="27" fill="url(#gSeatSh)" opacity=".3"/>\n',
  );
  lin('gLeafA', '@plantLeafALight', '@plantLeafADark');
  lin('gLeafB', '@plantLeafBLight', '@plantLeafBDark');
  F.add('<g id="plant">');
  const STEM = 'M549 752 C545 680 553 600 552 452';
  F.add(P(STEM, stroke: '@plantLine', sw: 4.2));
  F.add(P(STEM, stroke: '@plantStemLight', sw: 1.4, extra: 'opacity=".7"'));
  // (attach y, angle in degrees, length, half-width, droop, fill): leaves reach towards the window
  const leaves = [
    (716, 18, 56, 18, .10, 'gLeafB'), (706, -150, 44, 16, -.08, 'gLeafA'), //
    (668, 6, 74, 22, .10, 'gLeafA'), (652, -166, 48, 17, -.06, 'gLeafB'),
    (610, -10, 82, 24, .09, 'gLeafB'), (596, -172, 48, 17, -.05, 'gLeafA'),
    (552, -18, 86, 25, .08, 'gLeafA'), (540, -160, 52, 18, -.06, 'gLeafB'),
    (500, -32, 80, 23, .07, 'gLeafB'), (492, -150, 56, 19, -.07, 'gLeafA'),
    (462, -84, 70, 21, .05, 'gLeafA'),
  ];

  double stem_x(num y) {
    var lo = 0.0, hi = 1.0;
    for (var i = 0; i < 30; i++) {
      final t = (lo + hi) / 2;
      final yy =
          math.pow(1 - t, 3) * 752 +
          3 * math.pow(1 - t, 2) * t * 680 +
          3 * (1 - t) * t * t * 600 +
          math.pow(t, 3) * 452;
      if (yy > y) {
        lo = t;
      } else {
        hi = t;
      }
    }
    final t = (lo + hi) / 2;
    return math.pow(1 - t, 3) * 549 +
        3 * math.pow(1 - t, 2) * t * 545 +
        3 * (1 - t) * t * t * 553 +
        math.pow(t, 3) * 552;
  }

  for (final (ly, ang, ln, hw, dr, fl) in leaves) {
    final lx = stem_x(ly);
    final c = cos(radians(ang)), s = sin(radians(ang));
    final nx = -s, ny = c;
    // the half of the leaf turned away from the window is darker
    final sg = (nx * -.35 + ny * .94) >= 0 ? 1 : -1;
    // leaf base, at the end of a short stalk
    final bx = lx + c * 7, by = ly + s * 7;
    // which way is down for this leaf
    final dsg = ny >= 0 ? 1 : -1;

    String pt(num a, num l) {
      // the leaf bends down along its length
      l = l + dsg * dr.abs() * a * a / ln * 3.2;
      return '${f1(bx + c * a + nx * l)} ${f1(by + s * a + ny * l)}';
    }

    final full =
        'M${pt(0, 0)} C${pt(ln * .14, hw * 1.08)} ${pt(ln * .64, hw)} ${pt(ln, 0)} '
        'C${pt(ln * .64, -hw)} ${pt(ln * .14, -hw * 1.08)} ${pt(0, 0)} Z';
    final half =
        'M${pt(0, 0)} C${pt(ln * .14, sg * hw * 1.08)} ${pt(ln * .64, sg * hw)} ${pt(ln, 0)} '
        'Q${pt(ln * .5, 0)} ${pt(0, 0)} Z';
    F.add(P('M${f1(lx)} ${f1(ly)} L${pt(0, 0)}', stroke: '@plantLine', sw: 2.4));
    F.add(P(full, fill: 'url(#$fl)', stroke: '@plantLine', sw: 1.5));
    F.add(P(half, fill: '@plantHalfShade', extra: 'opacity=".22"'));
    F.add(
      P(
        'M${pt(2, 0)} Q${pt(ln * .5, 0)} ${pt(ln * .94, 0)}',
        stroke: '@plantLine',
        sw: 1.2,
        extra: 'opacity=".75"',
      ),
    );
    for (final a in [.26, .46, .66]) {
      F.add(
        P(
          'M${pt(ln * a, 0)} L${pt(ln * (a + .14), hw * .64 * (1.05 - a * .5))} '
          'M${pt(ln * a, 0)} L${pt(ln * (a + .14), -hw * .64 * (1.05 - a * .5))}',
          stroke: '@plantLine',
          sw: .9,
          extra: 'opacity=".4"',
        ),
      );
    }
    F.add(
      P(
        'M${pt(ln * .2, -sg * hw * .56)} Q${pt(ln * .5, -sg * hw * .74)} ${pt(ln * .8, -sg * hw * .36)}',
        stroke: '@plantSheen',
        sw: 1.6,
        extra: 'opacity=".5"',
      ),
    );
  }
  F.add(
    P(
      'M552 452 C549 436 554 424 551 410 C560 422 561 440 552 452 Z',
      fill: '@plantBud',
      stroke: '@plantBudLine',
      sw: 1.3,
    ),
  );
  F.add('</g>\n');
  F.add(
    '<g id="steam" fill="none" stroke="@mugSteam" stroke-width="2.5">'
    '<path d="M61 632 q-6 -10 0 -18 q6 -8 0 -18"/><path d="M76 632 q-6 -10 0 -18 q6 -8 0 -18"/>'
    '</g>\n',
  );

  return {
    'defs': '<defs>\n${D.sublist(0, kfg).join('\n')}\n</defs>',
    'bg': B.join(),
    'fg': F.join(),
    'fgdefs': D.sublist(kfg).join('\n'),
  };
}
