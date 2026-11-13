/// Her arms, hands and legs (rig.js `drawArm`, `drawHand`, `digit`,
/// `drawLeg`): forward kinematics from a pose, transcribed operation by
/// operation so the printed numbers match the prototype's.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Path, Rect;

import '../../art.dart';
import 'js.dart';
import 'out.dart';
import 'tables.dart';

const _rad = math.pi / 180;

/// One side's slots and layers. `L` is screen left (her right arm).
final class LimbParts {
  const LimbParts._(this.left);
  final bool left;

  static const l = LimbParts._(true), r = LimbParts._(false);

  MiraSlot _s(MiraSlot a, MiraSlot b) => left ? a : b;

  // Arm.
  MiraSlot get aU => _s(MiraSlot.aUL, MiraSlot.aUR);
  MiraSlot get aUd => _s(MiraSlot.aUdL, MiraSlot.aUdR);
  MiraSlot get aUh => _s(MiraSlot.aUhL, MiraSlot.aUhR);
  MiraSlot get aUl => _s(MiraSlot.aUlL, MiraSlot.aUlR);
  MiraSlot get aF => _s(MiraSlot.aFL, MiraSlot.aFR);
  MiraSlot get aFd => _s(MiraSlot.aFdL, MiraSlot.aFdR);
  MiraSlot get aFh => _s(MiraSlot.aFhL, MiraSlot.aFhR);
  MiraSlot get aFl => _s(MiraSlot.aFlL, MiraSlot.aFlR);
  MiraSlot get aFo => _s(MiraSlot.aFoL, MiraSlot.aFoR);
  MiraSlot get aFw => _s(MiraSlot.aFwL, MiraSlot.aFwR);
  MiraSlot get aC => _s(MiraSlot.aCL, MiraSlot.aCR);
  MiraSlot get sU => _s(MiraSlot.sUL, MiraSlot.sUR);
  MiraSlot get sF => _s(MiraSlot.sFL, MiraSlot.sFR);
  MiraLayer get hand => left ? MiraLayer.handL : MiraLayer.handR;
  MiraLayer get sH => left ? MiraLayer.sHL : MiraLayer.sHR;

  // Hand: outline pass (ho), fill (hf) and line (hl) per finger and thumb.
  List<MiraSlot> get hoF => left
      ? const [MiraSlot.hoF0L, MiraSlot.hoF1L, MiraSlot.hoF2L, MiraSlot.hoF3L]
      : const [MiraSlot.hoF0R, MiraSlot.hoF1R, MiraSlot.hoF2R, MiraSlot.hoF3R];
  List<MiraSlot> get hfF => left
      ? const [MiraSlot.hfF0L, MiraSlot.hfF1L, MiraSlot.hfF2L, MiraSlot.hfF3L]
      : const [MiraSlot.hfF0R, MiraSlot.hfF1R, MiraSlot.hfF2R, MiraSlot.hfF3R];
  List<MiraSlot> get hlF => left
      ? const [MiraSlot.hlF0L, MiraSlot.hlF1L, MiraSlot.hlF2L, MiraSlot.hlF3L]
      : const [MiraSlot.hlF0R, MiraSlot.hlF1R, MiraSlot.hlF2R, MiraSlot.hlF3R];

  /// The thumb's slots, under the palm (`T`) or over it (`U`).
  ({MiraSlot ho, MiraSlot hf, MiraSlot hl}) thumb(bool under) => left
      ? (under
            ? (ho: MiraSlot.hoTL, hf: MiraSlot.hfTL, hl: MiraSlot.hlTL)
            : (ho: MiraSlot.hoUL, hf: MiraSlot.hfUL, hl: MiraSlot.hlUL))
      : (under
            ? (ho: MiraSlot.hoTR, hf: MiraSlot.hfTR, hl: MiraSlot.hlTR)
            : (ho: MiraSlot.hoUR, hf: MiraSlot.hfUR, hl: MiraSlot.hlUR));
  MiraSlot get hnl => _s(MiraSlot.hnlL, MiraSlot.hnlR);
  MiraSlot get hcr => _s(MiraSlot.hcrL, MiraSlot.hcrR);
  MiraSlot get hpl => _s(MiraSlot.hplL, MiraSlot.hplR);
  MiraSlot get hsP => _s(MiraSlot.hsPL, MiraSlot.hsPR);

  // Leg.
  MiraSlot get gSo => _s(MiraSlot.gSoL, MiraSlot.gSoR);
  MiraSlot get gSh => _s(MiraSlot.gShL, MiraSlot.gShR);
  MiraSlot get gHi => _s(MiraSlot.gHiL, MiraSlot.gHiR);
  MiraSlot get gOp => _s(MiraSlot.gOpL, MiraSlot.gOpR);
  MiraSlot get gAn => _s(MiraSlot.gAnL, MiraSlot.gAnR);
  MiraSlot get gAnl => _s(MiraSlot.gAnlL, MiraSlot.gAnlR);
  MiraSlot get gSn => _s(MiraSlot.gSnL, MiraSlot.gSnR);
  MiraSlot get cSn => _s(MiraSlot.cSnL, MiraSlot.cSnR);
  MiraSlot get gSnd => _s(MiraSlot.gSndL, MiraSlot.gSndR);
  MiraSlot get gSnh => _s(MiraSlot.gSnhL, MiraSlot.gSnhR);
  MiraSlot get gKs => _s(MiraSlot.gKsL, MiraSlot.gKsR);
  MiraSlot get gSnl => _s(MiraSlot.gSnlL, MiraSlot.gSnlR);
  MiraSlot get gHm => _s(MiraSlot.gHmL, MiraSlot.gHmR);
  MiraSlot get gTh => _s(MiraSlot.gThL, MiraSlot.gThR);
  MiraSlot get gThp => _s(MiraSlot.gThpL, MiraSlot.gThpR);
  MiraSlot get cTh => _s(MiraSlot.cThL, MiraSlot.cThR);
  MiraSlot get gThd => _s(MiraSlot.gThdL, MiraSlot.gThdR);
  MiraSlot get gThh => _s(MiraSlot.gThhL, MiraSlot.gThhR);
  MiraSlot get gSno => _s(MiraSlot.gSnoL, MiraSlot.gSnoR);
  MiraSlot get gThl => _s(MiraSlot.gThlL, MiraSlot.gThlR);
  MiraSlot get gKn => _s(MiraSlot.gKnL, MiraSlot.gKnR);
  MiraSlot get gFd => _s(MiraSlot.gFdL, MiraSlot.gFdR);
  MiraSlot get fS => _s(MiraSlot.fSL, MiraSlot.fSR);
}

