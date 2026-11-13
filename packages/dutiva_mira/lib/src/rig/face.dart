/// Her eyes, mouth and jaw (rig.js `eye`, `mouth`, `jaw`), drawn from a few
/// numbers into the rig's output. Expressions are transcribed operation by
/// operation: the printed numbers must match the prototype's.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Path, Rect;

import '../../art.dart';
import 'js.dart';
import 'out.dart';
import 'tables.dart';

/// The slots and the iris layer of one eye.
final class EyeParts {
  const EyeParts(
    this.ew,
    this.ec,
    this.esh,
    this.el,
    this.ela,
    this.ecr,
    this.eld,
    this.eb,
    this.etd,
    this.ir,
  );
  final MiraSlot ew, ec, esh, el, ela, ecr, eld, eb, etd;
  final MiraLayer ir;

  static const left = EyeParts(
    MiraSlot.ewL,
    MiraSlot.ecL,
    MiraSlot.eshL,
    MiraSlot.elL,
    MiraSlot.elaL,
    MiraSlot.ecrL,
    MiraSlot.eldL,
    MiraSlot.ebL,
    MiraSlot.etdL,
    MiraLayer.irL,
  );
  static const right = EyeParts(
    MiraSlot.ewR,
    MiraSlot.ecR,
    MiraSlot.eshR,
    MiraSlot.elR,
    MiraSlot.elaR,
    MiraSlot.ecrR,
    MiraSlot.eldR,
    MiraSlot.ebR,
    MiraSlot.etdR,
    MiraLayer.irR,
  );
}

const _lashT = [.68, .81, .92], _lashLen = [2.6, 3.0, 2.4];

/// One eye, in its own space; [o] is +1 when the outer corner is on the
/// right (her left eye, screen right).
void drawEye(
  MiraRigOutput out,
  EyeParts e,
  double o,
  double open,
  double squint,
  double gx,
  double gy,
) {
  final hu = lerp(-3.4, 10.8, open) - squint * 1.2, hl = lerp(3.4, 7, open) * (1 - .5 * squint);
  final ix = -o * 15.5, iy = 1.7, ox = o * 16.5, oy = -1.5;
  final c1x = -o * 10, c1y = 1.7 - hu, c2x = o * 5.4, c2y = -1.5 - hu * 1.12;
  final c3x = o * 8.5, c3y = -.3 + hl, c4x = -o * 7.5, c4y = 1.7 + hl * .95;

  final white = out.begin()
    ..m(ix, iy)
    ..c(c1x, c1y, c2x, c2y, ox, oy)
    ..c(c3x, c3y, c4x, c4y, ix, iy)
    ..z();
  out
    ..putPath(e.ec, out.put(e.ew, white), white.svg)
    ..bounds(
      e.ew,
      _cubicBounds([
        [ix, iy, c1x, c1y, c2x, c2y, ox, oy],
        [ox, oy, c3x, c3y, c4x, c4y, ix, iy],
      ]),
    );

  out.put(
    e.esh,
    out.begin()
      ..m(ix, iy)
      ..c(c1x, c1y, c2x, c2y, ox, oy)
      ..c(c2x, c2y + 3.8, c1x, c1y + 3.8, ix, iy)
      ..z(),
  );
  out.put(
    e.el,
    out.begin()
      ..m(ix - o, iy + .3)
      ..c(c1x, c1y - 1.1, c2x, c2y - 2.3, ox + o * 2.8, oy - 2)
      ..l(ox + o * .6, oy + .9)
      ..c(c2x, c2y + .5, c1x, c1y + .5, ix - o, iy + .3)
      ..z(),
  );
  final sc = .5 + .5 * open;
  final lashes = out.begin();
  for (var k = 0; k < 3; k++) {
    final t = _lashT[k], u = 1 - t;
    final qx = u * u * u * ix + 3 * u * u * t * c1x + 3 * u * t * t * c2x + t * t * t * ox;
    final qy = u * u * u * iy + 3 * u * u * t * c1y + 3 * u * t * t * c2y + t * t * t * oy;
    lashes
      ..m(qx, qy - 1)
      ..rl(o * (1 + 2 * t) * sc * _lashLen[k] / 3, -_lashLen[k] * sc * .8)
      ..space();
  }
  out.put(e.ela, lashes);

  final csx = -o * 12, csy = 1.7 - hu * .5 - 4.8, cex = o * 16.5, cey = -1.5 - hu * .36 - 3.8;
  final kx1 = -o * 5.4, ky1 = 1.7 - hu - 5.2, kx2 = o * 5.4, ky2 = -1.5 - hu * 1.14 - 4.8;
  final co = clamp((open - .15) / .35, 0, 1);
  out
    ..put(
      e.ecr,
      out.begin()
        ..m(csx, csy)
        ..c(kx1, ky1, kx2, ky2, cex, cey),
    )
    ..opacity(e.ecr, .9 * co, 2)
    ..put(
      e.eld,
      out.begin()
        ..m(csx, csy)
        ..c(kx1, ky1, kx2, ky2, cex, cey)
        ..l(ox, oy)
        ..c(c2x, c2y, c1x, c1y, ix, iy)
        ..z(),
    )
    ..put(
      e.eb,
      out.begin()
        ..m(ox + o * .2, oy + .6)
        ..c(c3x, c3y + .8, c4x, c4y + .8, ix + o * 3, iy + .9),
    );
  final tx = -o * 13.5;
  out.shape(
    e.etd,
    Path()..addOval(Rect.fromCircle(center: Offset(quant(tx, 100), 2), radius: 2.5)),
  );
  if (out.svg) {
    out
      ..attr('${e.etd.name}.cx', jsFixed(tx, 2))
      ..attr('${e.etd.name}.cy', '2');
  }
  final irx = gx * 4.6, iry = gy * 2.9 - 1.7 + (1 - open) * 2.4;
  out.layer(
    e.ir,
    MiraAffine.translate(quant(irx, 100), quant(iry, 100)),
    () => 'translate(${jsFixed(irx, 2)} ${jsFixed(iry, 2)})',
  );
}

