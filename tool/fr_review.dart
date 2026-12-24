// fr_review: every French string that needs a reviewer before release, in
// one list, with its English and where it shows.
//
//   dart run tool/fr_review.dart          writes docs/review/french.{md,csv}
//   dart run tool/fr_review.dart --check  fails if either is out of date
//
// What needs review (AGENTS.md: "mark new French [FR self-authored]"):
// - all of Wellness's catalogue: its French is self-authored on the web
//   too (each file's header says so), and the native strings follow it;
// - Invest's native words: `InvestLedger`, the mixed portfolio catalogue
//   and the app's own `strings.dart`;
// - the words every app shares for carrying a memory (`CarryText`), for
//   how much an assistant may do (`AgentText`, ADR-0034), for a window
//   of any size (`FrameText`, `LockText`) and for installing an app from
//   the browser (`InstallText`), and for server-owned erasure recovery
//   (`ErasureText`);
// - Wellness's own `strings.dart`;
// - all of HR's catalogue (`HrCommon`, `HrEstimates`, `HrAccess`,
//   `HrRecords`, `HrCompliance`): it mixes strings
//   ported from the HR web app with self-authored ones, so a reviewer
//   sees every one;
// - all of Press's and Ops's catalogues: neither has a web catalogue to
//   port from, so all their French is self-authored.
// Invest's ported catalogue (common, memories, errors, status) carries the
// web's authored French and is otherwise left out; individual native-only
// entries in it are listed when their entry comment carries
// `[FR self-authored]` immediately before the key.
//
// Where a string shows comes from where the apps use it: each Dart file
// that names it (directly, or through one `S.alias`), as a screen.

import 'dart:io';