double _qb(double a, double c, double b, double t) =>
    (1 - t) * (1 - t) * a + 2 * t * (1 - t) * c + t * t * b;

/// A unit vector; a zero vector is returned unchanged (rig.js `un`).
(double, double) _un(double x, double y) {
  var l = math.sqrt(x * x + y * y);
  if (l == 0 || l.isNaN) l = 1;
  return (x / l, y / l);
}

/// What one arm needs from the rest of the frame.
typedef ArmFrame = ({double wag, double idle, double breath, double sxB, double syB, double by});

/// Draws one arm from its pose [p] (already eased), and its hand when the
/// hand's rounded key changed.
void drawArm(MiraRigOutput out, LimbParts s, Float64List p, ArmFrame f, HandCache hand) {
  final d = s.left ? -1.0 : 1.0;
  final sh = s.left ? shoulderL : shoulderR;
  final wag = f.wag, idle = f.idle;
  final a = (p[0] + f.breath * .5) * _rad, ab = a + (p[1] + wag + idle) * _rad;
  final abh = ab + (p[4] + wag * .5) * _rad;
  final sx = 300 + (sh.x - 300) * f.sxB, sy = 618 + (sh.y - 618) * f.syB + f.by * .5;
  final u1x = d * math.sin(a), u1y = math.cos(a), u2x = d * math.sin(ab), u2y = math.cos(ab);
  final u3x = d * math.sin(abh), u3y = math.cos(abh);
  final n1x = -u1y, n1y = u1x, n2x = -u2y, n2y = u2x;
  final l1 = upperArm * p[2], l2 = forearm * p[3];
  final ex = sx + l1 * u1x, ey = sy + l1 * u1y, wx = ex + l2 * u2x, wy = ey + l2 * u2y;
  const rs = shoulderRadius, re = elbowRadius, rw = wristRadius, rc = rs - 1;
  final m1 = (rs + re) / 2 + 2.2 * p[2], m2 = (re + rw) / 2 + 2 * p[3];

  // Upper arm: two bowed sides and a round elbow.
  final p1x = sx + rs * n1x, p1y = sy + rs * n1y, p2x = ex + re * n1x, p2y = ey + re * n1y;
  final p3x = ex - re * n1x, p3y = ey - re * n1y, p4x = sx - rs * n1x, p4y = sy - rs * n1y;
  final cax = (sx + ex) / 2 + m1 * n1x, cay = (sy + ey) / 2 + m1 * n1y;
  final cbx = (sx + ex) / 2 - m1 * n1x, cby = (sy + ey) / 2 - m1 * n1y;
  final upF = out.begin()
    ..m(p1x, p1y)
    ..q(cax, cay, p2x, p2y)
    ..a(re, '16', p3x, p3y)
    ..q(cbx, cby, p4x, p4y)
    ..l(sx - rc * n1x, sy - rc * n1y)
    ..a(rc, '18', sx + rc * n1x, sy + rc * n1y)
    ..z();
  final t0 = .17 * clamp(1 - p[0] / 50, 0, 1), t1 = 1 - t0;
  final upL = out.begin();
  if (d > 0) {
    upL
      ..m(_qb(p1x, cax, p2x, t0), _qb(p1y, cay, p2y, t0))
      ..q(cax + (p2x - cax) * t0, cay + (p2y - cay) * t0, p2x, p2y)
      ..a(re, '16', p3x, p3y)
      ..q(cbx, cby, p4x, p4y);
  } else {
    upL
      ..m(p1x, p1y)
      ..q(cax, cay, p2x, p2y)
      ..a(re, '16', p3x, p3y)
      ..q(
        p3x + (cbx - p3x) * t1,
        p3y + (cby - p3y) * t1,
        _qb(p3x, cbx, p4x, t1),
        _qb(p3y, cby, p4y, t1),
      );
  }

  // Forearm: its inside line starts at the elbow crease.
  final cr = u1x * u2y - u1y * u2x;
  final bend = math.acos(clamp(u1x * u2x + u1y * u2y, -1, 1));
  final sg = cr >= 0 ? 1 : -1, bd = bend / _rad;
  final q1x = ex + re * n2x, q1y = ey + re * n2y, q2x = wx + rw * n2x, q2y = wy + rw * n2y;
  final q3x = wx - rw * n2x, q3y = wy - rw * n2y, q4x = ex - re * n2x, q4y = ey - re * n2y;
  final fax = (ex + wx) / 2 + m2 * n2x, fay = (ey + wy) / 2 + m2 * n2y;
  final fbx = (ex + wx) / 2 - m2 * n2x, fby = (ey + wy) / 2 - m2 * n2y;
  final faF = out.begin()
    ..m(q1x, q1y)
    ..q(fax, fay, q2x, q2y)
    ..l(q3x, q3y)
    ..q(fbx, fby, q4x, q4y)
    ..z();
  final tt = clamp(
    re * math.tan(math.min(bd, 100) * _rad / 2) * clamp((130 - bd) / 30, 0, 1) / math.max(20, l2),
    0,
    .6,
  );
  final tu = 1 - tt;
  final faL = out.begin();
  if (sg > 0) {
    faL
      ..m(_qb(q1x, fax, q2x, tt), _qb(q1y, fay, q2y, tt))
      ..q(fax + (q2x - fax) * tt, fay + (q2y - fay) * tt, q2x, q2y)
      ..m(q3x, q3y)
      ..q(fbx, fby, q4x, q4y);
  } else {
    faL
      ..m(q1x, q1y)
      ..q(fax, fay, q2x, q2y)
      ..m(q3x, q3y)
      ..q(
        q3x + (fbx - q3x) * tu,
        q3y + (fby - q3y) * tu,
        _qb(q3x, fbx, q4x, tu),
        _qb(q3y, fby, q4y, tu),
      );
  }
  out
    ..putPath(s.sU, out.put(s.aU, upF), upF.svg)
    ..put(s.aUl, upL)
    ..putPath(s.sF, out.put(s.aF, faF), faF.svg)
    ..put(s.aFl, faL);

  // Soft shading: darker on the side away from the window.
  var k1 = n1x * lightX + n1y * lightY, k2 = n2x * lightX + n2y * lightY;
  final g1 = k1 >= 0 ? 1 : -1, g2 = k2 >= 0 ? 1 : -1;
  k1 = k1.abs();
  k2 = k2.abs();
  out
    ..put(
      s.aUd,
      out.begin()
        ..m(sx + g1 * (rs - 5) * n1x + 14 * p[2] * u1x, sy + g1 * (rs - 5) * n1y + 14 * p[2] * u1y)
        ..l(ex + g1 * (re - 4.5) * n1x - 2 * u1x, ey + g1 * (re - 4.5) * n1y - 2 * u1y),
    )
    ..opacity(s.aUd, .34 * k1, 2)
    ..put(
      s.aUh,
      out.begin()
        ..m(
          sx - g1 * (rs - 6.5) * n1x + 16 * p[2] * u1x,
          sy - g1 * (rs - 6.5) * n1y + 16 * p[2] * u1y,
        )
        ..l(ex - g1 * (re - 6) * n1x - 6 * u1x, ey - g1 * (re - 6) * n1y - 6 * u1y),
    )
    ..opacity(s.aUh, .3 * k1, 2)
    ..put(
      s.aFd,
      out.begin()
        ..m(ex + g2 * (re - 4.5) * n2x + 4 * u2x, ey + g2 * (re - 4.5) * n2y + 4 * u2y)
        ..l(wx + g2 * (rw - 3.5) * n2x - 14 * u2x, wy + g2 * (rw - 3.5) * n2y - 14 * u2y),
    )
    ..opacity(s.aFd, .34 * k2, 2)
    ..put(
      s.aFh,
      out.begin()
        ..m(ex - g2 * (re - 6) * n2x + 8 * u2x, ey - g2 * (re - 6) * n2y + 8 * u2y)
        ..l(wx - g2 * (rw - 4.5) * n2x - 16 * u2x, wy - g2 * (rw - 4.5) * n2y - 16 * u2y),
    )
    ..opacity(s.aFh, .3 * k2, 2);

  // A fold inside the elbow, stronger the more it bends; it keeps its last
  // path while the arm is straight (only its opacity goes to 0).
  var bx = sg * (n1x + n2x), bz = sg * (n1y + n2y);
  final bl = math.sqrt(bx * bx + bz * bz);
  if (bl > .05 && bend > .3) {
    bx /= bl;
    bz /= bl;
    final dist = math.min(re / math.max(.25, math.cos(bend / 2)), 27);
    final cx = ex + dist * bx, cy = ey + dist * bz, ln = math.min(15, 3 + bend / _rad * .13);
    out
      ..put(
        s.aFo,
        out.begin()
          ..m(cx - 1.5 * bx, cy - 1.5 * bz)
          ..q(
            cx - ln * .55 * bx + 2.5 * bz,
            cy - ln * .55 * bz - 2.5 * bx,
            cx - ln * bx,
            cy - ln * bz,
          ),
      )
      ..opacity(s.aFo, clamp((bend / _rad - 20) / 35, 0, 1) * .7, 2);
  } else {
    out.opacity(s.aFo, 0, 0, text: '0');
  }
  out.put(
    s.aFw,
    out.begin()
      ..m(wx - 22 * u2x + .8 * rw * n2x, wy - 22 * u2y + .8 * rw * n2y)
      ..q(
        wx - 18.5 * u2x + .1 * rw * n2x,
        wy - 18.5 * u2y + .1 * rw * n2y,
        wx - 21 * u2x - .45 * rw * n2x,
        wy - 21 * u2y - .45 * rw * n2y,
      ),
  );

  // Cuff, and the hand on the wrist.
  const cb = 13.0, w1 = rw + 2.3, w2 = rw + 1.7;
  out.put(
    s.aC,
    out.begin()
      ..m(wx - cb * u2x + w1 * n2x, wy - cb * u2y + w1 * n2y)
      ..l(wx + 1.5 * u2x + w2 * n2x, wy + 1.5 * u2y + w2 * n2y)
      ..l(wx + 1.5 * u2x - w2 * n2x, wy + 1.5 * u2y - w2 * n2y)
      ..l(wx - cb * u2x - w1 * n2x, wy - cb * u2y - w1 * n2y)
      ..z(),
  );
  final th = math.atan2(-u3x, u3y) / _rad;
  var fl = d * p[7];
  if (fl.abs() < .04) fl = fl < 0 ? -.04 : .04;
  final thq = quant(th, 10), flq = quant(fl, 1000);
  out.layer(
    s.hand,
    MiraAffine.translate(quant(wx, 10), quant(wy, 10)) *
        MiraAffine.rotate(thq) *
        MiraAffine.scale(flq, 1),
    () =>
        'translate(${jsFixed(wx, 1)} ${jsFixed(wy, 1)}) rotate(${jsFixed(th, 1)}) '
        'scale(${jsFixed(fl, 3)} 1)',
  );
  final hx = wx + 24 * u3x, hy = wy + 24 * u3y;
  out.layer(
    s.sH,
    MiraAffine.translate(quant(hx, 10), quant(hy, 10)) * MiraAffine.rotate(thq),
    () => 'translate(${jsFixed(hx, 1)} ${jsFixed(hy, 1)}) rotate(${jsFixed(th, 1)})',
  );
  drawHand(out, s, p, hand);
}

