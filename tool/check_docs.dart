// check_docs: a drift guard between the code and its docs.
//
//   dart run tool/check_docs.dart      (from the repository root)
//   dart tool/check_docs.dart --adr-links-only  (lightweight ADR/validation links)
//
// Fails when:
// 1. a relative Markdown link (or its #anchor) in the docs points nowhere;
// 2. a wiki page is not linked from docs/wiki/Home.md;
// 3. a public `Core` method is missing from either binding adapter, or
//    from docs/wiki/Core.md (the parity rule in AGENTS.md);
// 4. a module in core/dutiva-core/src is not named in docs/wiki/Core.md;
// 5. a `CoreError` variant is not named in docs/wiki/Core.md.

import 'dart:io';

final failures = <String>[];
void fail(String where, String why) => failures.add('$where: $why');

String read(String path) => File(path).readAsStringSync();

/// Every Markdown file the repo owns: docs/ and the READMEs and AGENTS.md
/// outside generated or vendored folders.
List<File> markdownFiles() {
  final skip = RegExp(r'(^|/)(\.git|build|\.dart_tool|cargokit|ios|target|\.gradle|\.build|third_party|node_modules)(/|$)');
  final found = <File>[];
  // Skipped folders are never entered: a build tree's paths can be too long
  // to list on Windows.
  void walk(Directory dir) {
    for (final e in dir.listSync(followLinks: false)) {
      if (skip.hasMatch(_rel(e.path))) continue;
      if (e is Directory) {
        walk(e);
      } else if (e is File && e.path.endsWith('.md')) {
        found.add(e);
      }
    }
  }

  walk(Directory('.'));
  return found;
}

String _rel(String path) {
  final p = path.replaceAll('\\', '/');
  return p.startsWith('./') ? p.substring(2) : p;
}

/// GitLab/GitHub heading anchors: lowercase, punctuation dropped, spaces to hyphens.
String slug(String heading) =>
    heading.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 _\-]'), '').trim().replaceAll(' ', '-');

Set<String> anchorsOf(String markdown) => RegExp(
  r'^#{1,6}\s+(.+?)\s*$',
  multiLine: true,
).allMatches(markdown).map((m) => slug(m.group(1)!)).toSet();

void checkLinks(List<File> files) {
  final link = RegExp(r'\]\(([^)\s]+)\)');
  for (final file in files) {
    final rel = _rel(file.path);
    final text = file.readAsStringSync();
    // Links inside fenced code blocks are examples, not links.
    final prose = text.replaceAll(RegExp(r'```[\s\S]*?```'), '');
    for (final m in link.allMatches(prose)) {
      final target = m.group(1)!;
      if (RegExp(r'^[a-z]+:').hasMatch(target)) continue; // http:, mailto:
      final hash = target.indexOf('#');
      final path = hash < 0 ? target : target.substring(0, hash);
      final anchor = hash < 0 ? null : target.substring(hash + 1);
      final resolved = path.isEmpty
          ? file
          : File(
              Uri.directory(
                file.parent.absolute.path,
                windows: Platform.isWindows,
              ).resolve(path).toFilePath(windows: Platform.isWindows),
            );
      if (!resolved.existsSync() && !Directory(resolved.path).existsSync()) {
        fail(rel, 'link to `$target` points at nothing');
        continue;
      }
      if (anchor != null && resolved.path.endsWith('.md')) {
        if (!anchorsOf(resolved.readAsStringSync()).contains(anchor)) {
          fail(rel, 'link to `$target`: no heading makes the anchor #$anchor');
        }
      }
    }
  }
}

void checkIndex() {
  final home = read('docs/wiki/Home.md');
  for (final f in Directory('docs/wiki').listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    if (!name.endsWith('.md') || name == 'Home.md') continue;
    if (!home.contains('($name)')) fail('docs/wiki/Home.md', 'page $name is not in the index');
  }
}

/// `pub fn name(` inside the first `impl Core {` (or `impl crate::Core {`)
/// block of a file.
List<String> coreMethods(String source) {
  var start = source.indexOf('impl Core {');
  if (start < 0) start = source.indexOf('impl crate::Core {');
  if (start < 0) return const [];
  final body = source.substring(start, _blockEnd(source, source.indexOf('{', start)));
  return RegExp(
    r'^    pub fn (\w+)\(',
    multiLine: true,
  ).allMatches(body).map((m) => m.group(1)!).toList();
}

int _blockEnd(String s, int open) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    if (s[i] == '{') depth++;
    if (s[i] == '}' && --depth == 0) return i;
  }
  return s.length;
}