/// The files to read, with the class name to use when a file has none
/// of its own (an app's `S`).
const _sources = [
  'packages/dutiva_l10n/lib/src/wellness/common.dart',
  'packages/dutiva_l10n/lib/src/wellness/agent.dart',
  'packages/dutiva_l10n/lib/src/wellness/access.dart',
  'packages/dutiva_l10n/lib/src/wellness/today.dart',
  'packages/dutiva_l10n/lib/src/wellness/mira.dart',
  'packages/dutiva_l10n/lib/src/wellness/memories.dart',
  'packages/dutiva_l10n/lib/src/wellness/guide.dart',
  'packages/dutiva_l10n/lib/src/wellness/practice.dart',
  'packages/dutiva_l10n/lib/src/wellness/community.dart',
  'packages/dutiva_l10n/lib/src/wellness/record.dart',
  'packages/dutiva_l10n/lib/src/wellness/reminders.dart',
  'packages/dutiva_l10n/lib/src/wellness/story.dart',
  'packages/dutiva_l10n/lib/src/wellness/voice.dart',
  'packages/dutiva_l10n/lib/src/wellness/mind.dart',
  'packages/dutiva_l10n/lib/src/wellness/own_voice.dart',
  'packages/dutiva_l10n/lib/src/wellness/june.dart',
  'packages/dutiva_l10n/lib/src/wellness/phone_mind.dart',
  'apps/wellness/lib/strings.dart',
  'packages/dutiva_l10n/lib/src/carry.dart',
  'packages/dutiva_l10n/lib/src/agent.dart',
  'packages/dutiva_l10n/lib/src/device_setup.dart',
  'packages/dutiva_l10n/lib/src/memory_model.dart',
  'packages/dutiva_l10n/lib/src/quick_reply.dart',
  'packages/dutiva_l10n/lib/src/access.dart',
  'packages/dutiva_l10n/lib/src/erasure.dart',
  'packages/dutiva_l10n/lib/src/conversation.dart',
  'packages/dutiva_l10n/lib/src/frame.dart',
  'packages/dutiva_l10n/lib/src/install.dart',
  'packages/dutiva_l10n/lib/src/invest/errors.dart',
  'packages/dutiva_l10n/lib/src/invest/ledger.dart',
  'packages/dutiva_l10n/lib/src/invest/portfolio.dart',
  'packages/dutiva_l10n/lib/src/invest/checkups.dart',
  'packages/dutiva_l10n/lib/src/invest/thesis.dart',
  'packages/dutiva_l10n/lib/src/invest/trades.dart',
  'packages/dutiva_l10n/lib/src/invest/tally.dart',
  'packages/dutiva_l10n/lib/src/invest/expectations.dart',
  'packages/dutiva_l10n/lib/src/invest/charter.dart',
  'packages/dutiva_l10n/lib/src/invest/agent.dart',
  'apps/invest/lib/strings.dart',
  'packages/dutiva_l10n/lib/src/hr/common.dart',
  'packages/dutiva_l10n/lib/src/hr/estimates.dart',
  'packages/dutiva_l10n/lib/src/hr/workspace.dart',
  'packages/dutiva_l10n/lib/src/hr/compliance.dart',
  'packages/dutiva_l10n/lib/src/hr/advisor.dart',
  'packages/dutiva_l10n/lib/src/hr/agent.dart',
  'packages/dutiva_l10n/lib/src/hr/documents.dart',
  'packages/dutiva_l10n/lib/src/hr/flows.dart',
  'packages/dutiva_l10n/lib/src/hr/fields.dart',
  'packages/dutiva_l10n/lib/src/hr/settings.dart',
  'packages/dutiva_l10n/lib/src/hr/care.dart',
  'packages/dutiva_l10n/lib/src/hr/stats.dart',
  'packages/dutiva_l10n/lib/src/hr/hiring.dart',
  'packages/dutiva_l10n/lib/src/hr/signing.dart',
  'packages/dutiva_l10n/lib/src/hr/actions.dart',
  'packages/dutiva_l10n/lib/src/hr/models.dart',
  'packages/dutiva_l10n/lib/src/hr/close.dart',
  'packages/dutiva_l10n/lib/src/hr/calendar.dart',
  'packages/dutiva_l10n/lib/src/press/common.dart',
  'packages/dutiva_l10n/lib/src/press/desk.dart',
  'packages/dutiva_l10n/lib/src/press/book.dart',
  'packages/dutiva_l10n/lib/src/press/kit.dart',
  'packages/dutiva_l10n/lib/src/press/paige.dart',
  'packages/dutiva_l10n/lib/src/ops/common.dart',
  'packages/dutiva_l10n/lib/src/ops/home.dart',
  'packages/dutiva_l10n/lib/src/ops/relationships.dart',
  'packages/dutiva_l10n/lib/src/ops/work.dart',
  'packages/dutiva_l10n/lib/src/ops/records.dart',
  'packages/dutiva_l10n/lib/src/ops/entities.dart',
  'packages/dutiva_l10n/lib/src/ops/rules.dart',
  'packages/dutiva_l10n/lib/src/ops/helm.dart',
  'packages/dutiva_l10n/lib/src/sentinel/common.dart',
  'packages/dutiva_l10n/lib/src/sentinel/estate.dart',
  'packages/dutiva_l10n/lib/src/sentinel/findings.dart',
  'packages/dutiva_l10n/lib/src/sentinel/standing.dart',
  'packages/dutiva_l10n/lib/src/sentinel/rules.dart',
  'packages/dutiva_l10n/lib/src/sentinel/vigil.dart',
  'packages/dutiva_l10n/lib/src/sentinel/agent.dart',
  'packages/dutiva_l10n/lib/src/ops/agent.dart',
  'packages/dutiva_l10n/lib/src/press/agent.dart',
  'packages/dutiva_l10n/lib/src/careers/common.dart',
  'packages/dutiva_l10n/lib/src/careers/board.dart',
  'packages/dutiva_l10n/lib/src/careers/profile.dart',
  'packages/dutiva_l10n/lib/src/careers/claire.dart',
  'packages/dutiva_l10n/lib/src/careers/agent.dart',
  'packages/dutiva_l10n/lib/src/careers/assistant.dart',
  'packages/dutiva_l10n/lib/src/careers/rules.dart',
  'packages/dutiva_l10n/lib/src/library/common.dart',
  'packages/dutiva_l10n/lib/src/library/shelf.dart',
  'packages/dutiva_l10n/lib/src/library/rules.dart',
  'packages/dutiva_l10n/lib/src/library/agent.dart',
];