/// The last hand drawn: its key (spread, curl, side, rounded).
final class HandCache {
  String key = '';
}

final class _Digit {
  _Digit(this.j, this.dv, this.nv, this.ex, this.ey, this.wt, this.lens);
  final List<double> j, dv, nv; // flattened pairs
  final double ex, ey, wt;
  final List<double> lens;
}

/// A chain of segments from (bx, by), heading [ang] degrees, bending by
/// [bend] at each joint; [ws] holds one more width than [lens]. Writes its
/// outline (open at the base) to [p].
_Digit _digit(
  RigPath p,
  double bx,
  double by,
  double ang,
  List<double> lens,
  List<double> ws,
  double bend,
) {
  final n = lens.length;
  final j = <double>[bx, by], dv = <double>[], nv = <double>[];
  var a = ang;
  for (var i = 0; i < n; i++) {
    final c = -math.sin(a * _rad), s = math.cos(a * _rad);
    dv.addAll([c, s]);
    nv.addAll([s, -c]);
    j.addAll([j[2 * i] + c * lens[i], j[2 * i + 1] + s * lens[i]]);
    a += bend;
  }
  final r = <double>[], lf = <double>[];
  void add(double px, double py, double nx, double ny, double w) {
    r.addAll([px + nx * w, py + ny * w]);
    lf.addAll([px - nx * w, py - ny * w]);
  }

  add(j[0], j[1], nv[0], nv[1], ws[0]);
  add((j[0] + j[2]) / 2, (j[1] + j[3]) / 2, nv[0], nv[1], (ws[0] + ws[1]) / 2 * .93);
  for (var i = 1; i < n; i++) {
    if (lens[i] > 1.6) {
      final (ux, uy) = _un(nv[2 * i - 2] + nv[2 * i], nv[2 * i - 1] + nv[2 * i + 1]);
      add(j[2 * i], j[2 * i + 1], ux, uy, ws[i]);
    }
  }
  final wt = ws[n], dlx = dv[2 * n - 2], dly = dv[2 * n - 1];
  final nlx = nv[2 * n - 2], nly = nv[2 * n - 1];
  final ex = j[2 * n], ey = j[2 * n + 1];
  final k = wt * .56;
  add(ex - dlx * wt, ey - dly * wt, nlx, nly, wt);
  final m = r.length ~/ 2 - 1;
  p.m(r[0], r[1]);
  _crp(p, r);
  p
    ..c(r[2 * m] + dlx * k, r[2 * m + 1] + dly * k, ex + nlx * k, ey + nly * k, ex, ey)
    ..c(
      ex - nlx * k,
      ey - nly * k,
      lf[2 * m] + dlx * k,
      lf[2 * m + 1] + dly * k,
      lf[2 * m],
      lf[2 * m + 1],
    );
  final rev = <double>[
    for (var i = lf.length ~/ 2 - 1; i >= 0; i--) ...[lf[2 * i], lf[2 * i + 1]],
  ];
  _crp(p, rev);
  return _Digit(j, dv, nv, ex, ey, wt, lens);
}

