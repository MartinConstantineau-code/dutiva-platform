// Actions that must happen once and say when they fail: the support card
// that stays through a successful post, an inbox that comes back after a
// failed load, a post deleted only once asked, and a double tap that does
// one thing.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_wellness/library_screen.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

const phone = Size(400, 932);

DateTime morning() => DateTime(2026, 11, 10, 9);

Future<Vault> pumpApp(WidgetTester tester, FakeCore core) async {
  tester.view.physicalSize = phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {});
  final vault = Vault(core, now: morning);
  await vault.load();
  await tester.pumpWidget(WellnessApp(boot: Future.value(vault), prefs: prefs, now: morning));
  await tester.pumpAndSettle();
  return vault;
}

/// Scrolls the first list until [finder] is built and on screen.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

const river = CommunityMe(
  handle: 'quiet river',
  handleStatus: 'active',
  tier: 'established',
  suspended: false,
  joined: [],
);

/// A fake whose inbox, deletion and exercise calls can fail or wait.
class _Core extends FakeCore {
  Failure? notesFailure;
  Failure? deleteFailure;
  Completer<void>? startGate;
  Completer<void>? finishGate;
  int finishes = 0;

  @override
  Future<NotesInbox> notes() async {
    if (notesFailure case final f?) throw f;
    return super.notes();
  }

  @override
  Future<void> deletePost(String postId) async {
    if (deleteFailure case final f?) throw f;
    return super.deletePost(postId);
  }

  @override
  Future<String> startExercise(String exerciseId, {required bool byMira}) async {
    await startGate?.future;
    return super.startExercise(exerciseId, byMira: byMira);
  }

  @override
  Future<void> finishExercise(String runId, List<ExerciseAnswer> answers, String? closing) async {
    finishes++;
    await finishGate?.future;
    return super.finishExercise(runId, answers, closing);
  }
}

const offline = Failure(kind: FailureKind.offline, code: '');

/// The platform's dialog (`AlertDialog.adaptive` is a subtype).
final dialog = find.byWidgetPredicate((w) => w is AlertDialog);

void main() {
  testWidgets('a crisis post from Circles keeps the support card after it publishes', (
    tester,
  ) async {
    final core = _Core()..me = river;
    await pumpApp(tester, core);
    await tester.tap(find.text(S.placeCircles.en).last);
    await tester.pumpAndSettle();
    final compose = find.byKey(const ValueKey('stream-compose'));
    await scrollTo(tester, compose);
    await tester.tap(compose);
    await tester.pumpAndSettle();
    const heavy = 'I want to kill myself';
    await tester.enterText(find.byKey(const ValueKey('community-composer')), heavy);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
    await tester.pumpAndSettle();
    // The server published it; the sheet stays open on the card.
    expect(core.submitted, [heavy]);
    expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('call-988')), findsOneWidget);
    // The member closes the card; then the sheet goes.
    await tester.tap(find.text(WellnessCommunity.supportDismiss.en));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('support-card')), findsNothing);
    expect(find.byKey(const ValueKey('community-composer')), findsNothing);
  });

  testWidgets('the notes inbox comes back after a failed load, and a failed refresh keeps it', (
    tester,
  ) async {
    final core = _Core()
      ..me = river
      ..notesFailure = offline
      ..inbox = NotesInbox(
        incoming: const [],
        sent: const [],
        threads: const [NoteThread(id: 't1', otherHandle: 'sam', lastFromThem: true)],
        blocked: const [],
      );
    await pumpApp(tester, core);
    await tester.tap(find.text(S.placeTalk.en).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notes-failure')), findsOneWidget);
    expect(find.byKey(const ValueKey('thread-t1')), findsNothing);

    // Back online: "Try again" brings the inbox.
    core.notesFailure = null;
    await tester.tap(find.byKey(const ValueKey('notes-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notes-failure')), findsNothing);
    expect(find.byKey(const ValueKey('thread-t1')), findsOneWidget);

    // Offline again: a pulled refresh says so and keeps the inbox.
    core.notesFailure = offline;
    await tester.fling(find.byKey(const ValueKey('thread-t1')), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('thread-t1')), findsOneWidget);
    expect(find.byKey(const ValueKey('notes-failure')), findsNothing);
    expect(find.text(S.errOffline.en), findsOneWidget);
  });

  testWidgets('deleting a post asks first, and a failed delete says why', (tester) async {
    final core = _Core()
      ..me = river
      ..posts.add(FakeCore.postOf('c0', 'First words.', mine: true));
    await pumpApp(tester, core);
    // The posts are Circles' (the grove moved from Home, 2026-11-29).
    await tester.tap(find.text(S.placeCircles.en).last);
    await tester.pumpAndSettle();
    final delete = find.byKey(const ValueKey('delete-c0'));
    await scrollTo(tester, delete);

    // Asked, and cancelled: nothing goes.
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.tap(find.text(WellnessCommon.cancel.en));
    await tester.pumpAndSettle();
    expect(core.posts, hasLength(1));

    final yes = find.descendant(
      of: dialog,
      matching: find.widgetWithText(FilledButton, WellnessCommunity.delete.en),
    );

    // Confirmed, offline: the post stays, with why.
    core.deleteFailure = offline;
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(yes);
    await tester.pumpAndSettle();
    expect(core.posts, hasLength(1));
    expect(find.text(S.errOffline.en), findsOneWidget);

    // Confirmed, online: gone.
    core.deleteFailure = null;
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(yes);
    await tester.pumpAndSettle();
    expect(core.posts, isEmpty);
    expect(find.text('First words.'), findsNothing);
  });

  testWidgets('a double tap starts one exercise, and Done twice closes one page', (tester) async {
    final core = _Core()
      ..reads = const [
        LibraryRead(
          slug: 'sleep-hygiene',
          title: 'Winding down',
          body: 'A short read about evenings.',
          theme: 'sleep',
          exerciseSlug: 'wind-down',
          minutes: 1,
        ),
      ];
    await pumpApp(tester, core);
    await tester.tap(find.text(S.placeStory.en).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shelf-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('theme-sleep')));
    await tester.pumpAndSettle();

    // Two taps while the run starts: one run, one flow.
    core.startGate = Completer<void>();
    final start = find.descendant(
      of: find.byKey(const ValueKey('lib-exercise-wind-down')),
      matching: find.byType(FilledButton),
    );
    await tester.tap(start);
    await tester.tap(start);
    core.startGate!.complete();
    await tester.pumpAndSettle();
    expect(core.runs, hasLength(1));
    expect(find.text('Dim the lights.'), findsOneWidget);

    await tester.tap(find.text(WellnessExercise.next.en));
    await tester.pumpAndSettle();
    await tester.tap(find.text(WellnessExercise.last.en));
    await tester.pumpAndSettle();

    // Two taps on Done while it finishes: finished once, one page closed.
    core.finishGate = Completer<void>();
    final done = find.byKey(const ValueKey('exercise-done'));
    await tester.tap(done);
    await tester.pump();
    await tester.tap(done, warnIfMissed: false);
    core.finishGate!.complete();
    await tester.pumpAndSettle();
    expect(core.finishes, 1);
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('lib-exercise-wind-down')), findsOneWidget);
  });
}