/// The mouth, in mouth space (centre (300, 356) of the head), and the smile
/// folds beside it (head space). [open] 0..1, [wide] -1 (rounded) to 1
/// (spread), [smile] 0..1; [tuck] (f, v) and [tongue] (th, l) 0..1.
void drawMouth(
  MiraRigOutput out,
  double open,
  double wide,
  double smile,
  double tuck,
  double tongue,
) {
  final wp = math.max(0.0, wide), wn = math.max(0.0, -wide);
  final w = 19 * (1 + .2 * wp + .16 * smile) * (1 - .38 * wn);
  final cy = -smile * 4.2, m = cy + smile * 5.2 + 1.2 * (1 - smile);
  final cU = m - open * 2.6, cL = m + open * 17;
  final tU = 6.4 * (1 - .22 * smile - .12 * open) * (1 - .25 * wp) * (1 + .2 * wn);
  final tL = 8.6 * (1 - .16 * smile) * (1 + .25 * wn), yP = cU - tU;
  final aU = cy + (cU - cy) * .6, aL = cy + (cL - cy) * .6, w5 = w * .56;

  final cavity = out.begin()
    ..m(-w, cy)
    ..c(-w5, aU, -6, cU - .6, 0, cU)
    ..c(6, cU - .6, w5, aU, w, cy)
    ..c(w5, aL, 6, cL, 0, cL)
    ..c(-6, cL, -w5, aL, -w, cy)
    ..z();
  out
    ..putPath(MiraSlot.mc, out.put(MiraSlot.mf, cavity), cavity.svg)
    ..put(
      MiraSlot.ml,
      out.begin()
        ..m(-w - .6, cy)
        ..c(-w5, aU, -6, cU - .6, 0, cU)
        ..c(6, cU - .6, w5, aU, w + .6, cy),
    );
  final gap = cL - cU;
  final th = lerp(math.min(5.4, gap * .55), gap + .6, tuck);
  out.put(
    MiraSlot.teeth,
    out.begin()
      ..m(-w * .84, cy - 9)
      ..l(w * .84, cy - 9)
      ..l(w * .84, cU + th - 1)
      ..q(0, cU + th + 1.4, -w * .84, cU + th - 1)
      ..z(),
  );
  final tcy = cL - .6 - tongue * gap * .5, trx = w * .5;
  final tqy = quant(tcy, 100), tqx = quant(trx, 100);
  out
    ..shape(MiraSlot.tongue, Path()..addOval(Rect.fromLTRB(-tqx, tqy - 5, tqx, tqy + 5)))
    ..opacity(
      MiraSlot.tongue,
      math.max(clamp((open - .22) / .2, 0, 1), tongue * clamp(gap / 2.5, 0, 1)),
      2,
    );
  if (out.svg) {
    out
      ..attr('tongue.cy', jsFixed(tcy, 2))
      ..attr('tongue.rx', jsFixed(trx, 2));
  }
  out.put(
    MiraSlot.lipu,
    out.begin()
      ..m(-w - 1, cy)
      ..c(-w * .64, cy - 1.6 - tU * .42, -9.5, yP - .2, -5.2, yP)
      ..q(-2.2, yP + .1, 0, yP + 1.8)
      ..q(2.2, yP + .1, 5.2, yP)
      ..c(9.5, yP - .2, w * .64, cy - 1.6 - tU * .42, w + 1, cy)
      ..c(w5, aU, 6, cU - .6, 0, cU)
      ..c(-6, cU - .6, -w5, aU, -w - 1, cy)
      ..z(),
  );
  final by = cy + .4 + tL * .9 + (cL - cy) * .5;
  out.put(
    MiraSlot.lipl,
    out.begin()
      ..m(-w * .97, cy + .4)
      ..c(-w5, aL, -6, cL, 0, cL)
      ..c(6, cL, w5, aL, w * .97, cy + .4)
      ..c(w * .74, by, w * .36, cL + tL, 0, cL + tL)
      ..c(-w * .36, cL + tL, -w * .74, by, -w * .97, cy + .4)
      ..z(),
  );
  final hy = cL + tL * .44;
  out.put(
    MiraSlot.lph,
    out.begin()
      ..m(-3.5, hy)
      ..c(-1, hy - 1.5, 5, hy - 1.5, 8, hy)
      ..c(5, hy + 1.3, -1, hy + 1.3, -3.5, hy)
      ..z(),
  );
  out.put(
    MiraSlot.mcr,
    out.begin()
      ..m(-w - 1.4, cy - .6)
      ..rl(-.5, 1.2, '-.5 1.2')
      ..m(w + 1.4, cy - .6)
      ..rl(.5, 1.2, '.5 1.2'),
  );
  final chin = cL + tL + 4.6, cq = quant(chin, 100);
  out.shape(MiraSlot.mch, Path()..addOval(Rect.fromLTRB(-13, cq - 4, 13, cq + 4)));
  if (out.svg) out.attr('mch.cy', jsFixed(chin, 2));
  final nf = clamp((smile - .72) / .28, 0, 1);
  out
    ..put(
      MiraSlot.nlR,
      out.begin()
        ..m(317.5, 333, '317.5 333')
        ..c(321.5, 339, 324, 345, 300 + w + 6, 351 + cy, '321.5 339', '324 345'),
    )
    ..opacity(MiraSlot.nlR, .3 * nf, 2)
    ..put(
      MiraSlot.nlL,
      out.begin()
        ..m(285, 334, '285 334')
        ..c(281.5, 339, 279.5, 345, 300 - w - 5.5, 351 + cy, '281.5 339', '279.5 345'),
    )
    ..opacity(MiraSlot.nlL, .26 * nf, 2);
}