/// Catmull-Rom through flattened points, as cubics; end points doubled.
void _crp(RigPath p, List<double> pts) {
  final n = pts.length ~/ 2;
  for (var i = 0; i < n - 1; i++) {
    final a = i > 0 ? i - 1 : i, b = i, c = i + 1, d = i + 2 < n ? i + 2 : i + 1;
    p.c(
      pts[2 * b] + (pts[2 * c] - pts[2 * a]) / 6,
      pts[2 * b + 1] + (pts[2 * c + 1] - pts[2 * a + 1]) / 6,
      pts[2 * c] - (pts[2 * d] - pts[2 * b]) / 6,
      pts[2 * c + 1] - (pts[2 * d + 1] - pts[2 * b + 1]) / 6,
      pts[2 * c],
      pts[2 * c + 1],
    );
  }
}

void _nail(RigPath nails, _Digit g, double maxLen) {
  final ax = g.dv[4], ay = g.dv[5], bx = g.nv[4], by = g.nv[5], q = g.lens[2];
  final nl = math.min(q * .55, maxLen), wn = g.wt * .7;
  final cx = g.ex - ax * (g.wt * .4 + nl / 2), cy = g.ey - ay * (g.wt * .4 + nl / 2), h = nl / 2;
  nails
    ..m(cx - ax * h + bx * wn, cy - ay * h + by * wn)
    ..l(cx + ax * h * .5 + bx * wn, cy + ay * h * .5 + by * wn)
    ..q(
      cx + ax * h * 1.5,
      cy + ay * h * 1.5,
      cx + ax * h * .5 - bx * wn,
      cy + ay * h * .5 - by * wn,
    )
    ..l(cx - ax * h - bx * wn, cy - ay * h - by * wn)
    ..q(cx - ax * (h + 1.2), cy - ay * (h + 1.2), cx - ax * h + bx * wn, cy - ay * h + by * wn)
    ..z()
    ..space();
}

