// The pieces of Python the Mira generators rely on, bit for bit: CPython's
// random.Random(int) (MT19937 seeded by init_by_array), '%.<d>f' (correctly
// rounded, ties to even), str() of a number, round(), and the generators'
// own text helpers jit() and mir(). Part of the port of the Mira handoff's
// avatar/build.py, face.py and room.py (2026-11-12; original artwork, no
// third-party art).

import 'dart:math' as math;

/// CPython's random.Random(int seed), bit for bit (MT19937, init_by_array,
/// genrand_res53).
final class PyRandom {
  PyRandom(int seed) {
    _initGenrand(19650218);
    var n = seed.abs();
    final key = <int>[];
    do {
      key.add(n & 0xFFFFFFFF);
      n >>= 32;
    } while (n > 0);
    var i = 1, j = 0;
    for (var k = _n > key.length ? _n : key.length; k > 0; k--) {
      final p = _mt[i - 1] ^ (_mt[i - 1] >>> 30);
      _mt[i] = ((_mt[i] ^ _mul32(p, 1664525)) + key[j] + j) & 0xFFFFFFFF;
      i++;
      j++;
      if (i >= _n) {
        _mt[0] = _mt[_n - 1];
        i = 1;
      }
      if (j >= key.length) j = 0;
    }
    for (var k = _n - 1; k > 0; k--) {
      final p = _mt[i - 1] ^ (_mt[i - 1] >>> 30);
      _mt[i] = ((_mt[i] ^ _mul32(p, 1566083941)) - i) & 0xFFFFFFFF;
      i++;
      if (i >= _n) {
        _mt[0] = _mt[_n - 1];
        i = 1;
      }
    }
    _mt[0] = 0x80000000;
  }

  static const _n = 624, _m = 397;
  final _mt = List<int>.filled(_n, 0);
  int _mti = _n + 1;

  static int _mul32(int a, int b) =>
      ((((a >>> 16) * b & 0xFFFF) << 16) + (a & 0xFFFF) * b) & 0xFFFFFFFF;

  void _initGenrand(int s) {
    _mt[0] = s & 0xFFFFFFFF;
    for (var i = 1; i < _n; i++) {
      _mt[i] = (_mul32(_mt[i - 1] ^ (_mt[i - 1] >>> 30), 1812433253) + i) & 0xFFFFFFFF;
    }
    _mti = _n;
  }

  /// genrand_uint32.
  int next() {
    if (_mti >= _n) {
      int y, kk = 0;
      for (; kk < _n - _m; kk++) {
        y = (_mt[kk] & 0x80000000) | (_mt[kk + 1] & 0x7FFFFFFF);
        _mt[kk] = _mt[kk + _m] ^ (y >>> 1) ^ ((y & 1) != 0 ? 0x9908B0DF : 0);
      }
      for (; kk < _n - 1; kk++) {
        y = (_mt[kk] & 0x80000000) | (_mt[kk + 1] & 0x7FFFFFFF);
        _mt[kk] = _mt[kk + (_m - _n)] ^ (y >>> 1) ^ ((y & 1) != 0 ? 0x9908B0DF : 0);
      }
      y = (_mt[_n - 1] & 0x80000000) | (_mt[0] & 0x7FFFFFFF);
      _mt[_n - 1] = _mt[_m - 1] ^ (y >>> 1) ^ ((y & 1) != 0 ? 0x9908B0DF : 0);
      _mti = 0;
    }
    var y = _mt[_mti++];
    y ^= y >>> 11;
    y ^= (y << 7) & 0x9D2C5680;
    y ^= (y << 15) & 0xEFC60000;
    y ^= y >>> 18;
    return y & 0xFFFFFFFF;
  }

  /// random(): 53 random bits in [0, 1).
  double random() {
    final a = next() >>> 5, b = next() >>> 6;
    return (a * 67108864.0 + b) * (1.0 / 9007199254740992.0);
  }

  /// uniform(a, b) = a + (b - a) * random(), in that order. The Python passes
  /// ints as well as floats; the value is the same.
  double uniform(num a, num b) => a + (b - a) * random();

