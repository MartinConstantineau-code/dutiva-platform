// gen_tokens: the design tokens from their one source per product, for every
// client.
//
//   dart run tool/gen_tokens.dart          writes the generated files
//   dart run tool/gen_tokens.dart --check  fails if any is out of date
//
// Sources: packages/dutiva_design/tokens/<product>.json (ADR-0001, section 6:
// one token source that emits each client's constants).
// Outputs, per product:
//   Flutter: a part of the product's library in packages/dutiva_design/lib
//   Compose: packages/dutiva_design/native/kotlin/ (Invest) and native/wellness/kotlin/
//            (Wellness), so each product's watch app compiles only its own
//   Swift:   packages/dutiva_design/native/swift/ (Invest) and native/wellness/swift/
//            (Wellness): plain Swift, with SwiftUI colours where SwiftUI exists

import 'dart:convert';
import 'dart:io';

/// One product's token file and where its constants go. Invest's names are
/// unprefixed (`DutivaTokens`, `Radii`), as they were before Wellness.
class Product {
  const Product(this.json, this.prefix, this.library, this.dartOut, this.kotlinOut, this.swiftOut);

  final String json;

  /// Class-name prefix: '' for Invest, 'Wellness' for Wellness.
  final String prefix;

  /// The Dart library the generated file is a part of.
  final String library;
  final String dartOut;
  final String kotlinOut;
  final String swiftOut;

  String get tokensClass => prefix.isEmpty ? 'DutivaTokens' : '${prefix}Tokens';
  String get colorsClass => prefix.isEmpty ? 'DutivaColors' : '${prefix}Colors';

  /// One colour value in Swift: `DutivaColor`, or `WellnessColor`.
  String get colorClass => prefix.isEmpty ? 'DutivaColor' : '${prefix}Color';
  String cls(String name) => '$prefix$name';

  /// A top-level constant: `wideBreakpoint`, or `wellnessWideBreakpoint`.
  String top(String name) =>
      prefix.isEmpty ? name : '${prefix.toLowerCase()}${name[0].toUpperCase()}${name.substring(1)}';
}

const _design = 'packages/dutiva_design';
const products = [
  Product(
    '$_design/tokens/invest.json',
    '',
    'dutiva_design.dart',
    '$_design/lib/src/tokens.g.dart',
    '$_design/native/kotlin/ca/dutiva/design/DutivaTokens.kt',
    '$_design/native/swift/DutivaTokens.swift',
  ),
  Product(
    '$_design/tokens/wellness.json',
    'Wellness',
    'wellness.dart',
    '$_design/lib/src/wellness_tokens.g.dart',
    '$_design/native/wellness/kotlin/ca/dutiva/design/WellnessTokens.kt',
    '$_design/native/wellness/swift/WellnessTokens.swift',
  ),
];

void main(List<String> args) {
  final check = args.contains('--check');
  final outputs = <String, String>{};
  for (final p in products) {
    final tokens = Tokens(
      jsonDecode(File(p.json).readAsStringSync()) as Map<String, dynamic>,
      p.json,
    );
    outputs[p.dartOut] = formatDart(dartSource(p, tokens));
    outputs[p.kotlinOut] = kotlinSource(p, tokens);
    outputs[p.swiftOut] = swiftSource(p, tokens);
  }
  var stale = 0;
  for (final MapEntry(key: path, value: text) in outputs.entries) {
    final file = File(path);
    final current = file.existsSync() ? file.readAsStringSync().replaceAll('\r\n', '\n') : null;
    if (current == text) continue;
    if (check) {
      stderr.writeln('gen_tokens: $path is out of date; run `dart run tool/gen_tokens.dart`');
      stale++;
    } else {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(text);
      stdout.writeln('gen_tokens: wrote $path');
    }
  }
  if (stale > 0) exit(1);
  if (check) stdout.writeln('gen_tokens: up to date');
}