const _palmLines =
    'M4 26 C-1.5 20 -2 10 3.5 1 M-12 21 C-6 24.5 2 24.5 9.5 20 M-11.5 15 C-4 17.5 3 16 8.5 11.5';
const _shadeBack = 'M-13.4 6 C-10 10 -10 22 -12.6 28 L-13.6 21 C-14.2 14 -14 9 -13.4 6 Z';
const _shadePalm = 'M12.4 3 C6 4 2 12 4.5 22 C9 20 13 16 13.6 12 C14.4 9 13.6 6 12.4 3 Z';
final _palmLinesPath = miraParsePath(_palmLines);
final _shadeBackPath = miraParsePath(_shadeBack);
final _shadePalmPath = miraParsePath(_shadePalm);

/// A hand from the spread, curl and flip of [p], rebuilt only when their
/// rounded key changes (from the unrounded values of that frame).
void drawHand(MiraRigOutput out, LimbParts s, Float64List p, HandCache cache) {
  final spread = p[5], curl = clamp((1 - p[6]) * 2, 0, 1), back = p[7] < 0;
  final key = '${jsFixed(spread, 2)},${jsFixed(curl, 2)},${back ? 1 : 0}';
  if (key == cache.key) return;
  cache.key = key;
  final f1c = math.cos(curl * 50 * _rad);
  final f2c = math.max(0.0, math.cos(curl * 125 * _rad));
  final f3c = math.max(0.0, math.cos(curl * 175 * _rad));
  final nails = out.begin(), cre = out.begin();
  for (var i = 0; i < 4; i++) {
    final f = fingers[i];
    final line = out.begin();
    final g = _digit(
      line,
      f.x,
      f.y,
      f.a + f.s * spread,
      [f.len * .44 * f1c, f.len * .31 * f2c, f.len * .25 * f3c],
      [f.w, f.w * .98, f.w * .9, f.w * .8],
      (f.x > 0 ? 1 : -1) * (2.5 + 6 * curl) * (i == 1 ? .4 : 1),
    );
    _closed(out, s.hoF[i], s.hfF[i], s.hlF[i], line);
    final q = g.lens[2];
    if (back) {
      if (q > 2.4) _nail(nails, g, 4.8);
      if (g.lens[1] > 2) {
        final jx = g.j[2], jy = g.j[3], d0x = g.dv[0], d0y = g.dv[1];
        final n0x = g.nv[0], n0y = g.nv[1], w1 = f.w * .6;
        cre
          ..m(jx + n0x * w1 - d0x * .9, jy + n0y * w1 - d0y * .9)
          ..q(jx + d0x * 1.1, jy + d0y * 1.1, jx - n0x * w1 - d0x * .9, jy - n0y * w1 - d0y * .9)
          ..space();
      }
      if (q > 2.4) {
        final jx = g.j[4], jy = g.j[5], d0x = g.dv[2], d0y = g.dv[3];
        final n0x = g.nv[2], n0y = g.nv[3], w1 = f.w * .55;
        cre
          ..m(jx + n0x * w1, jy + n0y * w1)
          ..q(jx + d0x * .9, jy + d0y * .9, jx - n0x * w1, jy - n0y * w1)
          ..space();
      }
      cre
        ..m(f.x - 2.7, f.y - 2)
        ..q(f.x, f.y + 1.4, f.x + 2.7, f.y - 2)
        ..space();
    } else {
      for (var jj = 1; jj < 3; jj++) {
        if (g.lens[jj] > 2) {
          final jx = g.j[2 * jj], jy = g.j[2 * jj + 1];
          final n0x = g.nv[2 * jj - 2], n0y = g.nv[2 * jj - 1], w1 = f.w * .78;
          cre
            ..m(jx + n0x * w1, jy + n0y * w1)
            ..l(jx - n0x * w1, jy - n0y * w1)
            ..space();
        }
      }
      cre
        ..m(f.x - f.w * .8, f.y + 1)
        ..l(f.x + f.w * .8, f.y + 1)
        ..space();
    }
  }
  // The thumb, from the heel of the hand; it folds in as the hand curls.
  final t1 = math.cos(curl * 40 * _rad), t2 = math.cos(curl * 70 * _rad);
  final line = out.begin();
  final g = _digit(
    line,
    11.2,
    7.5,
    -(30 + 24 * spread) + 18 * curl,
    [11.5, 10.5 * t1, 9 * t2],
    [4.7, 4.4, 3.9, 3.25],
    10 + 4 * curl,
  );
  final under = s.thumb(back), over = s.thumb(!back);
  _closed(out, under.ho, under.hf, under.hl, line);
  out
    ..clear(over.ho)
    ..clear(over.hf)
    ..clear(over.hl);
  if (back && g.lens[2] > 2.4) _nail(nails, g, 5);
  final jx = g.j[4], jy = g.j[5], n0x = g.nv[2], n0y = g.nv[3];
  cre
    ..m(jx + n0x * 2.6, jy + n0y * 2.6)
    ..l(jx - n0x * 2.6, jy - n0y * 2.6)
    ..space();
  out
    ..put(s.hnl, nails)
    ..put(s.hcr, cre);
  if (back) {
    out
      ..clear(s.hpl)
      ..putPath(s.hsP, _shadeBackPath, _shadeBack);
  } else {
    out
      ..putPath(s.hpl, _palmLinesPath, _palmLines)
      ..putPath(s.hsP, _shadePalmPath, _shadePalm);
  }
}

