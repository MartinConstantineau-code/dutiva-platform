import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
// The shared desktop pieces (the desktop audit, 2026-11-30): a page that
// scrolls from the whole window inside its column, the keys, the find box's
// matching, a typed date, and an assistant's Markdown.

import 'package:dutiva_design/date_input.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/markdown.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget app(Widget home) =>
    MaterialApp(theme: dutivaTheme(DutivaTokens.dark, Brightness.dark), home: home);

void main() {
  test('a column is centred in what is left', () {
    expect(pageInset(1280, PageWidth.reading), (1280 - readingColumn) / 2);
    expect(pageInset(600, PageWidth.reading), 0);
    expect(pageInset(1280, PageWidth.full), 0);
    expect(pageInset(1400, PageWidth.working), (1400 - workingColumn) / 2);
  });

  testWidgets('a page scrolls from its margin, its cards in the column', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        DutivaPage(
          title: 'Tasks',
          children: [
            for (var i = 0; i < 60; i++) Card(key: ValueKey('c$i'), child: Text('Row $i')),
          ],
        ),
      ),
    );
    final card = tester.getRect(find.byKey(const ValueKey('c0')));
    expect(card.width, readingColumn - 2 * Space.lg);
    expect(card.left, (1600 - readingColumn) / 2 + Space.lg);
    // A drag in the empty margin moves the page.
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    await tester.dragFrom(const Offset(40, 600), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('a page footer stays in view while the page scrolls', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        DutivaPage(
          title: 'Tasks',
          footer: const Text('Save', key: ValueKey('save')),
          children: [for (var i = 0; i < 60; i++) Text('Row $i')],
        ),
      ),
    );
    final before = tester.getRect(find.byKey(const ValueKey('save')));
    expect(tester.getRect(find.byType(PageFooter)).height, lessThan(100));
    await tester.dragFrom(const Offset(30, 600), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const ValueKey('save'))), before);
  });

  testWidgets('a footer appearing later keeps the scroll position', (tester) async {
    tester.view.physicalSize = const Size(390, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final show = ValueNotifier(false);
    await tester.pumpWidget(
      app(
        ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (context, visible, _) => DutivaPage(
            title: 'Tasks',
            footer: visible ? const Text('Save', key: ValueKey('save')) : null,
            children: [for (var i = 0; i < 60; i++) Text('Row $i')],
          ),
        ),
      ),
    );
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    await tester.dragFrom(const Offset(30, 400), const Offset(0, -400));
    await tester.pumpAndSettle();
    final before = position.pixels;
    expect(before, greaterThan(0));
    show.value = true;
    await tester.pumpAndSettle();
    final after = tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    expect(after, closeTo(before, 0.1));
  });

  testWidgets('a tall footer leaves the page reachable in a short window', (tester) async {
    const small = Size(390, 320);
    tester.view.physicalSize = small;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        DutivaPage(
          title: 'Tasks',
          footer: const SizedBox(
            height: 600,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Text('Save', key: ValueKey('save')),
            ),
          ),
          children: [for (var i = 0; i < 60; i++) Text('Row $i')],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.byType(PageFooter)).height,
      lessThanOrEqualTo(small.height * 0.4 + 0.1),
    );
    expect(tester.getRect(find.byType(Scrollable).first).height, greaterThan(0));
    final footer = tester.getRect(find.byType(PageFooter));
    expect(tester.getRect(find.byKey(const ValueKey('save'))).bottom > footer.bottom, isTrue);
    await tester.dragFrom(footer.center, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const ValueKey('save'))).bottom <= footer.bottom, isTrue);
  });

  testWidgets('a footer on Android does not take the page keyboard scrolling', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        DesktopKeys(
          child: Focus(
            autofocus: true,
            child: DutivaPage(
              title: 'Tasks',
              footer: const Text('Save', key: ValueKey('save')),
              children: [for (var i = 0; i < 60; i++) Text('Row $i')],
            ),
          ),
        ),
      ),
    );
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('focus in a small footer still leaves page keyboard scrolling', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      app(
        DesktopKeys(
          child: DutivaPage(
            title: 'Tasks',
            footer: Focus(
              focusNode: node,
              child: const Text('Save', key: ValueKey('save')),
            ),
            children: [for (var i = 0; i < 80; i++) Text('Row $i')],
          ),
        ),
      ),
    );
    node.requestFocus();
    await tester.pump();
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('focus in a fitting side list does not scroll another pane', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      app(
        DesktopKeys(
          child: Scaffold(
            body: Row(
              children: [
                SizedBox(
                  width: 240,
                  child: ListView(
                    primary: false,
                    children: [
                      Focus(focusNode: node, child: const Text('Employee')),
                      const Text('Second employee'),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    primary: true,
                    children: [for (var i = 0; i < 100; i++) Text('Form row $i')],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    node.requestFocus();
    await tester.pump();
    final form = tester.state<ScrollableState>(find.byType(Scrollable).last).position;
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(form.pixels, 0);
  });

  testWidgets('the rail chooses a destination, extends, and keeps a trailing action', (
    tester,
  ) async {
    var chosen = -1;
    var settings = 0;
    Widget host() => app(
      Scaffold(
        body: DutivaRail(
          selectedIndex: 0,
          onSelect: (i) => chosen = i,
          items: const [
            RailItem(icon: Icons.home_outlined, label: 'Home'),
            RailItem(icon: Icons.person_outline, label: 'People'),
          ],
          trailing: (extended) => RailAction(
            extended: extended,
            icon: Icons.settings_outlined,
            label: 'Settings',
            onPressed: () => settings++,
          ),
        ),
      ),
    );

    tester.view.physicalSize = const Size(1300, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    expect(DutivaRail.extendedIn(tester.element(find.byType(DutivaRail))), isTrue);
    await tester.tap(find.text('People'));
    expect(chosen, 1);
    await tester.tap(find.text('Settings'));
    expect(settings, 1);

    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    expect(DutivaRail.extendedIn(tester.element(find.byType(DutivaRail))), isFalse);
    await tester.tap(find.byTooltip('Settings'));
    expect(settings, 2);
  });

  testWidgets('Escape goes back unless a text field has the keyboard', (tester) async {
    var back = 0;
    await tester.pumpWidget(
      app(
        DesktopKeys(
          onBack: () => back++,
          // The page's own focus, as a route's is.
          child: const Focus(
            autofocus: true,
            child: Scaffold(
              body: Center(child: TextField(key: ValueKey('f'))),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(back, 1);
    await tester.tap(find.byKey(const ValueKey('f')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(back, 1);
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNot(isA<EditableText>()));
  });

  test('the find box matches every word, accents aside, starts first', () {
    QuickFindEntry e(String label, {String? detail}) =>
        QuickFindEntry(label: label, detail: detail, open: () {});
    final all = [
      e('Politiques'),
      e('Chantal Constantineau', detail: 'Personne'),
      e('Évaluation de probation'),
      e('Constant check'),
    ];
    expect(
      [for (final x in matchQuickFind(all, 'evaluation')) x.label],
      ['Évaluation de probation'],
    );
    expect(
      [for (final x in matchQuickFind(all, 'const')) x.label],
      ['Constant check', 'Chantal Constantineau'],
    );
    expect(matchQuickFind(all, 'chantal personne').single.label, 'Chantal Constantineau');
    expect(matchQuickFind(all, ''), hasLength(4));
    expect(foldForFind('Cœur Æsop'), 'coeur aesop');
    expect(matchQuickFind([e('Cœur')], 'coeur').single.label, 'Cœur');
    expect(matchQuickFind([e('Æsop')], 'aesop').single.label, 'Æsop');
  });

  testWidgets('the find box shows the row the arrow keys choose', (tester) async {
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showQuickFind(
                context,
                entries: [
                  QuickFindEntry(label: 'One', open: () {}),
                  QuickFindEntry(label: 'Two', detail: 'Second', open: () {}),
                ],
                text: const QuickFindText(hint: 'Find', empty: 'None', label: 'Quick find'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    bool selected(int i) => tester.widget<ListTile>(find.byKey(ValueKey('quick-find-$i'))).selected;
    expect(selected(0), isTrue);
    expect(selected(1), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(selected(0), isFalse);
    expect(selected(1), isTrue);
  });

  test('a typed date is a real one', () {
    expect(parseIsoDay('2026-03-02'), DateTime(2026, 3, 2));
    expect(parseIsoDay('2026-02-30'), isNull);
    expect(parseIsoDay('2026-3-2'), isNull);
    expect(isoDay(DateTime(2026, 11, 30)), '2026-11-30');
  });

  testWidgets('a date is typed, refused when it is not one, and read back', (tester) async {
    String? kept;
    await tester.pumpWidget(
      app(
        Scaffold(
          body: DateInput(
            label: 'Start',
            value: null,
            onChanged: (v) => kept = v,
            readable: (iso) => 'read $iso',
            text: const DateInputText(
              hint: 'YYYY-MM-DD',
              pick: 'Pick',
              clear: 'Clear',
              invalid: 'Not a date',
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '2026-02-30');
    await tester.pump();
    expect(find.text('Not a date'), findsOneWidget);
    expect(kept, isNull);
    await tester.enterText(find.byType(TextField), '2026-03-02');
    await tester.pump();
    expect(kept, '2026-03-02');
    expect(find.text('read 2026-03-02'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    expect(kept, isNull);
  });

  testWidgets('editing away from a valid date clears the parent without erasing the field', (
    tester,
  ) async {
    String? kept = '2026-03-02';
    final validity = <bool>[];
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => app(
          Scaffold(
            body: DateInput(
              label: 'Start',
              value: kept,
              onChanged: (v) => setState(() => kept = v),
              onValidityChanged: validity.add,
              readable: (iso) => iso,
              text: const DateInputText(
                hint: 'YYYY-MM-DD',
                pick: 'Pick',
                clear: 'Clear',
                invalid: 'Not a date',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '2026-03-0');
    await tester.pump();
    expect(kept, isNull, reason: 'a half-edited date is no longer the old valid one');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '2026-03-0');
    await tester.enterText(find.byType(TextField), '2026-02-30');
    await tester.pump();
    expect(validity, [true]);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '2026-02-30');
    await tester.enterText(find.byType(TextField), '2026-03-04');
    await tester.pump();
    expect(kept, '2026-03-04');
    expect(validity, [true, false]);
  });

  testWidgets('resetKey clears invalid text even when the ISO value is already null', (
    tester,
  ) async {
    var reset = 1;
    var wrong = false;
    final validity = <bool>[];
    late void Function(void Function()) outerSetState;
    Widget host() => StatefulBuilder(
      builder: (context, setOuter) {
        outerSetState = setOuter;
        return app(
          Scaffold(
            body: Column(
              children: [
                DateInput(
                  label: 'Start',
                  value: null,
                  resetKey: reset,
                  onChanged: (_) {},
                  onValidityChanged: (v) {
                    validity.add(v);
                    setOuter(() => wrong = v);
                  },
                  readable: (iso) => iso,
                  text: const DateInputText(
                    hint: 'YYYY-MM-DD',
                    pick: 'Pick',
                    clear: 'Clear',
                    invalid: 'Not a date',
                  ),
                ),
                TextButton(
                  onPressed: () => outerSetState(() => reset = 2),
                  child: const Text('reset'),
                ),
              ],
            ),
          ),
        );
      },
    );
    await tester.pumpWidget(host());
    await tester.enterText(find.byType(TextField), '2026-02-30');
    await tester.pump();
    expect(find.text('Not a date'), findsOneWidget);
    expect(wrong, isTrue);
    await tester.tap(find.text('reset'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(find.text('Not a date'), findsNothing);
    expect(wrong, isFalse);
    expect(validity, [true, false]);
  });

  test('Markdown: blocks and runs', () {
    final blocks = parseMarkdownBlocks(
      '## Notice\n\n**Important:** give *written* notice.\n\n- one\n- two\n\n1. first\n2. second',
    );
    expect(blocks[0], isA<MdHeading>());
    expect((blocks[1] as MdParagraph).text, '**Important:** give *written* notice.');
    expect([for (final b in blocks.whereType<MdItem>()) b.number], [null, null, 1, 2]);
    final runs = parseMarkdownInline(
      '**Important:** see [the Act](https://ontario.ca) and `s. 57`',
    );
    expect(runs.first.bold, isTrue);
    expect(runs.first.text, 'Important:');
    expect(runs.firstWhere((r) => r.link != null).text, 'the Act');
    expect(runs.firstWhere((r) => r.code).text, 's. 57');
    // A lone asterisk stays.
    expect(parseMarkdownInline('5 * 3').single.text, '5 * 3');
  });

  test('Markdown links open only safe destinations, parentheses included', () {
    Uri? link(String source) =>
        parseMarkdownInline(source)
            .firstWhere((r) => r.link != null, orElse: () => const MdRun('none'))
            .link;
    expect(link('[guide](https://dutiva.ca/a_(en))').toString(), 'https://dutiva.ca/a_(en)');
    expect(link('[mail](mailto:help@dutiva.ca)').toString(), 'mailto:help@dutiva.ca');
    expect(link('[phone](tel:+15145550100)').toString(), 'tel:+15145550100');
    for (final unsafe in [
      '[x](javascript:alert(1))',
      '[x](data:text/html,evil)',
      '[x](http://insecure.example)',
      '[x](file:///etc/passwd)',
      '[x](https://)',
      '[x](not-a-url)',
    ]) {
      final runs = parseMarkdownInline(unsafe);
      expect(runs.every((r) => r.link == null), isTrue, reason: unsafe);
    }
  });

  testWidgets('a reply reads without its asterisks', (tester) async {
    await tester.pumpWidget(
      app(const Scaffold(body: MarkdownText('**Important:** give notice.\n\n- in writing'))),
    );
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('Important:'), findsOneWidget);
    expect(find.text('•'), findsOneWidget);
  });

  testWidgets('a safe Markdown link opens as a Uri; an unsafe one never does', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      app(
        Scaffold(
          body: MarkdownText(
            '[safe](https://dutiva.ca/help) and [unsafe](javascript:alert(1))',
            onLink: opened.add,
          ),
        ),
      ),
    );
    final words = tester.getRect(find.textContaining('safe'));
    await tester.tapAt(words.centerLeft + const Offset(2, 0));
    await tester.pump();
    expect(opened, [Uri.parse('https://dutiva.ca/help')]);
    final unsafeRuns = parseMarkdownInline('[unsafe](javascript:alert(1))');
    expect(unsafeRuns.every((r) => r.link == null), isTrue);
  });

  testWidgets('Markdown headings are headers and edited links retire safely', (tester) async {
    await tester.pumpWidget(
      app(const Scaffold(body: MarkdownText('## Plan\n\n[old](https://dutiva.ca/old)'))),
    );
    expect(
      find.byWidgetPredicate((w) => w is Semantics && w.properties.header == true),
      findsOneWidget,
    );
    // Rebuild with a different destination, then back again: no recognizer is
    // disposed while a frame still composes its span.
    await tester.pumpWidget(
      app(const Scaffold(body: MarkdownText('## Plan\n\n[new](https://dutiva.ca/new)'))),
    );
    await tester.pump();
    await tester.pumpWidget(
      app(const Scaffold(body: MarkdownText('## Plan\n\n[old](https://dutiva.ca/old)'))),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('a reply still being written keeps the space after its last word', () {
    final blocks = parseMarkdownBlocks('From ');
    expect((blocks.single as MdParagraph).text, 'From ');
    // Inside a paragraph, a line's end space is not doubled.
    expect((parseMarkdownBlocks('one \ntwo').single as MdParagraph).text, 'one two');
  });

  testWidgets("a reply is drawn in the theme's own colours outside Dutiva's palette", (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D32))),
        home: Scaffold(body: MarkdownText('[a link](https://dutiva.ca)', onLink: (_) {})),
      ),
    );
    final rich = tester.widget<Text>(find.byType(Text).first);
    TextSpan? link;
    rich.textSpan!.visitChildren((span) {
      if (span is TextSpan && span.text == 'a link') link = span;
      return link == null;
    });
    final context = tester.element(find.byType(Scaffold));
    expect(link!.style!.color, Theme.of(context).colorScheme.primary);
  });

  testWidgets("the wheel over a narrow column's margin scrolls it", (tester) async {
    tester.view.physicalSize = const Size(1200, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        Scaffold(
          body: MarginWheel(
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 400,
                child: ListView(children: [for (var i = 0; i < 80; i++) Text('Row $i')]),
              ),
            ),
          ),
        ),
      ),
    );
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(const Offset(60, 300)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.pump();
    expect(position.pixels, 120);
    // Over the column, the column's own scroll view answers, once.
    await tester.sendEventToBinding(pointer.hover(const Offset(600, 300)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 80)));
    await tester.pump();
    expect(position.pixels, 200);
  });

  testWidgets("a phone turns the lock on without a computer's dialog", (tester) async {
    await tester.pumpWidget(app(const Scaffold(body: SizedBox())));
    expect(onComputer, isFalse);
    final context = tester.element(find.byType(Scaffold));
    expect(await confirmComputerLock(context, title: 't', body: 'b', not: 'n', go: 'g'), isTrue);
  });

  test('an emoji is its icon or nothing, and a sub-point sits under its item', () {
    expect(splitSymbols('⚠️ High-risk warning: ask counsel'), [
      isA<IconData>(),
      ' High-risk warning: ask counsel',
    ]);
    expect(splitSymbols('Done 🎉 today'), ['Done today']);
    expect(splitSymbols('🎉 Done'), ['Done']);
    final blocks = parseMarkdownBlocks('1. Health and safety\n   - A written policy\n- Next');
    expect([for (final b in blocks) (b as MdItem).depth], [0, 1, 0]);
    expect(
      markdownPlain(
        '## Steps\n\n**Quick note:** ⚠️ ask first.\n\n1. One\n  - [Ontario](https://ontario.ca)',
      ),
      'Steps\n\nQuick note: ask first.\n1. One\n  • Ontario',
    );
  });

  test('computer means a desktop platform, never merely a browser', () {
    for (final (platform, expected) in [
      (TargetPlatform.android, false),
      (TargetPlatform.iOS, false),
      (TargetPlatform.macOS, true),
      (TargetPlatform.linux, true),
      (TargetPlatform.windows, true),
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(onComputer, expected, reason: platform.name);
    }
    debugDefaultTargetPlatformOverride = null;
  });

  focusRingResizeTests();
}

void focusRingResizeTests() {
  testWidgets('the focus ring remeasures when the window layout moves its control', (tester) async {
    final oldStrategy = FocusManager.instance.highlightStrategy;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = oldStrategy);
    final node = FocusNode();
    addTearDown(node.dispose);
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Widget host() => MaterialApp(
      theme: dutivaTheme(DutivaTokens.light, Brightness.light),
      home: FocusRingLayer(
        child: Scaffold(
          body: Center(
            child: TextButton(focusNode: node, onPressed: () {}, child: const Text('Go')),
          ),
        ),
      ),
    );
    await tester.pumpWidget(host());
    node.requestFocus();
    await tester.pumpAndSettle();

    Positioned ring() => tester
        .widgetList<Positioned>(find.byType(Positioned))
        .firstWhere((p) => p.width != null && p.height != null);
    final control = tester.getCenter(find.text('Go'));
    final first = ring();
    expect(first.left, closeTo(control.dx - first.width! / 2, 1));
    expect(first.top, closeTo(control.dy - first.height! / 2, 1));

    tester.view.physicalSize = const Size(1000, 700);
    await tester.pumpAndSettle();
    final movedControl = tester.getCenter(find.text('Go'));
    final moved = ring();
    expect(moved.left, closeTo(movedControl.dx - moved.width! / 2, 1));
    expect(moved.top, closeTo(movedControl.dy - moved.height! / 2, 1));
  });
}