/// A file's screen, as a reviewer would name it.
const _screens = {
  'wellness': {
    'today_screen': 'Today',
    'checkin_card': 'Today: check-in',
    'habits_card': 'Today: small kindnesses',
    'days_cards': 'Today: your week and your days',
    'today_more': 'Today',
    'paths_card': 'Today: paths',
    'mira_screen': 'Mira',
    'mira': 'Mira',
    'community_screen': 'Community',
    'notes_screen': 'Community: private notes',
    'photo': 'Community: photos',
    'guide_screen': 'Field guide',
    'guide_links': 'Field guide: links',
    'hard_day_screen': 'Field guide: hard-day card',
    'memories_screen': 'What Mira knows',
    'mood_chart': 'Story: twelve weeks',
    'milestones': 'Story: milestones',
    'story_screen': 'Story',
    'journey_privacy': 'Story: who can see your journey',
    'you_screen': 'You',
    'settings': 'You: preferences',
    'app_lock': 'App lock',
    'background_sync': 'You: background sync',
    'record_screen': 'Your record',
    'your_data': 'Your data',
    'mira_data_screen': 'Mira & your data',
    'local_model_setup': 'Mira & your data: a model on your computer',
    'own_server_sheet': 'Mira & your data: your own server',
    'library_screen': 'Library',
    'knowledge_screen': 'Knowledge Centre',
    'review_desk': 'Review desk (staff)',
    'pause_screen': 'Pauses',
    'practices_screen': 'Guided practices',
    'sign_in': 'Sign-in',
    'carry_screens': 'Carrying a memory',
    'home_shell': 'Navigation',
    'main': 'Navigation',
    'failures': 'Error messages',
    'live': 'Community',
    'voice': 'Mira: voice',
    'video_call_screen': 'Mira: video call',
    'mira_figure': 'Mira: video call (her figure)',
  },
  'hr': {
    'shell': 'Navigation',
    'app': 'Navigation',
    'screens': 'Home, All areas',
    'records': 'People and Cases',
    'sign_in': 'Sign-in and the organization door',
    'workspace': 'Sync and errors',
    'compliance': 'Tasks, policies, compliance, notifications',
    'advisor': 'Ellis',
    'advisor_settings': 'Where Ellis thinks',
    'documents': 'Documents',
    'flows': 'Workflows and knowledge',
    'more_records': 'People records, hiring, wellbeing, messages, pay',
    'settings': 'Settings: organization, team, billing',
    'care': 'Export, help, Ellis\'s memory',
    'stats': 'Analytics',
    'hiring': 'Hiring: a candidate assessment',
    'signing': 'The public signing page',
    'actions': 'The Advisor: a proposed action',
    'models': 'Settings: AI models (Dutiva staff)',
    'estimates': 'Advisor: statutory estimates',
  },
  'invest': {
    'ledger_screen': 'Portfolio',
    'record_sheet': 'Recording cash',
    'memories_screen': 'Memories',
    'you_screen': 'You',
    'settings': 'You: preferences',
    'app_lock': 'App lock',
    'background_sync': 'You: background sync',
    'sign_in': 'Sign-in',
    'home_shell': 'Navigation',
    'main': 'Navigation',
    'failures': 'Error messages',
    'carry_screens': 'Carrying a memory',
    'book': 'Navigation',
  },
};

class Item {
  Item(this.id, this.en, this.fr, this.source);
  final String id;
  final String en;
  final String fr;
  final String source;
  final where = <String>{};
}

