// gen_strings: native string resources from the shared en/fr catalogues
// (packages/dutiva_l10n), for clients that are not Flutter.
//
//   dart run tool/gen_strings.dart          writes the generated files
//   dart run tool/gen_strings.dart --check  fails if any is out of date
//
// The catalogues stay the one source (ADR-0001, action item 4). Each native
// client names the entries it uses below, with their resource names and
// arguments; the Dart compiler checks every reference.
// Outputs, per string set:
//   Android: packages/dutiva_l10n/native/android/<set>/values{,-fr}/strings.xml,
//            a resource directory the app adds to its source set
//   Apple:   packages/dutiva_l10n/native/apple/<set>/Localizable.xcstrings,
//            a String Catalog for watchOS and visionOS clients
//
// A `{name}` placeholder becomes a positional argument (`%1$s` and `%1$@`
// for text, `%1$d` and `%1$lld` for a count), in the order the entry lists
// them. A plural entry becomes Android `<plurals>` and an Apple plural
// variation, with `one` and `other` (and French `many`, as `other`); both
// platforms put French 0 and 1 in `one`, as `plural()` does.

import 'dart:io';

import 'package:dutiva_l10n/invest.dart';

/// One argument of a string: its placeholder name and whether it is a count.
class Arg {
  const Arg.text(this.name) : count = false;
  const Arg.count(this.name) : count = true;
  final String name;
  final bool count;
}

/// One resource: a plain string, or a plural with its singular form.
class Entry {
  const Entry(this.name, this.msg, [this.args = const []]) : one = null;
  const Entry.plural(this.name, Msg this.one, this.msg, this.args);

  /// The resource name, in Android's snake case; Apple uses the same key.
  final String name;
  final Msg msg;

  /// The singular form of a plural entry; [msg] is its other form.
  final Msg? one;
  final List<Arg> args;
}

/// A native client's strings, written to one Android resource directory and
/// one String Catalog.
class StringSet {
  const StringSet(this.name, this.description, this.entries);
  final String name;
  final String description;
  final List<Entry> entries;
}

final sets = [
  StringSet('invest', 'Dutiva Invest on the watch (apps/invest-wear; a watchOS client later)', [
    const Entry('app_name', InvestCommon.appName),
    const Entry('cash', InvestLedger.cash),
    const Entry.plural('accounts_count', InvestLedger.accountsOne, InvestLedger.accounts, [
      Arg.count('count'),
    ]),
    const Entry('after_pending', InvestLedger.afterPending, [
      Arg.text('amount'),
      Arg.count('count'),
    ]),
    const Entry('preview_note', InvestLedger.preview),
    const Entry('deposit_amount', InvestLedger.depositAmount, [Arg.text('amount')]),
    const Entry('withdraw_amount', InvestLedger.withdrawAmount, [Arg.text('amount')]),
    Entry('deposit', statusLabel('deposit')),
    Entry('withdrawal', statusLabel('withdrawal')),
    const Entry('waiting', InvestLedger.waiting),
    const Entry('cancel_entry', InvestLedger.cancelEntry),
    const Entry('recent', InvestLedger.recent),
    const Entry('err_overdraft', InvestLedger.errOverdraft),
    const Entry('err_already_sent', InvestLedger.errAlreadySent),
    const Entry('err_other', InvestLedger.errNotRecorded),
    const Entry('core_version', InvestLedger.coreVersion, [Arg.text('version')]),
    // Today on the watch (phase 6): the value, its change, the one next step.
    const Entry('portfolio_value', InvestPortfolio.value),
    const Entry('up_since_last', InvestPortfolio.upSinceLast, [Arg.text('pct')]),
    const Entry('down_since_last', InvestPortfolio.downSinceLast, [Arg.text('pct')]),
    const Entry('flat_since_last', InvestPortfolio.flatSinceLast),
    const Entry.plural('trades_waiting', InvestTrades.sumWaitingOne, InvestTrades.sumWaiting, [
      Arg.count('n'),
    ]),
    const Entry('drop_kicker', InvestCharter.dropKicker),
    const Entry('drop_line', InvestCharter.dropLineNoPct, [Arg.text('line')]),
    const Entry('drop_calm', InvestCharter.dropCalm),
  ]),
];

const _native = 'packages/dutiva_l10n/native';

void main(List<String> args) {
  final check = args.contains('--check');
  final outputs = <String, String>{};
  for (final set in sets) {
    validate(set);
    final res = '$_native/android/${set.name}';
    outputs['$res/values/strings.xml'] = androidXml(set, french: false);
    outputs['$res/values-fr/strings.xml'] = androidXml(set, french: true);
    outputs['$_native/apple/${set.name}/Localizable.xcstrings'] = xcstrings(set);
  }
  var stale = 0;
  for (final MapEntry(key: path, value: text) in outputs.entries) {
    final file = File(path);
    final current = file.existsSync() ? file.readAsStringSync().replaceAll('\r\n', '\n') : null;
    if (current == text) continue;
    if (check) {
      stderr.writeln('gen_strings: $path is out of date; run `dart run tool/gen_strings.dart`');
      stale++;
    } else {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(text);
      stdout.writeln('gen_strings: wrote $path');
    }
  }
  if (stale > 0) exit(1);
  if (check) stdout.writeln('gen_strings: up to date');
}

final _placeholder = RegExp(r'\{(\w+)\}');