/// A digit's outline closed (`d + ' Z'`) for the outline and fill passes,
/// and open for its line.
void _closed(MiraRigOutput out, MiraSlot ho, MiraSlot hf, MiraSlot hl, RigPath line) {
  final before = out.slotPath(hl), kept = out.put(hl, line);
  final closed = identical(kept, before) && out.slotPath(ho) != null
      ? out.slotPath(ho)!
      : (Path.from(kept)..close());
  final text = '${line.svg} Z';
  out
    ..putPath(ho, closed, text)
    ..putPath(hf, closed, text);
}

/// One leg's eased pose and its last drawing.
final class LegState {
  LegState(List<double> pose) : q = Float64List.fromList(pose);
  final Float64List q;
  String k = '';
  bool changed = false;
  Path? th, sn;
  String thSvg = '', snSvg = '';
  double kx = 0, ky = 0, rk = 0, kf = 0;
}

/// A path command of a leg's outline: `M L C Q A Z` with absolute points.
final class _Cmd {
  const _Cmd(this.k, [this.v = const [], this.r = 0]);
  final String k;
  final List<double> v;
  final double r;
}

/// rig.js `ser`: [cmds] moved by (ox, oy), letters glued to the numbers.
void _ser(RigPath p, List<_Cmd> cmds, double ox, double oy) {
  for (final c in cmds) {
    final v = c.v;
    switch (c.k) {
      case 'M':
        p.m(v[0] + ox, v[1] + oy);
      case 'L':
        p.l(v[0] + ox, v[1] + oy);
      case 'C':
        p.c(v[0] + ox, v[1] + oy, v[2] + ox, v[3] + oy, v[4] + ox, v[5] + oy);
      case 'Q':
        p.q(v[0] + ox, v[1] + oy, v[2] + ox, v[3] + oy);
      case 'A':
        p.a(c.r, jsNumber(c.r), v[0] + ox, v[1] + oy);
      case 'Z':
        p.z();
    }
  }
}