/// Reads one Dart string literal (or adjacent ones) at [i]; returns the
/// text and the index after it, or null when there is none.
(String, int)? _strings(String s, int i) {
  final out = StringBuffer();
  var found = false;
  while (true) {
    i = _skip(s, i);
    if (i >= s.length) break;
    var raw = false;
    if (s[i] == 'r' && i + 1 < s.length && (s[i + 1] == "'" || s[i + 1] == '"')) {
      raw = true;
      i++;
    }
    if (s[i] != "'" && s[i] != '"') break;
    final q = s[i];
    i++;
    while (i < s.length && s[i] != q) {
      if (s[i] == r'\' && !raw) {
        final c = s[i + 1];
        i += 2;
        switch (c) {
          case 'n':
            out.write('\n');
          case 't':
            out.write('\t');
          case 'u':
            if (s[i] == '{') {
              final end = s.indexOf('}', i);
              out.writeCharCode(int.parse(s.substring(i + 1, end), radix: 16));
              i = end + 1;
            } else {
              out.writeCharCode(int.parse(s.substring(i, i + 4), radix: 16));
              i += 4;
            }
          default:
            out.write(c);
        }
      } else {
        out.write(s[i]);
        i++;
      }
    }
    i++;
    found = true;
  }
  return found ? (out.toString(), i) : null;
}

/// Skips white space and comments.
int _skip(String s, int i) {
  while (i < s.length) {
    if (s[i].trim().isEmpty) {
      i++;
    } else if (s.startsWith('//', i)) {
      final end = s.indexOf('\n', i);
      i = end < 0 ? s.length : end + 1;
    } else {
      break;
    }
  }
  return i;
}

/// Ported files included only for entries explicitly marked self-authored.
const _selectiveSources = {'packages/dutiva_l10n/lib/src/invest/errors.dart'};

/// A catalogue list and the members it holds (`Class.list` to the
/// `Class.member` names inside it): naming the list in an app shows
/// each member, as naming the list's name does for indexed entries.
final _lists = <String, List<String>>{};

List<Item> _read(String path) {
  final s = File(path).readAsStringSync();
  final items = <Item>[];
  final classes = RegExp(
    r'^\s*(?:abstract\s+final\s+)?class\s+(\w+)',
    multiLine: true,
  ).allMatches(s).toList();
  for (final m in RegExp(r'static\s+const\s+(\w+)\s*=\s*\[([^\]]*)\]').allMatches(s)) {
    final cls = classes.lastWhere((c) => c.start < m.start, orElse: () => classes.first).group(1)!;
    _lists['$cls.${m.group(1)}'] = [
      for (final member in RegExp(r'\b(\w+)\b').allMatches(m.group(2)!)) '$cls.${member.group(1)}',
    ];
  }
  final members = RegExp(r'static\s+const\s+(\w+)\s*=').allMatches(s).toList();
  final unnamed = <String, int>{};
  for (final m in RegExp(r'(?<![\w.])Msg\(').allMatches(s)) {
    final a = _strings(s, m.end);
    if (a == null) continue;
    var j = _skip(s, a.$2);
    if (j >= s.length || s[j] != ',') continue;
    final b = _strings(s, j + 1);
    if (b == null) continue;
    final topLevelMap = classes.isEmpty
        ? RegExp(r'const\s+(\w+)\s*=\s*<String,\s*Msg>').firstMatch(s)?.group(1)
        : null;
    final cls = classes.isEmpty
        ? null
        : classes.lastWhere((c) => c.start < m.start, orElse: () => classes.first).group(1)!;
    final member =
        topLevelMap ??
        (members.isEmpty ? null : members.lastWhere((c) => c.start < m.start).group(1)!);
    if (member == null) continue;
    final before = s.substring((m.start - 80).clamp(0, m.start), m.start);
    if (_selectiveSources.contains(path)) {
      final longBefore = s.substring((m.start - 500).clamp(0, m.start), m.start);
      final entryBefore =
          RegExp(r"((?:\s*//[^\n]*\n)*\s*'[\w.-]+'\s*:\s*(?:const\s+)?)$")
              .firstMatch(longBefore)
              ?.group(1) ??
          '';
      if (!entryBefore.contains('[FR self-authored]')) continue;
    }
    final key = RegExp(r"'([\w.-]+)'\s*:\s*(?:const\s+)?$").firstMatch(before)?.group(1);
    final base = cls == null ? member : '$cls.$member';
    final String id;
    if (key != null) {
      id = "$base['$key']";
    } else if (!RegExp(r'=\s*(?:const\s+)?$').hasMatch(before)) {
      final n = unnamed[base] ?? 0;
      unnamed[base] = n + 1;
      id = '$base[$n]';
    } else {
      id = base;
    }
    items.add(Item(id, a.$1, b.$1, path));
  }
  return items;
}