/// Every resource name is unique and well formed, and every form of every
/// entry uses exactly its declared arguments.
void validate(StringSet set) {
  final seen = <String>{};
  for (final e in set.entries) {
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(e.name)) {
      throw FormatException('${set.name}: resource name "${e.name}" is not snake case');
    }
    if (!seen.add(e.name)) throw FormatException('${set.name}: "${e.name}" appears twice');
    final declared = {for (final a in e.args) a.name};
    if (declared.length != e.args.length) {
      throw FormatException('${set.name}.${e.name}: an argument is listed twice');
    }
    if (e.one != null && !e.args.any((a) => a.count)) {
      throw FormatException('${set.name}.${e.name}: a plural needs a count argument');
    }
    for (final m in [e.msg, ?e.one]) {
      for (final text in [m.en, m.fr]) {
        final used = {for (final p in _placeholder.allMatches(text)) p.group(1)!};
        if (used.length != declared.length || !used.every(declared.contains)) {
          throw FormatException(
            '${set.name}.${e.name}: "$text" uses {${used.join(', ')}}, '
            'declared {${declared.join(', ')}}',
          );
        }
      }
    }
  }
}

/// [text] with `{name}` as positional format arguments; a literal `%` is
/// doubled when the string takes arguments.
String formatted(
  String text,
  List<Arg> args, {
  required String textSpec,
  required String countSpec,
}) {
  if (args.isEmpty) return text;
  final out = text.replaceAll('%', '%%');
  return out.replaceAllMapped(_placeholder, (m) {
    final i = args.indexWhere((a) => a.name == m.group(1));
    return '%${i + 1}\$${args[i].count ? countSpec : textSpec}';
  });
}

String androidText(String text, List<Arg> args) {
  var s = formatted(text, args, textSpec: 's', countSpec: 'd')
      .replaceAll(r'\', r'\\')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll("'", r"\'")
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n');
  if (s.startsWith('@') || s.startsWith('?')) s = '\\$s';
  return s;
}

String androidXml(StringSet set, {required bool french}) {
  String pick(Msg m) => french ? m.fr : m.en;
  final b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="utf-8"?>')
    ..writeln('<!-- GENERATED by tool/gen_strings.dart from packages/dutiva_l10n. Do not edit. -->')
    ..writeln('<!-- ${set.description}. -->');
  if (french) {
    b.writeln('<!-- [FR self-authored] where the catalogue says so: review before release. -->');
  }
  b.writeln('<resources>');
  for (final e in set.entries) {
    if (e.one case final one?) {
      final other = androidText(pick(e.msg), e.args);
      b
        ..writeln('    <plurals name="${e.name}">')
        ..writeln('        <item quantity="one">${androidText(pick(one), e.args)}</item>')
        ..writeln('        <item quantity="other">$other</item>');
      // French has a `many` category for round millions ("1 000 000 de
      // comptes"); the catalogue has no such form, so it reads as `other`.
      if (french) b.writeln('        <item quantity="many">$other</item>');
      b.writeln('    </plurals>');
    } else {
      b.writeln('    <string name="${e.name}">${androidText(pick(e.msg), e.args)}</string>');
    }
  }
  b.writeln('</resources>');
  return b.toString();
}

String appleText(String text, List<Arg> args) =>
    formatted(text, args, textSpec: '@', countSpec: 'lld');

/// A String Catalog in Xcode's own layout (keys sorted, `"key" : value`),
/// so a diff after Xcode saves it stays small.
String xcstrings(StringSet set) {
  Map<String, Object> unit(String value) => {
    'stringUnit': {'state': 'translated', 'value': value},
  };
  Map<String, Object> localization(Entry e, {required bool french}) {
    String pick(Msg m) => french ? m.fr : m.en;
    if (e.one case final one?) {
      return {
        'variations': {
          'plural': {
            'one': unit(appleText(pick(one), e.args)),
            'other': unit(appleText(pick(e.msg), e.args)),
            if (french) 'many': unit(appleText(pick(e.msg), e.args)),
          },
        },
      };
    }
    return unit(appleText(pick(e.msg), e.args));
  }

  final doc = {
    'sourceLanguage': 'en',
    'strings': {
      for (final e in set.entries)
        e.name: {
          'comment': 'Generated from the dutiva_l10n catalogue by gen_strings. Do not edit.',
          'extractionState': 'manual',
          'localizations': {
            'en': localization(e, french: false),
            'fr': localization(e, french: true),
          },
        },
    },
    'version': '1.0',
  };
  return '${xcodeJson(doc, '')}\n';
}

String xcodeJson(Object value, String indent) {
  if (value is String) return jsonString(value);
  final map = value as Map<String, Object>;
  final inner = '$indent  ';
  final keys = map.keys.toList()..sort();
  final fields = keys.map((k) => '$inner${jsonString(k)} : ${xcodeJson(map[k]!, inner)}');
  return '{\n${fields.join(',\n')}\n$indent}';
}

/// A JSON string literal: quotes, backslashes and control characters
/// escaped; everything else (French accents, typographic apostrophes, no-break
/// spaces) written as itself.
String jsonString(String s) {
  final b = StringBuffer('"');
  for (final c in s.runes) {
    switch (c) {
      case 0x22:
        b.write(r'\"');
      case 0x5C:
        b.write(r'\\');
      case 0x0A:
        b.write(r'\n');
      case 0x09:
        b.write(r'\t');
      case < 0x20:
        b.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
      default:
        b.writeCharCode(c);
    }
  }
  b.write('"');
  return b.toString();
}
