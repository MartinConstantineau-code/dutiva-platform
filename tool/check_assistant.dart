// Keeps the assistant one product across the apps (ADR-0034): every app
// draws the same shared pieces, every conversation behaves the same way
// (the Advisor audit, 2026-11-30: Enter sends on a computer, an answer
// keeps a readable width, copies, and asks for the rest when it stopped
// too soon), and every action the core can propose is worded by the app
// that shows it. Fails with what is missing, so an app
// can't drift from the others unnoticed.
//
//   dart run tool/check_assistant.dart
//
// Pure dart:io: it reads the source, nothing is built.

import 'dart:io';

/// Each app's directory, and the action prefixes it words.
const apps = {
  'hr': ['hr'],
  'ops': ['ops'],
  'press': ['press'],
  'sentinel': ['sentinel'],
  'careers': ['careers'],
  'library': ['shelf'],
  'invest': ['invest', 'chat'],
  'wellness': ['wellness', 'chat'],
};

/// An action only some of its prefix's apps propose.
const only = {
  'chat.watch': ['invest'],
};

/// Each assistant's conversation, by app (the Library has none).
const assistants = {
  'hr': 'Ellis',
  'ops': 'Helm',
  'press': 'Paige',
  'sentinel': 'Vigil',
  'careers': 'Claire',
  'invest': 'Tally',
  'wellness': 'Mira',
};

/// The conversation pieces each assistant's screen draws.
const conversation = {
  'SendOnEnter(': 'Enter sends on a computer (SendOnEnter)',
  'TextInputAction.newline': 'a return key that adds a line',
  'AnswerWidth(': 'answers as wide as the pane allows (AnswerWidth)',
  'CopyReply(': 'Copy under an answer (CopyReply or ReplyTools)',
  'CutShortNotice(': 'the way to ask for the rest (CutShortNotice or ReplyTools)',
};

/// The shared pieces each app must draw.
const shared = {
  'AgentQuestion(': 'the first-use question',
  'AgentSuggestions(': 'the suggestions',
  'AgentSettingsSection(': 'the settings section',
  'later(String id)': '"Later" on its host',
  'mute(String id)': '"Fewer like this" on its host',
  'setWeekly(int? day)': 'the weekly look on its host',
};

void main() {
  final problems = <String>[];
  final core = Directory('core/dutiva-core/src');
  final actions = <String>{};
  final decl = RegExp(r'pub(?:\(crate\))? const \w+: &str = "([a-z_]+\.[a-z_]+)";');
  for (final f in core.listSync().whereType<File>().where((f) => f.path.endsWith('.rs'))) {
    for (final m in decl.allMatches(f.readAsStringSync())) {
      final a = m.group(1)!;
      final prefix = a.split('.').first;
      if (apps.values.any((p) => p.contains(prefix))) actions.add(a);
    }
  }
  if (actions.isEmpty) problems.add('no actions found in the core (has the source moved?)');
  for (final MapEntry(key: app, value: prefixes) in apps.entries) {
    final lib = Directory('apps/$app/lib');
    final source = [
      for (final f in lib.listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart')) f.readAsStringSync(),
    ].join('\n');
    for (final MapEntry(key: needle, value: what) in shared.entries) {
      if (!source.contains(needle)) problems.add('$app: no $what ($needle)');
    }
    if (assistants[app] case final name?) {
      for (final MapEntry(key: needle, value: what) in conversation.entries) {
        // ReplyTools draws Copy and the notice together.
        final drawn =
            source.contains(needle) ||
            (needle == 'CopyReply(' || needle == 'CutShortNotice(') &&
                source.contains('ReplyTools(');
        if (!drawn) problems.add('$app: $name has no $what');
      }
    }
    // Where the app is built for Android, its look while closed too.
    if (Directory('apps/$app/android').existsSync() &&
        !source.contains('BackgroundLookSwitches(')) {
      problems.add('$app: no look while closed (BackgroundLookSwitches)');
    }
    for (final a in actions) {
      if (!prefixes.contains(a.split('.').first)) continue;
      if (only[a] case final apps? when !apps.contains(app)) continue;
      if (!source.contains("'$a'")) problems.add("$app: no words for '$a'");
    }
  }
  if (problems.isEmpty) {
    stdout.writeln(
      'check_assistant: ${apps.length} apps, ${assistants.length} conversations, '
      '${actions.length} actions, all worded',
    );
    return;
  }
  for (final p in problems) {
    stderr.writeln('check_assistant: $p');
  }
  exitCode = 1;
}