  /// _randbelow(n) by getrandbits: k = n.bit_length(), redraw while r >= n.
  int _below(int n) {
    final k = n.bitLength;
    var r = next() >>> (32 - k);
    while (r >= n) {
      r = next() >>> (32 - k);
    }
    return r;
  }

  /// getrandbits(k), k <= 32.
  int getrandbits(int k) => next() >>> (32 - k);

  T choice<T>(List<T> seq) => seq[_below(seq.length)];
}

/// Python's '%.<d>f': correctly rounded, ties to even. Dart's toStringAsFixed
/// rounds an exact tie away from zero; such ties occur in this art (the
/// curtain hems at x = 378.25 and 559.25).
String pyFixed(num v, int d) {
  final s = v.toStringAsFixed(d);
  final q = v.abs() * (1 << (d + 1)); // exact: a power of two
  final tie = q == q.truncateToDouble() && q % 2 == 1; // abs(v) * 10^d ends in exactly .5
  if (!tie) return s;
  final last = s.codeUnitAt(s.length - 1) - 48;
  // Dart went away from zero onto an odd digit; ties to even wants the one below.
  return last.isOdd ? '${s.substring(0, s.length - 1)}${last - 1}' : s;
}

/// '%.1f', the format of almost every coordinate.
String f1(num v) => pyFixed(v, 1);

/// '%d' of an int (every '%d' argument in the generators is an int).
String pyD(num v) {
  if (v is! int) throw ArgumentError('%d of a non-int: $v');
  return '$v';
}

/// Python's '%s' / str() of a number: an int as written, a float as its
/// shortest round-trip repr (Dart's toString gives the same digits for the
/// magnitudes in this art; both print 2.0 as "2.0").
String pyStr(num v) {
  if (v is int) return '$v';
  final a = v.abs();
  if (a != 0 && (a < 1e-4 || a >= 1e16)) throw ArgumentError('repr of $v needs an exponent');
  return '$v';
}

/// Python's round(x) for a float: to the nearest integer, ties to even.
int pyRound(double x) {
  final f = x.floorToDouble(), r = x - f;
  return (r > .5 || (r == .5 && f % 2 != 0) ? f + 1 : f).toInt();
}

/// math.radians: CPython multiplies by a precomputed pi / 180.
double radians(num deg) => deg * (math.pi / 180);

/// math.degrees: CPython multiplies by a precomputed 180 / pi.
double degrees(num rad) => rad * (180 / math.pi);

final _num = RegExp(r'-?\d+\.?\d*');

/// The generators' jit(d, amp, seed): every match of `-?\d+\.?\d*`, in order,
/// becomes '%.1f' % (float(m) + rng.uniform(-amp, amp)), one fresh
/// random.Random(seed) per path. It cannot read a number written with a
/// leading dot; none of the jittered paths has one (checked).
String jit(String d, num amp, int seed) {
  if (RegExp(r'(^|[^0-9])\.\d').hasMatch(d)) {
    throw ArgumentError('jit cannot read a leading-dot number: $d');
  }
  final r = PyRandom(seed);
  return d.replaceAllMapped(_num, (m) => f1(_float(m[0]!) + r.uniform(-amp, amp)));
}

double _float(String s) => double.parse(s.endsWith('.') ? '${s}0' : s);

/// room.py's mir(d) (and build.py's dead mirror()): split into
/// `[A-Za-z]|-?\d+\.?\d*` tokens; numbers at even positions since the last
/// letter (x) become '%.1f' % (600 - x), odd ones (y) stay as written; every
/// token joined with one space.
String mir(String d) {
  final out = <String>[];
  var i = 0;
  for (final m in RegExp(r'[A-Za-z]|-?\d+\.?\d*').allMatches(d)) {
    final t = m[0]!;
    if (RegExp(r'^[A-Za-z]').hasMatch(t)) {
      out.add(t);
      i = 0;
    } else {
      out.add(i % 2 == 0 ? f1(600 - _float(t)) : t);
      i += 1;
    }
  }
  return out.join(' ');
}