/// Draws one leg from its eased pose. A still leg whose foot does not bob
/// keeps its last drawing ([LegState.changed] false).
void drawLeg(MiraRigOutput out, LimbParts s, LegState c, double t, {required bool reduce}) {
  final q = c.q;
  final key = StringBuffer();
  for (var i = 0; i < 7; i++) {
    key
      ..write(jsFixed(q[i], 2))
      ..write(',');
  }
  final k = key.toString();
  if (!(q[5] > .6 && !reduce) && k == c.k) {
    c.changed = false;
    return;
  }
  c
    ..k = k
    ..changed = true;
  final hip = s.left ? hipL : hipR;
  final hx = hip.x, hy0 = hip.y, kx = q[0], ky = q[1];
  var ax = q[2], ay = q[3];
  final kf = clamp(q[6], 0, 1);
  final ff = clamp(1 - jsHypot(kx - hx, ky - hy0) / 166, 0, 1);
  final rh = 33 - 6 * ff, rk = 22 + 7 * ff, rs = 22 - .5 * kf;
  const ra = 15.5;
  // A foot that hangs free bobs gently.
  final bob = reduce ? 0.0 : clamp((q[5] - .6) / .3, 0, 1), ph = t * 1.25;
  final dA = bob * 1.7 * math.sin(ph) * _rad, fa = (q[4] + bob * 5 * math.sin(ph + .7)) * _rad;
  if (bob > 0) {
    final rx = ax - kx, ry = ay - ky, cs = math.cos(dA), sn = math.sin(dA);
    ax = kx + rx * cs - ry * sn;
    ay = ky + rx * sn + ry * cs;
  }
  final (tx, ty) = _un(kx - hx, ky - hy0);
  final nx = -ty, ny = tx;
  final (vx, vy) = _un(ax - kx, ay - ky);
  final wx = -vy, wy = vx;

  // The shoe: a flat seen from above.
  final f0x = ax + 10 * vx, f0y = ay + 10 * vy, fx = -math.sin(fa), fy = math.cos(fa);
  final gx = fy, gy = -fx;
  final fr = clamp((.95 - q[5]) / .53, 0, 1), len = 56 * q[5];
  final hw = 12.5 + 4.5 * fr, hb = 8.5 + 1.5 * fr, hy = 10 - 2 * fr, ow = hw * .6, ob = hb * .72;
  final t2 = .46 + .26 * fr;
  double mx(double x, double y) => f0x + x * gx + y * fx;
  double my(double x, double y) => f0y + x * gy + y * fy;
  final yh = -hy - 3.5, yw = .3 * len, a1 = (yw - yh) * .55, a2 = (len - yw) * (.5 + .2 * fr);
  void cm(RigPath p, double x1, double y1, double x2, double y2, double x3, double y3) =>
      p.c(mx(x1, y1), my(x1, y1), mx(x2, y2), my(x2, y2), mx(x3, y3), my(x3, y3));
  final shoe = out.begin()..m(mx(0, yh), my(0, yh));
  cm(shoe, -hb * 1.1, yh, -hw, yw - a1, -hw, yw);
  cm(shoe, -hw, yw + a2, -hw * t2, len, 0, len);
  cm(shoe, hw * t2, len, hw, yw + a2, hw, yw);
  cm(shoe, hw, yw - a1, hb * 1.1, yh, 0, yh);
  shoe.z();
  out.put(s.gSh, shoe);
  final top = out.begin()..m(mx(-ob, 2 - hy), my(-ob, 2 - hy));
  cm(top, -ow, -hy * .2, -ow, .2 * len, -ow * .86, .34 * len);
  cm(top, -ow * .6, .5 * len, ow * .6, .5 * len, ow * .86, .34 * len);
  cm(top, ow, .2 * len, ow, -hy * .2, ob, 2 - hy);
  top.z();
  out.put(s.gOp, top);
  final hi = out.begin()..m(mx(-hw * .4, .78 * len), my(-hw * .4, .78 * len));
  cm(hi, -hw * .2, .71 * len, hw * .2, .71 * len, hw * .4, .78 * len);
  out.put(s.gHi, hi);
  final sole = out.begin()..m(mx(-hw * .9, .68 * len), my(-hw * .9, .68 * len));
  cm(sole, -hw * .84, len + .6, -hw * .36, len + 2.3, 0, len + 2.3);
  cm(sole, hw * .36, len + 2.3, hw * .84, len + .6, hw * .9, .68 * len);
  out
    ..put(s.gSo, sole)
    ..opacity(s.gSo, clamp((fr - .3) / .5, 0, 1), 2);
  final scx = f0x + .55 * len * fx, scy = math.max(f0y + len * fy + 2, 848.0), srx = 17 + 6 * fr;
  final qcx = quant(scx, 10), qcy = quant(scy, 10), qrx = quant(srx, 10);
  out
    ..shape(s.fS, Path()..addOval(Rect.fromLTRB(qcx - qrx, qcy - 5.5, qcx + qrx, qcy + 5.5)))
    ..opacity(s.fS, .12 + .16 * fr, 2);
  if (out.svg) {
    out
      ..attr('${s.fS.name}.cx', jsFixed(scx, 1))
      ..attr('${s.fS.name}.cy', jsFixed(scy, 1))
      ..attr('${s.fS.name}.rx', jsFixed(srx, 1));
  }
  final a1x = ax - 4 * vx + 8.5 * wx, a1y = ay - 4 * vy + 8.5 * wy;
  final a2x = ax - 4 * vx - 8.5 * wx, a2y = ay - 4 * vy - 8.5 * wy;
  final b1x = f0x + 8.2 * wx, b1y = f0y + 8.2 * wy, b2x = f0x - 8.2 * wx, b2y = f0y - 8.2 * wy;
  out
    ..put(
      s.gAn,
      out.begin()
        ..m(a1x, a1y)
        ..l(b1x, b1y)
        ..a(8.2, '8.2', b2x, b2y)
        ..l(a2x, a2y)
        ..z(),
    )
    ..put(
      s.gAnl,
      out.begin()
        ..m(a1x, a1y)
        ..l(b1x, b1y)
        ..m(a2x, a2y)
        ..l(b2x, b2y),
    );

  // Knee: one outline through a straight knee, a rounded knee on a bent one.
  final (bx, by) = _un(nx + wx, ny + wy);
  final (nkx, nky) = _un(lerp(bx, nx, kf), lerp(by, ny, kf));
  final (wkx, wky) = _un(lerp(bx, wx, kf), lerp(by, wy, kf));
  final t1x = hx + rh * nx, t1y = hy0 + rh * ny, t4x = hx - rh * nx, t4y = hy0 - rh * ny;
  final t2x = kx + rk * nkx, t2y = ky + rk * nky, t3x = kx - rk * nkx, t3y = ky - rk * nky;
  final s1x = kx + rs * wkx, s1y = ky + rs * wky, s4x = kx - rs * wkx, s4y = ky - rs * wky;
  final s2x = ax + ra * wx, s2y = ay + ra * wy, s3x = ax - ra * wx, s3y = ay - ra * wy;
  final (eLx, eLy) = _un(t2x - t1x, t2y - t1y);
  final (eRx, eRy) = _un(t3x - t4x, t3y - t4y);
  final (fLx, fLy) = _un(s2x - s1x, s2y - s1y);
  final (fRx, fRy) = _un(s3x - s4x, s3y - s4y);
  final dL = jsHypot(t2x - t1x, t2y - t1y) / 3, dR = jsHypot(t3x - t4x, t3y - t4y) / 3;
  final gL = jsHypot(s2x - s1x, s2y - s1y) / 3, gR = jsHypot(s3x - s4x, s3y - s4y) / 3;
  final (mLx, mLy) = _un(eLx + fLx, eLy + fLy);
  final (mRx, mRy) = _un(eRx + fRx, eRy + fRy);
  final (uLx, uLy) = _un(lerp(mLx, eLx, kf), lerp(mLy, eLy, kf));
  final (uRx, uRy) = _un(lerp(mRx, eRx, kf), lerp(mRy, eRy, kf));
  final (zLx, zLy) = _un(lerp(mLx, fLx, kf), lerp(mLy, fLy, kf));
  final (zRx, zRy) = _un(lerp(mRx, fRx, kf), lerp(mRy, fRy, kf));
  // Thighs swell a little: the hip curve outside; inside they stay together
  // for a while when she stands.
  final bi = 1.5 + 2.5 * (1 - kf), bP = s.left ? 2.0 : bi, bM = s.left ? bi : 2.0;
  final cq = rk * lerp(.2, .58, kf), tq = rk * .96;
  List<_Cmd> thigh(double ext) {
    final exx = tx * ext, eyy = ty * ext, qx = kx + tx * (tq + ext), qy = ky + ty * (tq + ext);
    final hasExt = ext != 0 && !ext.isNaN;
    return [
      _Cmd('M', [t1x, t1y]),
      _Cmd('C', [
        t1x + eLx * dL + nx * bP,
        t1y + eLy * dL + ny * bP,
        t2x - uLx * dL,
        t2y - uLy * dL,
        t2x,
        t2y,
      ]),
      if (hasExt) _Cmd('L', [t2x + exx, t2y + eyy]),
      _Cmd('C', [t2x + exx + tx * cq, t2y + eyy + ty * cq, qx + nkx * cq, qy + nky * cq, qx, qy]),
      _Cmd('C', [
        qx - nkx * cq,
        qy - nky * cq,
        t3x + exx + tx * cq,
        t3y + eyy + ty * cq,
        t3x + exx,
        t3y + eyy,
      ]),
      if (hasExt) _Cmd('L', [t3x, t3y]),
      _Cmd('C', [
        t3x - uRx * dR,
        t3y - uRy * dR,
        t4x + eRx * dR - nx * bM,
        t4y + eRy * dR - ny * bM,
        t4x,
        t4y,
      ]),
      _Cmd('A', [t1x, t1y], rh),
      const _Cmd('Z'),
    ];
  }

  final sn = [
    _Cmd('M', [s1x, s1y]),
    _Cmd('C', [
      s1x + zLx * gL + wx * 1.2,
      s1y + zLy * gL + wy * 1.2,
      s2x - fLx * gL,
      s2y - fLy * gL,
      s2x,
      s2y,
    ]),
    _Cmd('Q', [ax + 3.5 * vx, ay + 3.5 * vy, s3x, s3y]),
    _Cmd('C', [
      s3x - fRx * gR,
      s3y - fRy * gR,
      s4x + zRx * gR - wx * 1.2,
      s4y + zRy * gR - wy * 1.2,
      s4x,
      s4y,
    ]),
    const _Cmd('Z'),
  ];
  // Form shading: the shape moved sideways and cut out of itself leaves a
  // band along the shaded edge.
  final kT = nx * lightX + ny * lightY;
  final gT = nx * (lightX - .25) + ny * lightY >= 0 ? 1.0 : -1.0;
  final dT = 5 + 6 * kT.abs(), hT = 2 + 1.6 * kT.abs();
  final kS = wx * lightX + wy * lightY;
  final gS = wx * (lightX - .25) + wy * lightY >= 0 ? 1.0 : -1.0;
  final dS = 5 + 6 * kS.abs(), hS = 2 + 1.6 * kS.abs();
  final th0 = thigh(0), the = thigh((1 - kf) * (rk + dT + 2));
  final thF = out.begin(glued: true);
  _ser(thF, th0, 0, 0);
  final snF = out.begin(glued: true);
  _ser(snF, sn, 0, 0);
  final shinPath = out.put(s.gSn, snF);
  out.putPath(s.cSn, shinPath, snF.svg);
  final snd = out.begin(glued: true);
  _ser(snd, sn, 0, 0);
  _ser(snd, sn, -gS * dS * wx, -gS * dS * wy);
  final snh = out.begin(glued: true);
  _ser(snh, sn, 0, 0);
  _ser(snh, sn, gS * hS * wx, gS * hS * wy);
  final ks = out.begin(glued: true);
  _ser(ks, th0, -2.5, 6.5);
  final snl = out.begin(glued: true);
  _ser(snl, sn.sublist(0, 4), 0, 0);
  out
    ..put(s.gSnd, snd)
    ..put(s.gSnh, snh)
    ..put(s.gKs, ks)
    ..opacity(s.gKs, .2 * kf, 2)
    ..putPath(s.gSno, out.put(s.gSnl, snl), snl.svg)
    ..opacity(s.gSno, 1 - kf, 2)
    ..put(
      s.gHm,
      out.begin()
        ..m(ax - 5 * vx + (ra + .4) * wx, ay - 5 * vy + (ra + .4) * wy)
        ..q(
          ax - 1.5 * vx,
          ay - 1.5 * vy,
          ax - 5 * vx - (ra + .4) * wx,
          ay - 5 * vy - (ra + .4) * wy,
        ),
    )
    ..opacity(s.gThp, .16 * ff, 3);
  final thighPath = out.put(s.gTh, thF);
  out
    ..putPath(s.cTh, thighPath, thF.svg)
    ..putPath(s.gThp, thighPath, thF.svg);
  final thd = out.begin(glued: true);
  _ser(thd, th0, 0, 0);
  _ser(thd, the, -gT * dT * nx, -gT * dT * ny);
  final thh = out.begin(glued: true);
  _ser(thh, th0, 0, 0);
  _ser(thh, the, gT * hT * nx, gT * hT * ny);
  final thl = out.begin(glued: true);
  _ser(
    thl,
    [
      th0[0],
      th0[1],
      _Cmd('M', [t3x, t3y]),
      th0[4],
      th0[5],
    ],
    0,
    0,
  );
  final kn = out.begin(glued: true);
  _ser(
    kn,
    [
      _Cmd('M', [t2x, t2y]),
      th0[2],
      th0[3],
    ],
    0,
    0,
  );
  out
    ..put(s.gThd, thd)
    ..put(s.gThh, thh)
    ..put(s.gThl, thl)
    ..put(s.gKn, kn)
    ..opacity(s.gKn, kf, 2);
  final bs = vx * nx + vy * ny >= 0 ? 1.0 : -1.0, sb = (tx * vy - ty * vx).abs();
  double fox(double a, double l) => kx + tx * a + bs * nx * l;
  double foy(double a, double l) => ky + ty * a + bs * ny * l;
  out
    ..put(
      s.gFd,
      out.begin()
        ..m(fox(-1.5, rk - 2), foy(-1.5, rk - 2))
        ..q(
          fox(-rk * .12, rk * .6),
          foy(-rk * .12, rk * .6),
          fox(-rk * .46, rk * .42),
          foy(-rk * .46, rk * .42),
        ),
    )
    ..opacity(s.gFd, .45 * kf * clamp((sb - .3) / .3, 0, 1), 2);
  c
    ..th = thighPath
    ..thSvg = thF.svg
    ..sn = shinPath
    ..snSvg = snF.svg
    ..kx = kx
    ..ky = ky
    ..rk = rk
    ..kf = kf;
}