/// A token file, read once and validated.
class Tokens {
  Tokens(Map<String, dynamic> json, this.source)
    : product = json['product'] as String,
      dark = _colors(json, 'dark', source),
      light = _colors(json, 'light', source),
      radius = _numbers(json['radius']),
      font = _strings(json['font']),
      size = _numbers(json['size']),
      space = _numbers(json['space']),
      layout = _numbers(json['layout']),
      motionMs = _numbers(json['motion']).map((k, v) => MapEntry(k, v.toInt())),
      status = {
        for (final MapEntry(:key, :value) in (json['status'] as Map<String, dynamic>).entries)
          if (!key.startsWith(r'$')) key: (value as List).cast<String>(),
      } {
    final names = dark.keys.toSet();
    if (names.length != light.length || !light.keys.every(names.contains)) {
      throw FormatException('dark and light must define the same colours', source);
    }
    for (final role in status.keys) {
      if (!names.contains(role)) throw FormatException('status role "$role" is not a colour');
    }
    if (status.isNotEmpty && !names.contains('text2')) {
      throw FormatException('a status map needs a text2 colour for unknown statuses', source);
    }
    for (final k in motionMs.keys) {
      if (!k.endsWith('Ms')) throw FormatException('motion keys end in Ms: $k', source);
    }
    for (final k in ['wide', 'target']) {
      if (!layout.containsKey(k)) throw FormatException('layout needs "$k"', source);
    }
  }

  final String source;
  final String product;
  final Map<String, int> dark;
  final Map<String, int> light;
  final Map<String, num> radius;
  final Map<String, String> font;
  final Map<String, num> size;
  final Map<String, num> space;
  final Map<String, num> layout;
  final Map<String, int> motionMs;
  final Map<String, List<String>> status;

  static Map<String, int> _colors(Map<String, dynamic> json, String theme, String source) => {
    for (final MapEntry(:key, :value)
        in ((json['color'] as Map<String, dynamic>)[theme] as Map<String, dynamic>).entries)
      key: _argb(value as String, source),
  };

  static Map<String, num> _numbers(Object? m) => {
    for (final MapEntry(:key, :value) in (m! as Map<String, dynamic>).entries)
      if (!key.startsWith(r'$')) key: value as num,
  };

  static Map<String, String> _strings(Object? m) => {
    for (final MapEntry(:key, :value) in (m! as Map<String, dynamic>).entries)
      if (!key.startsWith(r'$')) key: value as String,
  };

  /// `#RRGGBB` or `#RRGGBB@NN` (NN percent alpha) as 0xAARRGGBB.
  static int _argb(String spec, String source) {
    final m = RegExp(r'^#([0-9A-Fa-f]{6})(?:@(\d+(?:\.\d+)?))?$').firstMatch(spec);
    if (m == null) throw FormatException('not a colour: $spec', source);
    final alpha = m.group(2) == null ? 255 : (double.parse(m.group(2)!) * 255 / 100).round();
    return (alpha << 24) | int.parse(m.group(1)!, radix: 16);
  }
}

String hex(int argb) => '0x${argb.toRadixString(16).toUpperCase().padLeft(8, '0')}';

/// `void` is reserved in Dart.
String dartName(String key) => key == 'void' ? 'void_' : key;

String num2(num n) => n is int || n == n.roundToDouble() ? '${n.toInt()}.0' : '$n';

/// The Dart and Kotlin name of a layout value, and what it means.
(String, String) layoutName(String key) => switch (key) {
  'wide' => (
    'wideBreakpoint',
    'Width at which layouts go two-pane (tablet, laptop window, desktop).',
  ),
  'target' => ('minTarget', 'Smallest touch target on narrative surfaces.'),
  'readingColumn' => ('readingColumn', 'The one reading column: the widest a page of prose grows.'),
  _ => (key, 'Layout: $key (logical pixels).'),
};