/// The face outline's tokens, as the prototype reads them from the markup.
final List<Object> _faceTokens = [
  for (final m in RegExp(r'[A-Za-z]|-?\d*\.?\d+').allMatches(miraFaceOutline))
    RegExp('[A-Za-z]').hasMatch(m[0]!) ? m[0]! : double.parse(m[0]!),
];

/// The jaw: every y of the face outline below the cheekbones is lowered by
/// [drop] (canvas units, already rounded to 0.1), the chin most. One path
/// serves the face's fill, its clip and its line.
void drawJaw(MiraRigOutput out, double drop) {
  final p = out.begin(glued: true);
  final nums = <double>[];
  String? cmd;
  void flush() {
    switch (cmd) {
      case 'M':
        p.m(nums[0], nums[1]);
      case 'C':
        for (var i = 0; i + 5 < nums.length; i += 6) {
          p.c(nums[i], nums[i + 1], nums[i + 2], nums[i + 3], nums[i + 4], nums[i + 5]);
        }
      case 'Z':
        p.z();
      case null:
        break;
      default:
        throw StateError('face outline: unexpected command $cmd');
    }
    nums.clear();
  }

  var j = 0;
  for (final t in _faceTokens) {
    if (t is String) {
      flush();
      cmd = t;
      j = 0;
      continue;
    }
    var y = t as double;
    if (j % 2 == 1 && y > jawTop) {
      final w = clamp((y - jawTop) / (jawChin - jawTop), 0, 1);
      y += drop * w * w * (3 - 2 * w);
    }
    nums.add(y);
    j++;
  }
  flush();
  final face = out.put(MiraSlot.faceFill, p);
  out
    ..putPath(MiraSlot.faceClip, face, p.svg)
    ..putPath(MiraSlot.faceLine, face, p.svg);
}

/// The tight box of cubic segments `[x0 y0 x1 y1 x2 y2 x3 y3]` (end points
/// and extrema, not control points), for a bounding-box gradient.
Rect _cubicBounds(List<List<double>> segments) {
  var minX = double.infinity, minY = double.infinity;
  var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
  void add(double x, double y) {
    minX = math.min(minX, x);
    maxX = math.max(maxX, x);
    minY = math.min(minY, y);
    maxY = math.max(maxY, y);
  }

  double at(double p0, double p1, double p2, double p3, double t) {
    final u = 1 - t;
    return u * u * u * p0 + 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t * p3;
  }

  for (final s in segments) {
    final q = [for (final v in s) quant(v, 10)];
    add(q[0], q[1]);
    add(q[6], q[7]);
    for (final axis in [0, 1]) {
      final p0 = q[axis], p1 = q[axis + 2], p2 = q[axis + 4], p3 = q[axis + 6];
      final a = p1 - p0, b = p2 - p1, c = p3 - p2;
      final qa = a - 2 * b + c, qb = 2 * (b - a);
      final roots = <double>[];
      if (qa.abs() < 1e-12) {
        if (qb.abs() > 1e-12) roots.add(-a / qb);
      } else {
        final disc = qb * qb - 4 * qa * a;
        if (disc >= 0) {
          final r = math.sqrt(disc);
          roots
            ..add((-qb + r) / (2 * qa))
            ..add((-qb - r) / (2 * qa));
        }
      }
      for (final t in roots) {
        if (t <= 0 || t >= 1) continue;
        final x = at(q[0], q[2], q[4], q[6], t), y = at(q[1], q[3], q[5], q[7], t);
        add(x, y);
      }
    }
  }
  return Rect.fromLTRB(minX, minY, maxX, maxY);
}
