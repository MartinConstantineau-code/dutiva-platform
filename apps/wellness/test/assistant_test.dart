// Mira's suggestions (ADR-0034): asked once on Today, a low-battery
// version offered and opened, the letter offered in French and declined,
// the settings in You with no switch to act alone, and no Wellness word
// out of place.

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show goTo, laptop, pumpApp, scrollTo;
import 'fake_core.dart';

FakeCore seeded() {
  final c = FakeCore();
  c.habitRows['h0'] = ('Walk after lunch', null);
  c.agentSeed.addAll([
    ('wellness.small_version', 'organize', ['h0'], ['Walk after lunch', '2']),
    ('wellness.letter', 'draft', ['2026-W46'], <String>[]),
  ]);
  return c;
}

void main() {
  testWidgets('asked once on Today, then a low-battery version is offered and opened', (
    tester,
  ) async {
    final c = seeded()..agentChosen = false;
    await pumpApp(tester, core: c);
    final question = find.byKey(const ValueKey('agent-question'));
    await scrollTo(tester, question);
    expect(find.text('How much should Mira do for you?'), findsOneWidget);
    final prepare = find.byKey(const ValueKey('agent-choose-prepare'));
    await scrollTo(tester, prepare);
    await tester.tap(prepare);
    await tester.pumpAndSettle();
    final offer = find.text(
      'This week had a few low-battery days. Give “Walk after lunch” a low-battery version for days like those?',
    );
    await scrollTo(tester, offer);
    expect(offer, findsOneWidget);
    final approve = find.byKey(const ValueKey('approve-p-1'));
    await scrollTo(tester, approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    // It opens the habit's own low-battery version, for the member's words.
    expect(find.text(WellnessGuide.smallVersion.en), findsWidgets);
  });

  testWidgets('the letter is offered on a Sunday and No, thanks keeps it so, in French', (
    tester,
  ) async {
    final c = seeded()..agentLevel = 'prepare';
    await pumpApp(tester, core: c, language: 'fr', theme: ThemeMode.dark);
    final offer = find.text(WellnessAgent.letter.fr);
    await scrollTo(tester, offer);
    expect(offer, findsOneWidget);
    final decline = find.byKey(const ValueKey('decline-p-2'));
    await scrollTo(tester, decline);
    await tester.tap(decline);
    await tester.pumpAndSettle();
    expect((await c.agentLog(10)).single.state, 'declined');
  });

  testWidgets('You holds the level and what Mira looks at, with no switch to act alone', (
    tester,
  ) async {
    await pumpApp(tester, core: seeded(), size: laptop);
    await goTo(tester, WellnessCommon.you);
    final what = find.text(WellnessAgent.what.en);
    await tester.scrollUntilVisible(what, 200, scrollable: find.byType(Scrollable).first);
    expect(what, findsOneWidget);
    expect(find.byKey(const ValueKey('agent-act')), findsNothing);
    expect(find.byKey(const ValueKey('agent-pause')), findsOneWidget);
  });

  test('no offer uses a word Wellness keeps off the screen', () {
    for (final m in [
      WellnessAgent.letter,
      WellnessAgent.letterDone,
      WellnessAgent.smallVersion,
      WellnessAgent.smallVersionDone,
      WellnessAgent.moveReminder,
      WellnessAgent.moveReminderDone,
      WellnessAgent.what,
      AgentText.question,
      AgentText.suggestBody,
      AgentText.prepareBody,
      AgentText.pauseBody,
      AgentText.stateExpired,
      AgentText.stateFailed,
    ]) {
      expect(wellnessBannedIn(m.en), isNull, reason: m.en);
      expect(wellnessBannedIn(m.fr), isNull, reason: m.fr);
    }
  });
}
