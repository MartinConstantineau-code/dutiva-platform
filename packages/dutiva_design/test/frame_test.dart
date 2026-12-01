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

  testWidgets('a reply reads without its asterisks', (tester) async {
    await tester.pumpWidget(
      app(const Scaffold(body: MarkdownText('**Important:** give notice.\n\n- in writing'))),
    );
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('Important:'), findsOneWidget);
    expect(find.text('•'), findsOneWidget);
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
}