String dartSource(Product p, Tokens t) {
  final names = t.dark.keys.toList();
  final cls = p.tokensClass;
  final b = StringBuffer()
    ..writeln('// GENERATED by tool/gen_tokens.dart from ${t.source}. Do not edit.')
    ..writeln('// ignore_for_file: non_constant_identifier_names')
    ..writeln()
    ..writeln("part of '../${p.library}';")
    ..writeln()
    ..writeln('/// Semantic colours for ${t.product}, one set per theme. Read them by meaning')
    ..writeln('/// through [$cls.of]; never as literals, never branching on the theme.')
    ..writeln('@immutable')
    ..writeln('class $cls extends ThemeExtension<$cls> {')
    ..writeln('  const $cls({')
    ..writeAll(names.map((n) => '    required this.${dartName(n)},\n'))
    ..writeln('  });')
    ..writeln()
    ..writeAll(names.map((n) => '  final Color ${dartName(n)};\n'))
    ..writeln();
  for (final (theme, colors) in [('dark', t.dark), ('light', t.light)]) {
    b.writeln('  static const $theme = $cls(');
    for (final n in names) {
      b.writeln('    ${dartName(n)}: Color(${hex(colors[n]!)}),');
    }
    b.writeln('  );');
    b.writeln();
  }
  b
    ..writeln('  /// The tokens of the current theme; the dark set when none is installed.')
    ..writeln('  static $cls of(BuildContext context) =>')
    ..writeln('      Theme.of(context).extension<$cls>() ?? dark;')
    ..writeln();
  if (t.status.isNotEmpty) {
    b
      ..writeln('  /// The one fixed colour for a status (a check, an order, an entry).')
      ..writeln('  /// Unknown statuses read quietly, as [text2].')
      ..writeln('  Color status(String status) => switch (status) {');
    for (final MapEntry(key: role, value: list) in t.status.entries) {
      b.writeln("    ${list.map((s) => "'$s'").join(' || ')} => ${dartName(role)},");
    }
    b
      ..writeln('    _ => text2,')
      ..writeln('  };')
      ..writeln();
  }
  b
    ..writeln('  @override')
    ..writeln('  $cls copyWith() => this;')
    ..writeln()
    ..writeln('  /// Themes switch without blending two palettes into a third.')
    ..writeln('  @override')
    ..writeln('  $cls lerp(ThemeExtension<$cls>? other, double t) =>')
    ..writeln('      t < 0.5 || other is! $cls ? this : other;')
    ..writeln('}')
    ..writeln();
  void group(String name, String doc, Map<String, num> values) {
    b
      ..writeln('/// $doc')
      ..writeln('abstract final class ${p.cls(name)} {');
    for (final MapEntry(:key, :value) in values.entries) {
      b.writeln('  static const $key = ${num2(value)};');
    }
    b
      ..writeln('}')
      ..writeln();
  }

  group('Radii', 'Corner radii, rounded the way the platforms round.', t.radius);
  group('TypeScale', 'Font sizes (logical pixels). The scale stays narrow.', t.size);
  group('Space', 'Spacing scale (logical pixels).', t.space);
  const roles = {
    'text': 'chrome and prose',
    'data': 'every data value',
    'display': 'page and card titles',
  };
  final faces = t.font.keys.map((k) => '[$k] for ${roles[k] ?? k}').join(', ');
  b
    ..writeln('/// Type faces: $faces.')
    ..writeln('abstract final class ${p.cls('Fonts')} {');
  for (final MapEntry(:key, :value) in t.font.entries) {
    b.writeln("  static const $key = '$value';");
  }
  b
    ..writeln('}')
    ..writeln()
    ..writeln('/// Motion is functional: short fades and slides only.')
    ..writeln('abstract final class ${p.cls('Motion')} {');
  for (final MapEntry(:key, :value) in t.motionMs.entries) {
    final name = key.substring(0, key.length - 2);
    b.writeln('  static const $name = Duration(milliseconds: $value);');
  }
  b.writeln('}');
  for (final MapEntry(:key, :value) in t.layout.entries) {
    final (name, doc) = layoutName(key);
    b
      ..writeln()
      ..writeln('/// $doc')
      ..writeln('const ${p.top(name)} = ${num2(value)};');
  }
  return b.toString();
}

