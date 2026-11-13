// Mira's palette, read from packages/dutiva_design/tokens/mira.json: the one
// source for her colours. gen_tokens emits it as Dart (MiraInk, MiraPalette);
// gen_mira checks every colour name it writes against it and resolves the
// day palette for the SVG goldens.

import 'dart:convert';
import 'dart:io';

import 'py.dart' show pyRound;

const miraJson = 'packages/dutiva_design/tokens/mira.json';

/// Which part of the palette a colour belongs to: Mira herself (the same in
/// both themes), the room's surfaces (dimmed by dusk in the evening), or the
/// light (an explicit evening value).
enum InkGroup { figure, room, light }

/// One colour role: its flat name (`skinLine`), its JSON path, its group and
/// its day and evening values as 0xRRGGBB.
class Ink {
  const Ink(this.name, this.path, this.group, this.day, this.evening);
  final String name;
  final String path;
  final InkGroup group;
  final int day;
  final int evening;
}

/// mira.json, read and validated.
class MiraTokens {
  MiraTokens._(this.inks, this.dusk, this.grain, this.source);

  factory MiraTokens.read([String path = miraJson]) {
    final json = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    if (json['product'] != 'mira') throw FormatException('product must be "mira"', path);
    final evening = json['evening'] as Map<String, dynamic>?;
    if (evening == null || evening['dusk'] is! String) {
      throw FormatException('evening.dusk is missing', path);
    }
    final dusk = rgb(evening['dusk'] as String, path);
    final inks = <Ink>[];
    final names = <String>{};
    void add(String name, String jsonPath, InkGroup group, int day, int evening) {
      if (!RegExp(r'^[a-z][A-Za-z0-9]*$').hasMatch(name)) {
        throw FormatException('"$jsonPath" does not make a Dart name ($name)', path);
      }
      if (!names.add(name)) throw FormatException('two colours are named $name', path);
      inks.add(Ink(name, jsonPath, group, day, evening));
    }

    for (final group in [InkGroup.figure, InkGroup.room]) {
      void walk(Map<String, dynamic> m, List<String> keys) {
        for (final MapEntry(:key, :value) in m.entries) {
          if (key.startsWith(r'$')) continue;
          final here = [...keys, key];
          if (value is Map<String, dynamic>) {
            walk(value, here);
          } else if (value is String) {
            final day = rgb(value, path);
            add(
              camel(here),
              '${group.name}.${here.join('.')}',
              group,
              day,
              group == InkGroup.room ? dim(day, dusk) : day,
            );
          } else {
            throw FormatException('${group.name}.${here.join('.')} is not a colour', path);
          }
        }
      }

      walk(json[group.name] as Map<String, dynamic>, const []);
    }
    void light(Map<String, dynamic> m, List<String> keys) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (key.startsWith(r'$')) continue;
        final here = [...keys, key];
        final v = value as Map<String, dynamic>;
        if (v.containsKey('day') || v.containsKey('evening')) {
          final keysHere = v.keys.where((k) => !k.startsWith(r'$')).toSet();
          if (keysHere.length != 2 || !keysHere.containsAll(['day', 'evening'])) {
            throw FormatException('light.${here.join('.')} needs exactly day and evening', path);
          }
          add(
            camel(here),
            'light.${here.join('.')}',
            InkGroup.light,
            rgb(v['day'] as String, path),
            rgb(v['evening'] as String, path),
          );
        } else {
          light(v, here);
        }
      }
    }

    light(json['light'] as Map<String, dynamic>, const []);

    final g = json['grain'] as Map<String, dynamic>;
    final grain = Grain(
      rgb(g['ink'] as String, path),
      (g['alpha'] as num).toDouble(),
      (g['opacity'] as num).toDouble(),
      (g['tile'] as num).toInt(),
    );
    if (grain.alpha <= 0 || grain.alpha > 1 || grain.opacity <= 0 || grain.opacity > 1) {
      throw FormatException('grain alpha and opacity are in (0, 1]', path);
    }
    if (grain.tile < 16 || grain.tile > 1024) throw FormatException('grain tile is 16..1024', path);
    return MiraTokens._(inks, dusk, grain, path);
  }

  final List<Ink> inks;
  final int dusk;
  final Grain grain;
  final String source;

  late final Map<String, Ink> byName = {for (final i in inks) i.name: i};

  /// A colour reference as gen_mira writes it in its SVG text: `@name`, or
  /// `@name*f` for room.py's shade(). Returns the day value as `#rrggbb`.
  String resolveDay(String ref) {
    final (ink, f) = parseRef(ref);
    final c = f == null ? ink.day : shade(ink.day, f);
    return '#${c.toRadixString(16).padLeft(6, '0')}';
  }

  /// `@name` or `@name*f` as the ink and the shade factor.
  (Ink, double?) parseRef(String ref) {
    final m = RegExp(r'^@([A-Za-z0-9]+)(?:\*([0-9.]+))?$').firstMatch(ref);
    if (m == null) throw FormatException('not a colour reference: $ref');
    final ink = byName[m[1]!];
    if (ink == null) throw FormatException('no colour named ${m[1]} in $source');
    return (ink, m[2] == null ? null : double.parse(m[2]!));
  }
}

/// The paper grain's settings.
class Grain {
  const Grain(this.ink, this.alpha, this.opacity, this.tile);
  final int ink;
  final double alpha;
  final double opacity;
  final int tile;
}

/// `#RRGGBB` as 0xRRGGBB.
int rgb(String spec, String source) {
  final m = RegExp(r'^#([0-9A-Fa-f]{6})$').firstMatch(spec);
  if (m == null) throw FormatException('not a #RRGGBB colour: $spec', source);
  return int.parse(m[1]!, radix: 16);
}

/// `['skin', 'line']` as `skinLine`.
String camel(List<String> keys) =>
    [keys.first, for (final k in keys.skip(1)) '${k[0].toUpperCase()}${k.substring(1)}'].join();

/// The evening room: a day colour multiplied by dusk, per channel,
/// `round(day * dusk / 255)`, half to even.
int dim(int day, int dusk) {
  var out = 0;
  for (final shift in [16, 8, 0]) {
    final c = (day >> shift) & 0xFF, d = (dusk >> shift) & 0xFF;
    out |= pyRound(c * d / 255) << shift;
  }
  return out;
}

/// room.py's shade(): per channel, f <= 1 scales (v * f), f > 1 moves toward
/// white (v + (255 - v) * (f - 1)), then int(round(...)) (half to even),
/// clamped to 0..255.
int shade(int color, double f) {
  var out = 0;
  for (final shift in [16, 8, 0]) {
    final v = (color >> shift) & 0xFF;
    final r = pyRound(f <= 1 ? v * f : v + (255 - v) * (f - 1));
    out |= r.clamp(0, 255) << shift;
  }
  return out;
}
