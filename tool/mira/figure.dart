// Mira's figure and the assembly of her two drawings: svg#bg (the still room)
// and svg#art (the figure, with the three moving room pieces).
//
// A line-for-line port of the Mira handoff's avatar/build.py (2026-11-12;
// original artwork, no third-party art), lines 8 to 191: the page shell,
// ui.html and the scripts are not ported. Colours are references to
// packages/dutiva_design/tokens/mira.json, mapped by source line as in the
// port spec. Not ported, because nothing references them: SKO, CHO, HRO,
// WOOD, WOODO, mirror(), both(), and twelve of the fourteen static gradients
// (only gTop and gShadow are used).
// The Python's names are kept (FACE, TORSO, P(), R()...), so the port reads
// line against line with its source.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'face.dart';
import 'py.dart';
import 'room.dart';

/// The two drawings as SVG text (colours as `@name` references), and what
/// the scene builder needs to know about them.
class Drawings {
  const Drawings(this.room, this.figure, this.strands, this.faceOutline);

  /// svg#bg.
  final String room;

  /// svg#art.
  final String figure;

  /// The hair strand path strings: fine detail.
  final List<String> strands;

  /// The face outline (`FACE`), the jaw's input.
  final String faceOutline;
}

Drawings buildDrawings() {
  var n = 0;
  String P(
    String d, {
    String fill = 'none',
    String stroke = 'none',
    num sw = 2,
    num amp = .5,
    String extra = '',
  }) {
    n += 1;
    return '<path d="${amp != 0 ? jit(d, amp, n) : d}" fill="$fill" stroke="$stroke" '
        'stroke-width="${pyStr(sw)}" $extra/>\n';
  }

  final S = <String>[];
  void A(String s) => S.add(s);
  // b:32, b:33: skin line; cardigan line, trouser line
  const SKL = '@skinLine';
  const CGO = '@cardiganLine', TRO = '@trousersLine';

  var DEFS =
      '<defs>\n'
      '<clipPath id="clipL"><path id="ecL"/></clipPath><clipPath id="clipR"><path id="ecR"/></clipPath><clipPath id="clipM"><path id="mc"/></clipPath>\n'
      '<linearGradient id="gTop" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="@topLight"/><stop offset="1" stop-color="@topDark"/></linearGradient>\n'
      '<radialGradient id="gShadow"><stop offset="0" stop-color="@floorHerShadow" stop-opacity=".45"/><stop offset="1" stop-color="@floorHerShadow" stop-opacity="0"/></radialGradient>\n'
      '</defs>';

  (double, double, double) tpt((num, num) Pn, (num, num) C, num r) {
    final dx = Pn.$1 - C.$1, dy = Pn.$2 - C.$2;
    // math.hypot of half-integers: the squares and their sum are exact, so
    // sqrt rounds as hypot does.
    final d = math.sqrt(dx * dx + dy * dy);
    final phi = math.acos(r / d);
    final base = math.atan2(dy, dx);
    final pts = [
      for (final a in [base + phi, base - phi]) (C.$1 + r * math.cos(a), C.$2 + r * math.sin(a), a),
    ];
    // min(pts, key=y): the first of equal minima
    return pts[1].$2 < pts[0].$2 ? pts[1] : pts[0];
  }

  // shoulders are true circles centred on the arm joints, so an arm can pivot there without a seam
  const RSH = 19;
  const CL = (236, 390), CR = (366, 389);
  const NL = (270.5, 349), NR = (323.5, 349);
  final TL = tpt(NL, CL, RSH), TR = tpt(NR, CR, RSH);
  final aL = radians(75), aR = radians(105);
  final AL = (CL.$1 + RSH * math.cos(aL), CL.$2 + RSH * math.sin(aL));
  final ARp = (CR.$1 + RSH * math.cos(aR), CR.$2 + RSH * math.sin(aR));
  final lgL = degrees(TL.$3 - aL) % 360 > 180 ? 1 : 0;
  final lgR = degrees(aR - TR.$3) % 360 > 180 ? 1 : 0;
  final TORSO =
      'M${f1(NL.$1)} ${f1(NL.$2)} L${f1(TL.$1)} ${f1(TL.$2)} A${pyD(RSH)} ${pyD(RSH)} 0 ${pyD(lgL)} 0 '
      '${f1(AL.$1)} ${f1(AL.$2)} C241 440 246 470 247 500 C247 540 241 585 231 618 Q300 634 373 618 '
      'C363 585 353 540 353 500 C353 470 360.5 440 ${f1(ARp.$1)} ${f1(ARp.$2)} A${pyD(RSH)} ${pyD(RSH)} '
      '0 ${pyD(lgR)} 0 ${f1(TR.$1)} ${f1(TR.$2)} L${f1(NR.$1)} ${f1(NR.$2)} Z';
  DEFS = DEFS.replaceAll(
    '</defs>',
    '<linearGradient id="gCardU" gradientUnits="userSpaceOnUse" x1="0" y1="350" x2="0" y2="630"><stop offset="0" stop-color="@cardiganLight"/><stop offset="1" stop-color="@cardiganDark"/></linearGradient>\n'
        '<clipPath id="clipBody"><path d="$TORSO"/><rect x="212" y="596" width="176" height="98"/></clipPath>\n</defs>',
  );

  // ---------------- room ----------------
  // The room is built in room.dart. Its still parts go in a separate svg behind the figure, so the browser can keep them painted
  // while she moves; the parts that move (seat shadow, plant leaves, steam) are drawn here with her.
  final RM = buildRoom();
  DEFS = DEFS.replaceAll('</defs>', '${RM['fgdefs']!}\n</defs>');
  A('<g id="room">${RM['fg']!}</g>\n');

  // ---------------- figure ----------------
  A('<ellipse id="shadow" cx="290" cy="846" rx="130" ry="16" fill="url(#gShadow)"/>');
  A('<g id="fig">');
  // head size: about a fifth smaller than life-size-for-a-cartoon, so her shoulders carry it
  const HW = '<g transform="translate(300 330) scale(.72) translate(-300 -393)">';
  final FC = buildFace(SKL);
  DEFS = DEFS.replaceAll('</defs>', '${FC.defs}\n</defs>');
  A('$HW<g id="headB"><g id="hairBack">${FC.back}</g></g></g>');
  // legs: drawn by the script every frame from hip, knee and ankle positions, so she can cross her legs, plant her feet or stand
  const TRF = 'url(#gTrouU)';
  // b:91: trouser shade and highlight
  const LSH = '@trousersShade', LHI = '@trousersHighlight';
  DEFS = DEFS.replaceAll(
    '</defs>',
    '<linearGradient id="gTrouU" gradientUnits="userSpaceOnUse" x1="0" y1="600" x2="0" y2="950"><stop offset="0" stop-color="@trousersLight"/><stop offset="1" stop-color="@trousersDark"/></linearGradient>'
        '<clipPath id="clipLegL"><path id="clT"/><path id="clS"/></clipPath><clipPath id="clipLap"><path id="cLapL"/><path id="cLapR"/></clipPath>'
        '${[for (final s in 'LR'.split('')) '<clipPath id="clipTh$s"><path id="cTh$s"/></clipPath><clipPath id="clipSn$s"><path id="cSn$s"/></clipPath>'].join()}'
        '\n</defs>',
  );
  // crotch of the trousers, visible between the legs when they are apart
  A(
    '<path d="M286 604 L314 604 L311 640 Q300 655 289 640 Z" fill="@trousersSeat"/>'
    '<path d="M290 641 Q300 655 310 641" fill="none" stroke="$TRO" stroke-width="1.6"/>\n',
  );
  A('<path id="gBk" fill="@trousersGap"/>\n');
  A(
    '<g fill="@floorFootShadow"><ellipse id="fSL" rx="22" ry="5.5"/><ellipse id="fSR" rx="22" ry="5.5"/></g>\n',
  );
  String leg(String s) {
    var o = '<g id="leg$s">';
    o += '<path id="gSo$s" fill="none" stroke="@shoeSole" stroke-width="2.8"/>';
    o += '<path id="gSh$s" fill="@shoeFill" stroke="@shoeLine" stroke-width="2"/>';
    o += '<path id="gHi$s" fill="none" stroke="@shoeHighlight" stroke-width="2" opacity=".65"/>';
    o += '<path id="gOp$s" fill="@skinFoot" stroke="@shoeLine" stroke-width="1.5"/>';
    o +=
        '<path id="gAn$s" fill="@skinFoot"/><path id="gAnl$s" fill="none" stroke="$SKL" stroke-width="1.6"/>';
    o += '<path id="gSn$s" fill="$TRF"/>';
    o +=
        '<g clip-path="url(#clipSn$s)"><path id="gSnd$s" fill="$LSH" fill-rule="evenodd" opacity=".2"/>'
        '<path id="gSnh$s" fill="$LHI" fill-rule="evenodd" opacity=".3"/><path id="gKs$s" fill="@trousersCastShadow"/></g>';
    o +=
        '<path id="gSnl$s" fill="none" stroke="$TRO" stroke-width="2"/>'
        '<path id="gHm$s" fill="none" stroke="$TRO" stroke-width="1.3" opacity=".45"/>';
    o += '<path id="gTh$s" fill="$TRF"/><path id="gThp$s" fill="@trousersSheen"/>';
    o +=
        '<g clip-path="url(#clipTh$s)"><path id="gThd$s" fill="$LSH" fill-rule="evenodd" opacity=".2"/>'
        '<path id="gThh$s" fill="$LHI" fill-rule="evenodd" opacity=".3"/></g>';
    o += '<path id="gSno$s" fill="none" stroke="$TRO" stroke-width="2"/>';
    o +=
        '<path id="gThl$s" fill="none" stroke="$TRO" stroke-width="2"/>'
        '<path id="gKn$s" fill="none" stroke="$TRO" stroke-width="2"/>'
        '<path id="gFd$s" fill="none" stroke="$TRO" stroke-width="1.5"/>';
    return '$o</g>\n';
  }

  A(leg('L'));
  // shadow the top leg casts on the leg beneath it
  A(
    '<g clip-path="url(#clipLegL)"><g transform="translate(-3 6)" fill="@trousersCastShadow" opacity=".2">'
    '<path id="lsT"/><path id="lsS"/></g></g>\n',
  );
  A(leg('R'));
  // shadow of the cardigan hem on her lap
  A(
    '<g clip-path="url(#clipLap)"><path d="M224 600 L380 600 L377 629 Q300 646 227 629 Z" '
    'fill="@trousersCastShadow" opacity=".17"/></g>\n',
  );
  // torso
  A('<g id="body">');
  A(P(TORSO, fill: 'url(#gCardU)', stroke: CGO, sw: 2, amp: 0));
  A(P('M247 428 C247 470 250 520 244 585', stroke: '@cardiganFold', sw: 6, extra: 'opacity=".3"'));
  A(P('M350 432 C350 470 350 520 359 585', stroke: '@cardiganFold', sw: 6, extra: 'opacity=".2"'));
  A(
    P(
      'M267.5 350 L326.5 350 C324.5 380 322 400 322 440 C323 500 325 560 326 626 Q293 632 260 626 C261 560 262 500 263 440 C264 400 265.5 380 267.5 350 Z',
      fill: 'url(#gTop)',
      stroke: '@topLine',
      sw: 1.6,
      amp: 0,
    ),
  );
  A(
    P(
      'M278 456 C288 461 300 461 310 456 M272 540 C286 547 302 547 316 540',
      stroke: '@topSeam',
      sw: 1.8,
    ),
  );
  A(
    P(
      'M272 345 C264 351 258 368 257 400 C256 480 253 560 250 626 L260 628 C262 560 263 480 264.5 400 C265.5 380 267.5 362 269.5 350 Z',
      fill: '@cardiganBand',
      stroke: CGO,
      sw: 1.8,
      amp: .3,
    ),
  );
  A(
    P(
      'M322 345 C330 351 333 368 332 400 C332 480 334 560 337 626 L327 628 C325 560 323 480 322.5 400 C322.5 380 324 362 324.5 350 Z',
      fill: '@cardiganBand',
      stroke: CGO,
      sw: 1.8,
      amp: .3,
    ),
  );
  for (final (bx, by_) in [(327.5, 470), (328.6, 520), (330, 570)]) {
    A(
      '<circle cx="${pyStr(bx)}" cy="${pyStr(by_)}" r="3.4" fill="@buttonFill" '
      'stroke="@buttonLine" stroke-width="1.2"/>',
    );
  }
  // skin inside the top's round neckline
  const NECKLINE = 'M269.5 350 C272 363 284 371 295.5 371 C308 371 321 363 324.5 350';
  A('<path d="$NECKLINE L310 342 L284 342 Z" fill="url(#gSkinU)"/>\n');
  // neck: wide and short, flaring into the shoulders; a separate piece so it can lean with the head
  const NECK_L = 'M272 308 C272 326 273.6 336 272.4 343 C271.8 346 270.5 348.5 269.5 350';
  const NECK_R = 'M319.2 308 C319.2 326 318.4 336 320.6 343 C321.5 346 323.3 348.5 324.5 350';
  const NECK =
      '$NECK_L Q297 362 324.5 350 C323.3 348.5 321.5 346 320.6 343 C318.4 336 319.2 326 319.2 308 Z';
  DEFS = DEFS.replaceAll(
    '</defs>',
    '<linearGradient id="gSkinU" gradientUnits="userSpaceOnUse" x1="0" y1="310" x2="0" y2="372"><stop offset="0" stop-color="@skinNeckTop"/><stop offset="1" stop-color="@skinNeckBottom"/></linearGradient>'
        '<linearGradient id="gNeckSide" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="@skinNeckShadow" stop-opacity=".3"/><stop offset=".42" stop-color="@skinNeckShadow" stop-opacity="0"/></linearGradient>'
        '<clipPath id="clipNeck"><path d="$NECK"/></clipPath>\n</defs>',
  );
  A('<g id="neck"><path d="$NECK" fill="url(#gSkinU)"/>');
  // shadow the jaw casts on the neck: a soft outer band and a darker core, both following the jawline
  A(
    '<g clip-path="url(#clipNeck)"><rect x="266" y="300" width="60" height="66" fill="url(#gNeckSide)"/>',
  );
  // one crisp shadow hugging the jawline: deepest under the chin, thinner on the lit side
  A(
    '<path transform="translate(300 330) scale(.9) translate(-300 -330)" d="M266 300 L326 300 L326 322 '
    'C322 326 316 331 308 334.5 C302 337.5 296 339.5 290 339 C283 338 276 333.5 266 325 Z" '
    'fill="@skinNeckShadow" opacity=".42"/></g>',
  );
  A(
    '<path d="$NECK_L" fill="none" stroke="$SKL" stroke-width="1.8"/>'
    '<path d="$NECK_R" fill="none" stroke="$SKL" stroke-width="1.8"/></g>\n',
  );
  A('<path d="$NECKLINE" fill="none" stroke="$SKL" stroke-width="1.8"/>');
  A(
    '<path d="M270.8 358 C274 369 285 376.5 295.5 376.5 C307 376.5 319 369 323.4 358" fill="none" '
    'stroke="@topSeam" stroke-width="1.4"/>',
  );
  A(
    '<path d="M272.4 346 C277 357 287 362.5 296 362.5 C305 362.5 316 357 321 346" fill="none" '
    'stroke="@jewelleryChain" stroke-width="1.5"/>',
  );
  A(
    '<circle cx="296" cy="365" r="3.6" fill="@jewelleryPendant" stroke="@jewelleryLine" '
    'stroke-width="1.2"/>',
  );
  A('</g>');
  // soft shadows the arms and hands cast on her body
  A(
    '<g clip-path="url(#clipBody)"><g transform="translate(-3 6)" fill="@cardiganCastShadow" opacity=".17">'
    '${[for (final s in 'LR'.split('')) '<path id="sU$s"/><path id="sF$s"/><ellipse id="sH$s" rx="14" ry="26"/>'].join()}'
    '</g></g>\n',
  );
  // head
  A('$HW<g id="head">${FC.head}</g></g>');
  // arms are drawn by the script every frame from shoulder, elbow and wrist positions (one continuous sleeve)
  const SKF = '@skinHand';
  const HPALM =
      'M-9.6 -7 C-13.4 2 -14.2 12 -13.6 21 C-13.4 25 -13 27 -12.4 28.6 Q0 35 13 30.4 C13.6 27 13.8 23 13.6 19 C15 15 14.4 9 12.4 3 C11.2 -1 10.2 -4 9.6 -7 Z';
  String hand(String s) {
    // thumb when the back of the hand shows (T, under the palm), palm, fingers, thumb when the palm shows (U, over it).
    // Drawn twice: a dark pass whose thick stroke becomes one outline round the whole hand, then the skin on top.
    const ids = ['T', 'P', 'F3', 'F2', 'F1', 'F0', 'U'];
    var o = '<g id="hand$s"><g fill="$SKL" stroke="$SKL" stroke-width="1.6">';
    for (final i in ids) {
      o += '<path id="ho$i$s"${i == 'P' ? ' d="$HPALM"' : ''}/>';
    }
    o += '</g><g fill="$SKF">';
    for (final i in ids) {
      if (i == 'P') {
        o +=
            '<path id="hfP$s" d="$HPALM"/><path id="hsP$s" fill="@skinPalmShade" opacity=".3"/>'
            '<path id="hpl$s" fill="none" stroke="@skinPalmLine" stroke-width="1" opacity=".45"/>';
      } else {
        o += '<path id="hf$i$s"/><path id="hl$i$s" fill="none" stroke="$SKL" stroke-width=".95"/>';
      }
    }
    o +=
        '<path id="hnl$s" fill="@skinNail" stroke="@skinNailLine" stroke-width=".7"/>'
        '<path id="hcr$s" fill="none" stroke="@skinKnuckle" stroke-width=".85" opacity=".55"/>';
    return '$o</g></g>';
  }

  A('<g id="arms">');
  for (final s in 'LR'.split('')) {
    A('<path id="aU$s" fill="url(#gCardU)"/>');
    A(
      '<path id="aUd$s" fill="none" stroke="@cardiganSleeveShade" stroke-width="7"/>'
      '<path id="aUh$s" fill="none" stroke="@cardiganSleeveLight" stroke-width="4.5"/>',
    );
    A('<path id="aUl$s" fill="none" stroke="$CGO" stroke-width="2"/>');
    A('<path id="aF$s" fill="url(#gCardU)"/>');
    A(
      '<path id="aFd$s" fill="none" stroke="@cardiganSleeveShade" stroke-width="6"/>'
      '<path id="aFh$s" fill="none" stroke="@cardiganSleeveLight" stroke-width="4"/>',
    );
    A('<path id="aFl$s" fill="none" stroke="$CGO" stroke-width="2"/>');
    A(
      '<path id="aFo$s" fill="none" stroke="$CGO" stroke-width="1.5"/>'
      '<path id="aFw$s" fill="none" stroke="$CGO" stroke-width="1.4" opacity=".5"/>',
    );
    A(hand(s));
    A('<path id="aC$s" fill="@cardiganBand" stroke="$CGO" stroke-width="1.6"/>\n');
  }
  A('</g>');
  A('</g>');

  final svg =
      '<svg id="art" viewBox="0 0 600 800" xmlns="http://www.w3.org/2000/svg" role="img" '
      'aria-label="Mira, an illustrated wellness guide, in her office on a video call">\n'
      '$DEFS\n<g stroke-linecap="round" stroke-linejoin="round">\n${S.join()}</g></svg>';
  final bgsvg =
      '<svg id="bg" viewBox="0 0 600 800" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">\n'
      '${RM['defs']!}\n<g stroke-linecap="round" stroke-linejoin="round">\n${RM['bg']!}</g></svg>';
  return Drawings(bgsvg, svg, FC.strands, FC.outline);
}