void checkParity() {
  final methods = [
    ...coreMethods(read('core/dutiva-core/src/api.rs')),
    ...coreMethods(read('core/dutiva-core/src/preview.rs')),
    ...coreMethods(read('core/dutiva-core/src/memory.rs')),
    ...coreMethods(read('core/dutiva-core/src/checkin.rs')),
    ...coreMethods(read('core/dutiva-core/src/mira.rs')),
    ...coreMethods(read('core/dutiva-core/src/guide.rs')),
    ...coreMethods(read('core/dutiva-core/src/practice.rs')),
    ...coreMethods(read('core/dutiva-core/src/community.rs')),
    ...coreMethods(read('core/dutiva-core/src/notes.rs')),
    ...coreMethods(read('core/dutiva-core/src/media.rs')),
    ...coreMethods(read('core/dutiva-core/src/library.rs')),
    ...coreMethods(read('core/dutiva-core/src/live.rs')),
    ...coreMethods(read('core/dutiva-core/src/habits.rs')),
    ...coreMethods(read('core/dutiva-core/src/days.rs')),
    ...coreMethods(read('core/dutiva-core/src/journal.rs')),
    ...coreMethods(read('core/dutiva-core/src/record.rs')),
    ...coreMethods(read('core/dutiva-core/src/reminders.rs')),
    ...coreMethods(read('core/dutiva-core/src/account.rs')),
    ...coreMethods(read('core/dutiva-core/src/voice.rs')),
    ...coreMethods(read('core/dutiva-core/src/assistant.rs')),
    ...coreMethods(read('core/dutiva-core/src/agent.rs')),
  ];
  // ADR-0031: zero public monolithic methods is the finished product-object state.
  final adapters = {
    'packages/dutiva_bridge/rust/src/api/core.rs': read(
      'packages/dutiva_bridge/rust/src/api/core.rs',
    ),
    'bindings/uniffi/src/lib.rs': read('bindings/uniffi/src/lib.rs'),
  };
  final coreDoc = read('docs/wiki/Core.md');
  // The adapters name the constructors after what they open; `Core::open`
  // takes a Rust trait object, so it has no binding.
  const adapterName = {
    'open_supabase': 'open',
    'open_preview': 'preview',
    'open_wellness_preview': 'wellness_preview',
  };
  for (final name in methods) {
    if (!coreDoc.contains('`$name(') && !coreDoc.contains('`$name`')) {
      fail('docs/wiki/Core.md', '`Core::$name` is not in the API table');
    }
    if (name == 'open') continue;
    final exposed = adapterName[name] ?? name;
    for (final MapEntry(key: path, value: src) in adapters.entries) {
      if (!RegExp('pub fn $exposed\\(').hasMatch(src)) {
        fail(path, '`Core::$name` has no `$exposed` here (both adapters expose the same API)');
      }
    }
  }
}

void checkModules() {
  final coreDoc = read('docs/wiki/Core.md');
  for (final f in Directory('core/dutiva-core/src').listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    if (name.endsWith('.rs') && !coreDoc.contains('`$name`')) {
      fail('docs/wiki/Core.md', 'module `$name` is not in the modules table');
    }
  }
}

void checkErrors() {
  final source = read('core/dutiva-core/src/error.rs');
  final start = source.indexOf('pub enum CoreError {');
  final body = source.substring(start, _blockEnd(source, source.indexOf('{', start)));
  final coreDoc = read('docs/wiki/Core.md');
  for (final m in RegExp(r'^    ([A-Z]\w*)\b', multiLine: true).allMatches(body)) {
    final variant = m.group(1)!;
    if (!coreDoc.contains('`$variant')) {
      fail('docs/wiki/Core.md', '`CoreError::$variant` is not in the errors table');
    }
  }
}

void main(List<String> args) {
  final adrOnly = args.length == 1 && args.single == '--adr-links-only';
  if (args.isNotEmpty && !adrOnly) {
    stderr.writeln('Usage: dart tool/check_docs.dart [--adr-links-only]');
    exit(2);
  }
  final files = adrOnly
      ? [
          for (final path in ['docs/adr', 'docs/validation'])
            ...Directory(path)
                .listSync(recursive: true, followLinks: false)
                .whereType<File>()
                .where((f) => f.path.endsWith('.md')),
          File('AGENTS.md'),
        ]
      : markdownFiles();
  checkLinks(files);
  if (!adrOnly) {
    checkIndex();
    checkParity();
    checkModules();
    checkErrors();
  }
  if (failures.isNotEmpty) {
    stderr.writeln('check_docs: ${failures.length} problem(s):');
    for (final f in failures) {
      stderr.writeln('  $f');
    }
    exit(1);
  }
  stdout.writeln('check_docs: clean (${files.length} Markdown files)');
}
