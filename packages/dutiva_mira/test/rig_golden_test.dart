// The rig against the prototype itself: every attribute string avatar/rig.js
// writes, recorded by running a copy of it under Node with a stubbed DOM
// (test/goldens/README.md), compared exactly.
//
// rig_parts.json calls the part functions directly (eyes, mouths, the jaw,
// arms with their hands, legs); rig_frames.json runs the whole frame loop
// for 749 frames from load (easing, blinks and glances on a fixed random
// sequence, two spoken lines with their events, every view, both poses, a
// panel growing, a resize) and checks 24 of them.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:dutiva_mira/art.dart' show miraFaceOutline;
import 'package:dutiva_mira/src/names.dart';
import 'package:dutiva_mira/src/voice.dart';
import 'package:dutiva_mira/src/rig/rig.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _load(String name) =>
    jsonDecode(File('test/goldens/$name').readAsStringSync()) as Map<String, dynamic>;

/// A golden entry's attributes with the ones it dropped as aliases (written
/// by the prototype from another attribute's value) put back.
Map<String, String> _expand(Map<String, dynamic> entry, String key, Map<String, dynamic> aliases) {
  final attrs = entry[key] as Map<String, dynamic>;
  final out = {for (final e in attrs.entries) e.key: e.value as String};
  for (final k in (entry['aliased'] as List).cast<String>()) {
    final [src as String, rule as String] = aliases[k] as List;
    final v = attrs[src] as String;
    out[k] = rule == 'Z' ? (v.isEmpty ? '' : '$v Z') : v;
  }
  return out;
}

/// Where two attribute maps differ, for a readable failure.
List<String> _diff(Map<String, String> want, Map<String, String> got) => [
  for (final k in {...want.keys, ...got.keys}.toList()..sort())
    if (want[k] != got[k]) '$k\n    want: ${want[k]}\n    got:  ${got[k]}',
];

List<double> _nums(Object? list) => [for (final v in list! as List) (v as num).toDouble()];