/// Where each item shows: every app file that names it, or an alias of it.
void _place(List<Item> items) {
  for (final app in ['wellness', 'invest', 'hr']) {
    final files = Directory('apps/$app/lib')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    final texts = {for (final f in files) f: f.readAsStringSync()};
    // An app without a strings file of its own (HR reads its catalogue
    // directly) has no aliases to follow.
    final own = File('apps/$app/lib/strings.dart');
    final strings = own.existsSync() ? own.readAsStringSync() : '';
    for (final item in items) {
      // An app's own S is looked for in that app only.
      if (item.source.startsWith('apps/') && !item.source.startsWith('apps/$app/')) continue;
      final ref = item.id.split('[').first;
      final names = <String>{ref};
      // An entry held in a catalogue list: naming the list shows it.
      for (final MapEntry(key: list, value: members) in _lists.entries) {
        if (members.contains(ref)) names.add(list);
      }
      // An `S` entry that points at a catalogue entry.
      for (final a in RegExp(
        'static\\s+const\\s+(\\w+)\\s*=\\s*${RegExp.escape(ref)}\\b',
      ).allMatches(strings)) {
        names.add('S.${a.group(1)}');
      }
      if (item.source == 'apps/$app/lib/strings.dart') names.add(ref);
      // Tally's warning catalogue is looked up through investWarningMessage;
      // naming that helper shows both a mapped entry and its generic fallback.
      if (ref == 'InvestTally.warnings' || ref == 'InvestTally.genericWarning') {
        names.add('investWarningMessage');
      }
      // Server error entries likewise show through their lookup helper, not
      // by naming one map entry in the screen source.
      if (ref == 'investErrors') names.add('investErrorMessage');
      for (final MapEntry(key: f, value: text) in texts.entries) {
        final stem = f.uri.pathSegments.last.replaceAll('.dart', '');
        if (stem == 'strings') continue;
        if (names.any((n) => RegExp('${RegExp.escape(n)}\\b').hasMatch(text))) {
          item.where.add(
            '${const {'wellness': 'Wellness', 'invest': 'Invest', 'hr': 'HR'}[app]}: '
            '${_screens[app]![stem] ?? stem}',
          );
        }
      }
    }
  }
}

String _md(String s) => s.replaceAll('|', r'\|').replaceAll('\n', '<br>');

String _csv(String s) => '"${s.replaceAll('"', '""')}"';