String kotlinSource(Product p, Tokens t) {
  final names = t.dark.keys.toList();
  final b = StringBuffer()
    ..writeln('// GENERATED by tool/gen_tokens.dart from ${t.source}. Do not edit.')
    ..writeln()
    ..writeln('package ca.dutiva.design')
    ..writeln()
    ..writeln('import androidx.compose.ui.graphics.Color')
    ..writeln('import androidx.compose.ui.unit.dp')
    ..writeln('import androidx.compose.ui.unit.sp')
    ..writeln()
    ..writeln('/** Semantic colours for ${t.product}, one set per theme. */')
    ..writeln('data class ${p.colorsClass}(')
    ..writeAll(names.map((n) => '    val $n: Color,\n'));
  if (t.status.isEmpty) {
    b.writeln(')');
  } else {
    b
      ..writeln(') {')
      ..writeln('    /** The one fixed colour for a status; unknown statuses read as text2. */')
      ..writeln('    fun status(status: String): Color =')
      ..writeln('        when (status) {');
    for (final MapEntry(key: role, value: list) in t.status.entries) {
      b.writeln('            ${list.map((s) => '"$s"').join(', ')} -> $role');
    }
    b
      ..writeln('            else -> text2')
      ..writeln('        }')
      ..writeln('}');
  }
  b
    ..writeln()
    ..writeln('object ${p.tokensClass} {');
  for (final (theme, colors) in [('dark', t.dark), ('light', t.light)]) {
    b.writeln('    val $theme =');
    b.writeln('        ${p.colorsClass}(');
    for (final n in names) {
      b.writeln('            $n = Color(${hex(colors[n]!)}),');
    }
    b.writeln('        )');
    b.writeln();
  }
  void group(String name, Map<String, num> values, String unit) {
    b.writeln('    object $name {');
    for (final MapEntry(:key, :value) in values.entries) {
      b.writeln('        val $key = $value.$unit');
    }
    b.writeln('    }');
    b.writeln();
  }

  group('Radius', t.radius, 'dp');
  group('Size', t.size, 'sp');
  group('Space', t.space, 'dp');
  for (final MapEntry(:key, :value) in t.font.entries) {
    b.writeln('    const val FONT_${snake(key)} = "$value"');
  }
  for (final MapEntry(:key, :value) in t.motionMs.entries) {
    b.writeln('    const val MOTION_${snake(key.substring(0, key.length - 2))}_MS = $value');
  }
  b.writeln('}');
  return b.toString();
}

/// Swift's reserved words a token key could collide with, written in
/// backticks where a name is declared.
const _swiftKeywords = {
  'Any',
  'Self',
  'Type',
  'as',
  'case',
  'class',
  'default',
  'do',
  'else',
  'enum',
  'extension',
  'false',
  'for',
  'func',
  'if',
  'import',
  'in',
  'init',
  'internal',
  'is',
  'let',
  'nil',
  'operator',
  'private',
  'protocol',
  'public',
  'repeat',
  'return',
  'self',
  'some',
  'static',
  'struct',
  'subscript',
  'super',
  'switch',
  'throw',
  'true',
  'try',
  'var',
  'where',
  'while',
};

String swiftName(String key) => _swiftKeywords.contains(key) ? '`$key`' : key;