void main() {
  group('parts', () {
    final golden = _load('rig_parts.json');
    final aliases = golden['aliases'] as Map<String, dynamic>;
    // One rig for every case, in order, as the recording ran: the jaw's and
    // the hands' caches carry from one call to the next.
    final rig = MiraRig(t: 1, svg: true);
    final cases = golden['cases'] as List;
    for (var i = 0; i < cases.length; i++) {
      final c = cases[i] as Map<String, dynamic>;
      final args = c['args'] as List;
      test('#$i ${c['fn']} ${jsonEncode(args)}', () {
        rig.out.writes = {};
        Object? ret;
        switch (c['fn']) {
          case 'eye':
            final [s, _, ...n] = args;
            final [open, squint, gx, gy] = _nums(n);
            rig.debugEye(s == 'L', open, squint, gx, gy);
          case 'mouth':
            final [o, w, sm, tk, tg] = _nums(args);
            rig.debugMouth(o, w, sm, tk, tg);
          case 'jaw':
            rig.debugJaw(_nums(args).single);
          case 'arm':
            final [s, ix, t, sxB, syB, by, breath, g, pose] = args;
            final tt = (t as num).toDouble();
            final wag = g == 'wave' && s == 'R' ? math.sin(tt * 9) * 14 : 0.0;
            final idle = 1 * math.sin(tt * .8 + (ix as int) * 2) + 0;
            rig.debugArm(s == 'L', _nums(pose), (
              wag: wag,
              idle: idle,
              breath: (breath as num).toDouble(),
              sxB: (sxB as num).toDouble(),
              syB: (syB as num).toDouble(),
              by: (by as num).toDouble(),
            ));
          case 'leg':
            final [s, t, pose] = args;
            final c = rig.debugLeg(s == 'L', _nums(pose), (t as num).toDouble());
            ret = {
              'ch': c.changed ? 1 : 0,
              if (c.changed) ...{
                'th': c.thSvg,
                'sn': c.snSvg,
                'kx': c.kx,
                'ky': c.ky,
                'rk': c.rk,
                'kf': c.kf,
              },
            };
        }
        final want = _expand(c, 'writes', aliases);
        final got = rig.out.writes!;
        expect(_diff(want, got), isEmpty);
        if (ret != null) {
          final r = c['ret'] as Map<String, dynamic>;
          final w = {
            'ch': r['ch'],
            if (r['ch'] == 1) ...{
              'th': r['th'],
              'sn': r['sn'],
              'kx': (r['kx'] as num).toDouble(),
              'ky': (r['ky'] as num).toDouble(),
              'rk': (r['rk'] as num).toDouble(),
              'kf': (r['kf'] as num).toDouble(),
            },
          };
          expect(ret, w);
        }
      });
    }
  });

  test('frames: 749 frames of the loop, 24 checked attribute by attribute', () {
    final golden = _load('rig_frames.json');
    final env = golden['env'] as Map<String, dynamic>;
    final aliases = golden['aliases'] as Map<String, dynamic>;
    final random = _nums(env['random']);
    var ri = 0;
    double rand() => random[ri++ % random.length];
    var w = (env['width'] as num).toDouble(), h = (env['height'] as num).toDouble();
    var bottom = (env['bottom'] as num).toDouble();
    Rect free() => Rect.fromLTWH(0, 70, w, math.max(160, h - bottom - 70));
    var ms = (env['loadMs'] as num).toDouble();
    final rig = MiraRig(
      t: ms / 1000,
      expression: MiraExpression.smile,
      fromNeutral: true,
      snapFirst: false,
      random: rand,
      svg: true,
    )..setFree(free(), snap: true);
    final checks = {
      for (final f in (golden['frames'] as List).cast<Map<String, dynamic>>())
        f['frame'] as int: _expand(f, 'attrs', aliases),
    };
    final want = <String, String>{
      for (final id in ['faceFill', 'faceClip', 'faceLine']) '$id.d': miraFaceOutline,
    };
    var n = 0, exact = false, checked = 0;
    for (final step in (golden['steps'] as List).cast<Map<String, dynamic>>()) {
      for (final op in step['do'] as List) {
        final [name as String, ...a] = op as List;
        switch (name) {
          case 'expr':
            rig.setExpr(MiraExpression.values.byName(a[0] as String));
          case 'gesture':
            rig.setGesture(MiraGesture.values.byName(a[0] as String));
          case 'pose':
            rig.setPose(MiraPose.values.byName(a[0] as String));
          case 'view':
            rig.setView(MiraView.values.byName(a[0] as String));
          case 'say':
            rig.lineBegan();
            if (a[0] != null) rig.setExpr(MiraExpression.values.byName(a[0] as String));
          case 'end':
            rig.lineFinished();
          case 'panel':
            bottom = (a[0] as num).toDouble();
            rig.setFree(free());
          case 'resize':
            w = (a[0] as num).toDouble();
            h = (a[1] as num).toDouble();
            rig.setFree(free(), snap: true);
          default:
            fail('unknown op $name');
        }
      }
      final voice = step['voice'] as Map<String, dynamic>?;
      for (var i = 0; i < (step['frames'] as int); i++) {
        ms += (step['dt'] as num).toDouble();
        n++;
        double d(String k) => (voice![k] as num).toDouble();
        if (voice != null) exact = voice['exact'] as bool;
        final v = voice == null
            ? VoiceFrame(exact: exact)
            : VoiceFrame(
                active: voice['active'] as bool,
                loading: voice['loading'] as bool,
                exact: exact,
                open: d('open'),
                wide: d('wide'),
                tuck: d('tuck'),
                tongue: d('tongue'),
                accent: d('accent'),
                started: i == 0 && step['start'] as bool,
                sentences: i == 0 ? step['sentences'] as int : 0,
              );
        rig.tick(ms / 1000, v);
        final delta = checks[n];
        if (delta == null) continue;
        want.addAll(delta);
        final diff = _diff(want, rig.out.attrs);
        expect(
          diff,
          isEmpty,
          reason: 'frame $n (t = ${ms / 1000}): ${diff.length} attributes differ',
        );
        checked++;
      }
    }
    expect(n, 749);
    expect(checked, checks.length);
  });
}
