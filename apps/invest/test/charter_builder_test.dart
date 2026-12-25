// Writing the Charter (phase 8): starting it, the ten articles on a
// phone and beside each other on a laptop, edits through the core and
// sent a moment later, the figures and what each part becomes, what is
// left before signing, Tally's interview on an article, and discarding a
// draft. English and French, light and dark. The rules are the core's
// (charter_draft.rs).

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_invest/book.dart';
import 'package:dutiva_invest/charter_builder.dart';
import 'package:dutiva_invest/charter_screen.dart';
import 'package:dutiva_invest/tally_screen.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openYou, pumpApp;
import 'fake_core.dart';

Future<void> show(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    // The page's own list, not a text field's inner scroll.
    final list = find.byType(ListView).last;
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)).first,
    );
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder f) async {
  await show(tester, f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> openCharter(WidgetTester tester, {bool french = false}) async {
  await openYou(tester, french: french);
  await tap(tester, find.byKey(const ValueKey('charter-card')));
  expect(find.byType(CharterScreen), findsOneWidget);
}

/// The builder, from the Charter screen's draft card, on [article].
Future<void> openBuilder(WidgetTester tester, {bool french = false, String? article}) async {
  await openCharter(tester, french: french);
  await tap(tester, find.byKey(const ValueKey('charter-continue')));
  expect(find.byType(CharterBuilderScreen), findsOneWidget);
  if (article != null) await tap(tester, find.byKey(ValueKey('article-$article')));
}

/// The last edit the builder sent (reads and saves left out).
(String, Object?) lastEdit(FakeCore core) =>
    core.draftCalls.lastWhere((c) => c.$1 != 'save' && c.$1 != 'start');

void main() {
  testWidgets('with no Charter, Write your Charter starts a draft and opens the builder', (
    tester,
  ) async {
    final core = FakeCore()..hasCharter = false;
    await pumpApp(tester, core: core);
    await openCharter(tester);
    expect(find.text(InvestCharterBuilder.sumNone.en), findsOneWidget);
    // The old pointer to the web is gone.
    expect(find.textContaining('on the web app'), findsNothing);
    await tap(tester, find.byKey(const ValueKey('charter-write')));
    expect(core.draftCalls.first.$1, 'start');
    expect(find.byType(CharterBuilderScreen), findsOneWidget);
    // Three items block signing: A1, A2 and the rehearsal.
    expect(find.text(InvestCharterBuilder.sumDraft.en.replaceAll('{n}', '3')), findsOneWidget);
    expect(find.byKey(const ValueKey('article-a1')), findsOneWidget);
  });

  testWidgets('an article on a phone: a field goes through the core and is sent a moment later', (
    tester,
  ) async {
    final core = FakeCore()
      ..hasCharter = false
      ..draftBody = FakeCore.blankBody();
    await pumpApp(tester, core: core);
    await openBuilder(tester, article: 'a1');
    expect(find.byKey(const ValueKey('article-body-a1')), findsOneWidget);
    // What is left in this article shows under it.
    await show(tester, find.byKey(const ValueKey('findings')));
    expect(find.text(InvestCharterChecks.lines['CH2_a1']!.en), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('f-position.takeHomeMonthly')), '5000');
    await tester.pump();
    expect(lastEdit(core), ('set', ('position.takeHomeMonthly', '5000')));
    expect(core.draftCalls.where((c) => c.$1 == 'save'), isEmpty);
    // A moment after the last edit, the draft goes out.
    await tester.pump(Book.draftSaveDelay + const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(core.draftCalls.where((c) => c.$1 == 'save'), hasLength(1));
    await show(tester, find.byKey(const ValueKey('compiled')));
    expect(find.text(InvestCharterChecks.lines['CH2_a1']!.en), findsNothing);
    // What this part becomes.
    await show(tester, find.byKey(const ValueKey('compiled')));
    expect(find.text(InvestCharterBuilder.compiled['refresh']!.en), findsOneWidget);
  });

  testWidgets('on a laptop the articles sit beside the one being written (French, dark)', (
    tester,
  ) async {
    final core = FakeCore()
      ..hasCharter = false
      ..draftBody = FakeCore.blankBody();
    await pumpApp(tester, core: core, size: laptop, language: 'fr', theme: ThemeMode.dark);
    await openBuilder(tester, french: true);
    expect(find.byKey(const ValueKey('builder-articles')), findsOneWidget);
    expect(find.byKey(const ValueKey('article-body-a1')), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('article-a3')));
    expect(find.byKey(const ValueKey('article-body-a3')), findsOneWidget);
    expect(find.text(InvestCharterArticles.rehearsalTitle.fr), findsOneWidget);
    // Each drop answered; the fourth makes the risk read bind.
    for (final level in [15, 25, 35, 50]) {
      await tap(tester, find.byKey(ValueKey('f-rehearsal.answers.$level-hold')));
    }
    expect(lastEdit(core), ('set', ('rehearsal.answers.50', 'hold')));
    await show(tester, find.byKey(const ValueKey('binding')));
    expect(find.byKey(const ValueKey('binding')), findsOneWidget);
  });

  testWidgets('a goal is added and taken back; the waterfall reorders', (tester) async {
    final core = FakeCore()
      ..hasCharter = false
      ..draftBody = FakeCore.blankBody();
    await pumpApp(tester, core: core, size: laptop);
    await openBuilder(tester, article: 'a2');
    await tap(tester, find.byKey(const ValueKey('add-goals')));
    expect(lastEdit(core), ('add', ('goals', '')));
    expect(find.byKey(const ValueKey('f-goals.0.name')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('f-goals.0.name')), 'House');
    await tester.pump();
    await tap(tester, find.byKey(const ValueKey('f-goals.0.accounts-fhsa')));
    expect(lastEdit(core), ('set', ('goals.0.accounts', 'fhsa')));
    // The goal's math shows under it.
    expect(
      find.text(InvestCharterArticles.needsRate.en.replaceAll('{pct}', '4.2%')),
      findsOneWidget,
    );
    await tap(tester, find.byKey(const ValueKey('remove-goals-0')));
    expect(lastEdit(core), ('remove', ('goals.0', '')));
    await tap(tester, find.byKey(const ValueKey('article-a7')));
    await tap(
      tester,
      find.byTooltip(
        '${InvestCharterArticles.moveDown.en} — '
        '${InvestCharterArticles.wfEmergency.en}',
      ),
    );
    expect(lastEdit(core), ('down', ('cashFlow.waterfall.0', '')));
  });

  testWidgets('Ask Tally opens an interview on the article; each turn carries it', (tester) async {
    final core = FakeCore()
      ..hasCharter = false
      ..draftBody = FakeCore.blankBody();
    final (book, _, _) = await pumpApp(tester, core: core, size: laptop);
    await openBuilder(tester, article: 'a5');
    await tap(tester, find.byKey(const ValueKey('ask-tally')));
    expect(find.byType(ChatScreen), findsOneWidget);
    final opening = InvestCharterBuilder.interviewAsk.en.replaceAll('{article}', 'A5');
    expect(find.text(opening), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await tester.pumpAndSettle();
    expect(core.tallyCalls.last, ('interview', ('a5', opening)));
    expect(book.interviewOf('chat-interview'), 'a5');
  });

  testWidgets(
    'a draft not ready says what is left instead of offering to sign; it can be discarded',
    (tester) async {
      final core = FakeCore()
        ..hasCharter = false
        ..draftBody = FakeCore.blankBody();
      await pumpApp(tester, core: core, language: 'fr');
      await openCharter(tester, french: true);
      expect(find.byKey(const ValueKey('charter-sign')), findsNothing);
      expect(find.byKey(const ValueKey('charter-sign-blocked')), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('charter-discard')));
      await tester.tap(find.text(InvestCharterBuilder.discardDraft.fr).last);
      await tester.pumpAndSettle();
      expect(core.draftCalls.last.$1, 'discard');
      expect(find.byKey(const ValueKey('charter-write')), findsOneWidget);
    },
  );

  testWidgets('a save conflict keeps the local copy and offers the server version', (tester) async {
    final core = FakeCore()
      ..hasCharter = false
      ..draftBody = FakeCore.blankBody()
      ..saveDraftFailure = const Failure(kind: FailureKind.rejected, code: 'sync_conflict');
    final (book, _, _) = await pumpApp(tester, core: core);
    await openBuilder(tester, article: 'a1');
    await tester.enterText(find.byKey(const ValueKey('f-position.takeHomeMonthly')), '5000');
    await tester.pump();
    await tester.pump(Book.draftSaveDelay + const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    expect(core.draftCalls.where((c) => c.$1 == 'save'), hasLength(1));
    expect(book.draftSaveFailure?.code, 'sync_conflict');
    expect(book.draft?.unsent, isTrue);
    expect(find.text(InvestCharterBuilder.conflictTitle.en), findsOneWidget);
    expect(find.text(InvestCharterBuilder.conflictBody.en), findsOneWidget);
    expect(core.draftUnsent, isTrue);

    await tap(tester, find.byKey(const ValueKey('draft-use-server')));
    expect(find.text(InvestCharterBuilder.useServerTitle.en), findsOneWidget);
    await tester.tap(find.text(InvestCommon.cancel.en));
    await tester.pumpAndSettle();
    expect(core.draftUnsent, isTrue);
    expect(core.draftCalls.where((c) => c.$1 == 'acceptServer'), isEmpty);

    await tap(tester, find.byKey(const ValueKey('draft-use-server')));
    await tester.tap(find.text(InvestCharterBuilder.useServer.en).last);
    await tester.pumpAndSettle();
    expect(core.draftCalls.where((c) => c.$1 == 'acceptServer'), hasLength(1));
    expect(core.draftUnsent, isFalse);
    expect(find.byKey(const ValueKey('draft-conflict')), findsNothing);
    expect(find.text(InvestCharterBuilder.serverVersionUsed.en), findsOneWidget);
  });

  testWidgets('a conflict is visible even when sync swallowed the failed write', (tester) async {
    final core = FakeCore()
      ..hasCharter = false
      ..draftBody = FakeCore.blankBody()
      ..draftUnsent = true
      ..draftConflicted = true;
    final (book, _, _) = await pumpApp(tester, core: core);
    await openBuilder(tester, article: 'a1');

    expect(book.draftSaveFailure, isNull);
    expect(find.text(InvestCharterBuilder.conflictTitle.en), findsOneWidget);
    expect(find.byKey(const ValueKey('draft-use-server')), findsOneWidget);
  });

  testWidgets('the conflict choice is French too', (tester) async {
    final core = FakeCore()
      ..hasCharter = false
      ..draftBody = FakeCore.blankBody()
      ..saveDraftFailure = const Failure(kind: FailureKind.rejected, code: 'sync_conflict');
    await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
    await openBuilder(tester, french: true, article: 'a1');
    await tester.enterText(find.byKey(const ValueKey('f-position.takeHomeMonthly')), '5000');
    await tester.pump();
    await tester.pump(Book.draftSaveDelay + const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    expect(find.text(InvestCharterBuilder.conflictTitle.fr), findsOneWidget);
    expect(find.text(InvestCharterBuilder.conflictBody.fr), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('draft-use-server')));
    expect(find.text(InvestCharterBuilder.useServerTitle.fr), findsOneWidget);
    expect(find.text(InvestCharterBuilder.useServerBody.fr), findsOneWidget);
    await tester.tap(find.text(InvestCommon.cancel.fr));
    await tester.pumpAndSettle();
    expect(core.draftUnsent, isTrue);
  });

  testWidgets('with a Charter in force, Change your Charter starts a draft from it', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openCharter(tester);
    await tap(tester, find.byKey(const ValueKey('charter-edit')));
    expect(core.draftCalls.first.$1, 'start');
    expect(find.byType(CharterBuilderScreen), findsOneWidget);
  });
}