String swiftSource(Product p, Tokens t) {
  final names = t.dark.keys.toList();
  final color = p.colorClass;
  final colors = p.colorsClass;
  final b = StringBuffer()
    ..writeln('// GENERATED by tool/gen_tokens.dart from ${t.source}. Do not edit.')
    ..writeln('//')
    ..writeln('// Plain Swift, so it compiles wherever Swift does (the Linux check')
    ..writeln('// included); SwiftUI colours where SwiftUI exists.')
    ..writeln()
    ..writeln('#if canImport(SwiftUI)')
    ..writeln('    import SwiftUI')
    ..writeln('#endif')
    ..writeln()
    ..writeln('/// One ${t.product} colour as 0xAARRGGBB, in sRGB.')
    ..writeln('public struct $color: Hashable, Sendable {')
    ..writeln('    public let argb: UInt32')
    ..writeln()
    ..writeln('    public init(argb: UInt32) { self.argb = argb }')
    ..writeln()
    ..writeln('    public var alpha: Double { Double((argb >> 24) & 0xFF) / 255 }')
    ..writeln('    public var red: Double { Double((argb >> 16) & 0xFF) / 255 }')
    ..writeln('    public var green: Double { Double((argb >> 8) & 0xFF) / 255 }')
    ..writeln('    public var blue: Double { Double(argb & 0xFF) / 255 }')
    ..writeln('}')
    ..writeln()
    ..writeln('#if canImport(SwiftUI)')
    ..writeln('    extension $color {')
    ..writeln('        /// The colour for SwiftUI views.')
    ..writeln('        public var color: Color {')
    ..writeln('            Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)')
    ..writeln('        }')
    ..writeln('    }')
    ..writeln('#endif')
    ..writeln()
    ..writeln('/// Semantic colours for ${t.product}, one set per theme. Read them by meaning,')
    ..writeln('/// never as literals.')
    ..writeln('public struct $colors: Hashable, Sendable {')
    ..writeAll(names.map((n) => '    public let ${swiftName(n)}: $color\n'));
  if (t.status.isNotEmpty) {
    b
      ..writeln()
      ..writeln('    /// The one fixed colour for a status; unknown statuses read as text2.')
      ..writeln('    public func status(_ status: String) -> $color {')
      ..writeln('        switch status {');
    for (final MapEntry(key: role, value: list) in t.status.entries) {
      b
        ..writeln('        case ${list.map((s) => '"$s"').join(', ')}:')
        ..writeln('            return ${swiftName(role)}');
    }
    b
      ..writeln('        default:')
      ..writeln('            return text2')
      ..writeln('        }')
      ..writeln('    }');
  }
  b
    ..writeln('}')
    ..writeln()
    ..writeln('public enum ${p.tokensClass} {');
  for (final (theme, values) in [('dark', t.dark), ('light', t.light)]) {
    b.writeln('    public static let $theme = $colors(');
    for (final (i, n) in names.indexed) {
      final comma = i == names.length - 1 ? '' : ',';
      b.writeln('        $n: $color(argb: ${hex(values[n]!)})$comma');
    }
    b
      ..writeln('    )')
      ..writeln();
  }
  void group(String name, String doc, Map<String, num> values) {
    b
      ..writeln('    /// $doc')
      ..writeln('    public enum $name {');
    for (final MapEntry(:key, :value) in values.entries) {
      b.writeln('        public static let ${swiftName(key)}: Double = ${num2(value)}');
    }
    b
      ..writeln('    }')
      ..writeln();
  }

  group('Radius', 'Corner radii (points), rounded the way the platforms round.', t.radius);
  group('Size', 'Font sizes (points). The scale stays narrow.', t.size);
  group('Space', 'Spacing scale (points).', t.space);
  b
    ..writeln('    /// Layout (points).')
    ..writeln('    public enum Layout {');
  for (final MapEntry(:key, :value) in t.layout.entries) {
    final (name, doc) = layoutName(key);
    b
      ..writeln('        /// $doc')
      ..writeln('        public static let ${swiftName(name)}: Double = ${num2(value)}');
  }
  b
    ..writeln('    }')
    ..writeln()
    ..writeln('    /// Type faces, by family name.')
    ..writeln('    public enum Font {');
  for (final MapEntry(:key, :value) in t.font.entries) {
    b.writeln('        public static let ${swiftName(key)} = "$value"');
  }
  b
    ..writeln('    }')
    ..writeln()
    ..writeln('    /// Motion is functional: short fades and slides only.')
    ..writeln('    public enum Motion {');
  for (final MapEntry(:key, :value) in t.motionMs.entries) {
    final name = key.substring(0, key.length - 2);
    b.writeln('        public static let ${swiftName(name)}: Duration = .milliseconds($value)');
  }
  b
    ..writeln('    }')
    ..writeln('}');
  return b.toString();
}

/// `readingColumn` as `READING_COLUMN`.
String snake(String camel) =>
    camel.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]}').toUpperCase();

/// Runs `dart format` (width 100) over generated Dart, so the output is
/// exactly what the repo's format check expects.
String formatDart(String code) {
  final dir = Directory.systemTemp.createTempSync('gen_tokens');
  try {
    final file = File('${dir.path}/tokens.g.dart')..writeAsStringSync(code);
    final r = Process.runSync('dart', [
      'format',
      '--page-width',
      '100',
      file.path,
    ], runInShell: Platform.isWindows);
    if (r.exitCode != 0) throw StateError('dart format failed: ${r.stderr}');
    return file.readAsStringSync().replaceAll('\r\n', '\n');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
