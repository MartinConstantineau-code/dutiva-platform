/// The prototype's arithmetic, where it decides what the rig draws: JS number
/// formatting (the SVG renderer drew the formatted numbers, and three caches
/// compare them), `Math.round`, and V8's `Math.exp` and `Math.hypot`, whose
/// last bit shows in the thigh's arc radius (printed at full precision).
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// JS `x.toFixed(digits)`. Dart's [double.toStringAsFixed] uses the same
/// conversion as V8 except for negative zero, which JS prints unsigned.
String jsFixed(double x, int digits) => (x == 0 ? 0.0 : x).toStringAsFixed(digits);

/// JS `String(x)`: shortest round-trip digits, integral values without `.0`.
String jsNumber(double x) {
  if (x == x.truncateToDouble() && x.abs() < 1e21) return x.toInt().toString();
  return x.toString();
}

/// JS `Math.round`: the nearest integer, ties toward +infinity.
double jsRound(double x) {
  final f = x.floorToDouble();
  return x - f >= 0.5 ? f + 1 : f;
}

/// JS `Math.max(a, Math.min(b, v))`, written out: `num.clamp` can return
/// -0.0 where JS gives +0 and treats NaN differently.
double clamp(double v, double a, double b) => math.max(a, math.min(b, v));

double lerp(double a, double b, double t) => a + (b - a) * t;

/// [v] rounded to [scale] (10 for one decimal): what the renderer drew from
/// the prototype's printed number, give or take an exact binary tie.
double quant(double v, double scale) => (v * scale).roundToDouble() / scale;

/// V8's `Math.hypot` for two arguments: normalised by the larger and summed
/// with Kahan compensation (not `sqrt(x*x + y*y)`, nor C's `hypot`).
double jsHypot(double x, double y) {
  final ax = x.abs(), ay = y.abs();
  if (ax.isInfinite || ay.isInfinite) return double.infinity;
  if (ax.isNaN || ay.isNaN) return double.nan;
  final m = math.max(ax, ay);
  if (m == 0) return 0;
  // Two Kahan steps, x first, as V8 sums its arguments in order.
  var n = ax / m;
  var s = n * n;
  var sum = s;
  var c = (sum - 0.0) - s;
  n = ay / m;
  s = n * n - c;
  final p = sum + s;
  sum = p;
  return math.sqrt(sum) * m;
}

final _words = ByteData(8);
const _ln2Hi = [6.93147180369123816490e-01, -6.93147180369123816490e-01];
const _ln2Lo = [1.90821492927058770002e-10, -1.90821492927058770002e-10];
const _halF = [0.5, -0.5];
const _invLn2 = 1.44269504088896338700e+00;
const _p1 = 1.66666666666666019037e-01;
const _p2 = -2.77777777770155933842e-03;
const _p3 = 6.61375632143793436117e-05;
const _p4 = -1.65339022054652515390e-06;
const _p5 = 4.13813679705723846039e-08;

/// V8's `Math.exp` (fdlibm's `__ieee754_exp`), bit for bit. Every easing
/// step is `1 - exp(-dt * rate)`; the platform's `exp` differs from V8's in
/// the last bit for about one input in ten.
double jsExp(double x) {
  _words.setFloat64(0, x);
  var hx = _words.getUint32(0);
  final xsb = (hx >> 31) & 1;
  hx &= 0x7fffffff;
  if (hx >= 0x40862E42) {
    if (hx >= 0x7ff00000) return x.isNaN ? x : (xsb == 0 ? x : 0.0);
    if (x > 7.09782712893383973096e+02) return double.infinity;
    if (x < -7.45133219101941108420e+02) return 0;
  }
  var hi = 0.0, lo = 0.0;
  var k = 0;
  if (hx > 0x3fd62e42) {
    if (hx < 0x3FF0A2B2) {
      hi = x - _ln2Hi[xsb];
      lo = _ln2Lo[xsb];
      k = 1 - xsb - xsb;
    } else {
      k = (_invLn2 * x + _halF[xsb]).truncate();
      final t = k.toDouble();
      hi = x - t * _ln2Hi[0];
      lo = t * _ln2Lo[0];
    }
    x = hi - lo;
  } else if (hx < 0x3e300000) {
    return 1.0 + x;
  }
  final t = x * x;
  final c = x - t * (_p1 + t * (_p2 + t * (_p3 + t * (_p4 + t * _p5))));
  if (k == 0) return 1.0 - ((x * c) / (c - 2.0) - x);
  final y = 1.0 - ((lo - (x * c) / (2.0 - c)) - hi);
  if (k >= -1021) {
    _words
      ..setUint32(0, 0x3ff00000 + (k << 20))
      ..setUint32(4, 0);
    return y * _words.getFloat64(0);
  }
  _words
    ..setUint32(0, 0x3ff00000 + ((k + 1000) << 20))
    ..setUint32(4, 0);
  return y * _words.getFloat64(0) * 9.33263618503218878990e-302;
}

/// `1 - exp(-dt * rate)`: the share of the way an eased value moves in [dt].
double easeK(double dt, double rate) => 1 - jsExp(-dt * rate);