(String, String) _render(List<Item> items) {
  final groups = <String, List<Item>>{};
  for (final i in items) {
    final group = i.source.contains('/wellness') || i.source.contains('wellness/')
        ? 'Dutiva Wellness'
        : i.source.endsWith('carry.dart')
        ? 'Every app: carrying a memory'
        : i.source.endsWith('src/access.dart')
        ? 'Every app: sensory and access'
        : i.source.endsWith('src/agent.dart')
        ? 'Every app: how much the assistant may do'
        : i.source.endsWith('src/device_setup.dart')
        ? 'Every app: a model on this device'
        : i.source.endsWith('src/memory_model.dart')
        ? 'Every app: memory matching on this device'
        : i.source.endsWith('src/quick_reply.dart')
        ? 'Every app: instant replies'
        : i.source.contains('/hr/')
        ? 'Dutiva HR'
        : i.source.contains('/ops/')
        ? 'Dutiva Ops'
        : i.source.contains('/press/')
        ? 'Dutiva Press'
        : i.source.contains('/sentinel/')
        ? 'Dutiva Sentinel'
        : i.source.contains('/careers/')
        ? 'Dutiva Careers'
        : i.source.contains('/library/')
        ? 'Dutiva Library'
        : 'Dutiva Invest';
    (groups[group] ??= []).add(i);
  }
  final shown = items.where((i) => i.where.isNotEmpty).length;
  final md = StringBuffer()
    ..writeln('# French to review before release')
    ..writeln()
    ..writeln(
      'Generated by `dart run tool/fr_review.dart`; do not edit. '
      'Every French string a reviewer still has to approve: all of '
      "Wellness's catalogue (its French is self-authored on the web too), "
      "Invest's native words, all of HR's catalogue (ported and self-authored "
      "alike), and the words every app shares for carrying a "
      'memory. Invest\'s ported catalogue carries the web\'s authored French; '
      'only its entries explicitly marked `[FR self-authored]` are listed.',
    )
    ..writeln()
    ..writeln(
      '${items.length} strings; $shown shown in an app today, the rest '
      'in the catalogue for screens still to come. The same list, for a '
      'spreadsheet: [french.csv](french.csv).',
    )
    ..writeln()
    ..writeln(
      'For the reviewer: keep every `{placeholder}` as is; keep the '
      'hedges as strong as the English, no stronger (AGENTS.md); French '
      'uses typographic apostrophes (’) and a narrow no-break space in '
      'numbers. Change a string in `packages/dutiva_l10n` (or the app\'s '
      '`strings.dart`), then regenerate this file. The privacy-notice '
      'paragraphs are reviewed with legal: '
      '[privacy-separate-accounts](../drafts/privacy-separate-accounts.md).',
    );
  for (final MapEntry(key: g, value: list) in groups.entries) {
    md
      ..writeln()
      ..writeln('## $g (${list.length})')
      ..writeln()
      ..writeln('| String | English | French | Where it shows |')
      ..writeln('|---|---|---|---|');
    for (final i in list) {
      final where = i.where.isEmpty ? '_not shown yet_' : (i.where.toList()..sort()).join('; ');
      md.writeln('| `${i.id}` | ${_md(i.en)} | ${_md(i.fr)} | $where |');
    }
  }
  final csv = StringBuffer('product,string,english,french,where,reviewed,suggestion\n');
  for (final MapEntry(key: g, value: list) in groups.entries) {
    for (final i in list) {
      csv.write(
        [
          _csv(g),
          _csv(i.id),
          _csv(i.en),
          _csv(i.fr),
          _csv((i.where.toList()..sort()).join('; ')),
          '',
          '',
        ].join(','),
      );
      csv.write('\n');
    }
  }
  return (md.toString(), csv.toString());
}

void main(List<String> args) {
  final check = args.contains('--check');
  // Every Wellness catalogue file with strings is on the list: a new one
  // left out would never reach a reviewer.
  final missing = [
    for (final f in Directory('packages/dutiva_l10n/lib/src/wellness').listSync())
      if (f is File &&
          f.path.endsWith('.dart') &&
          f.readAsStringSync().contains('Msg(') &&
          !_sources.contains(f.path.replaceAll(r'\', '/')))
        f.path.replaceAll(r'\', '/'),
  ];
  if (missing.isNotEmpty) {
    stderr.writeln('fr_review: not in _sources: ${missing.join(', ')}');
    exit(1);
  }
  final items = [for (final p in _sources) ..._read(p)];
  _place(items);
  final (md, csv) = _render(items);
  final outputs = {'docs/review/french.md': md, 'docs/review/french.csv': csv};
  var stale = 0;
  for (final MapEntry(key: path, value: text) in outputs.entries) {
    final f = File(path);
    final now = f.existsSync() ? f.readAsStringSync() : null;
    if (now == text) continue;
    if (check) {
      stderr.writeln('fr_review: $path is out of date; run dart run tool/fr_review.dart');
      stale++;
    } else {
      f
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
    }
  }
  if (stale > 0) exit(1);
  stdout.writeln(
    check
        ? 'fr_review: up to date (${items.length} strings)'
        : 'fr_review: wrote ${items.length} strings',
  );
}
