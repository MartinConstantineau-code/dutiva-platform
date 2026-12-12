import 'dart:async';

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_bridge/dutiva_bridge.dart'
    show AgentCap, AgentProposal, AgentRun, AgentSettings, AgentStep;
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class _Host implements AssistantHost {
  final calls = <String>[];
  @override
  AgentSettings? agent = const AgentSettings(
    level: 'suggest',
    chosen: false,
    paused: false,
    act: [],
    dailyMax: 25,
    orgCaps: [],
    muted: [],
    weeklyFound: 0,
  );
  @override
  List<AgentProposal> proposals = const [];
  @override
  Future<void> setAgentLevel(String level) async => calls.add('level $level');
  @override
  Future<void> setAgentPaused(bool paused) async => calls.add('paused $paused');
  @override
  Future<void> setAgentAct(bool on) async => calls.add('act $on');
  @override
  Future<AgentRun> agentAsk() async => const AgentRun(proposed: 0, done: 0, expired: 0);
  @override
  Future<AgentProposal> approve(String id) => throw UnimplementedError();
  @override
  Future<void> decline(String id) async {}
  @override
  Future<void> later(String id) async => calls.add('later $id');
  @override
  Future<void> mute(String id) async => calls.add('mute $id');
  @override
  Future<void> unmute(String action) async => calls.add('unmute $action');
  @override
  Future<void> setWeekly(int? day) async => calls.add('weekly $day');
  @override
  Future<AgentProposal> undo(String id) => throw UnimplementedError();
  @override
  Future<List<AgentProposal>> agentLog() async => const [];
}

class _GatedHost extends _Host {
  final gate = Completer<void>();
  int laterCalls = 0;

  @override
  Future<void> later(String id) async {
    laterCalls++;
    await super.later(id);
    await gate.future;
  }
}

class _FailingHost extends _Host {
  bool failLog = false;

  @override
  Future<void> later(String id) => Future.error(StateError('offline'));

  @override
  Future<List<AgentProposal>> agentLog() =>
      failLog ? Future.error(StateError('offline')) : super.agentLog();
}

AgentProposal proposal(String id) => AgentProposal(
  id: id,
  kind: 'record',
  action: 'one',
  subject: const [],
  args: const [],
  sources: const [],
  state: 'pending',
  createdAt: '2026-11-27T12:00:00Z',
  expiresAt: '2026-12-04T12:00:00Z',
  undoable: false,
  origin: 'look',
  steps: const [],
);

const _look = AssistantLook(name: Msg('Helper', 'Aide'), words: _words, failure: _failure);
String _words(BuildContext context, AgentProposal p, {bool done = false}) => p.action;
Msg _failure(Object e) => const Msg('Failed', 'Échec');

Widget _app(Widget child, {Locale locale = const Locale('en', 'CA')}) => MaterialApp(
  theme: hrTheme(Brightness.light),
  locale: locale,
  supportedLocales: const [Locale('en', 'CA'), Locale('fr', 'CA')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(body: ListView(children: [child])),
);

Widget _screen(Widget child) => MaterialApp(
  theme: hrTheme(Brightness.light),
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: child,
);

void main() {
  testWidgets('the question names the assistant and sends the choice', (tester) async {
    final host = _Host();
    await tester.pumpWidget(_app(AgentQuestion(host: host, look: _look)));
    expect(find.text('How much should Helper do for you?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agent-choose-prepare')));
    expect(host.calls, ['level prepare']);
  });

  testWidgets('settings without an act kind have no switch to act alone, in French', (
    tester,
  ) async {
    final host = _Host();
    await tester.pumpWidget(
      _app(
        AgentSettingsSection(host: host, look: _look),
        locale: const Locale('fr', 'CA'),
      ),
    );
    expect(find.text('Aide de Aide'), findsOneWidget);
    expect(find.byKey(const ValueKey('agent-act')), findsNothing);
    expect(find.byKey(const ValueKey('agent-pause')), findsOneWidget);
  });

  testWidgets('the organization’s ceiling is said, and keeps the switch still', (tester) async {
    final host = _Host()
      ..agent = const AgentSettings(
        level: 'prepare',
        chosen: true,
        paused: false,
        act: ['organize'],
        dailyMax: 25,
        orgCaps: [
          AgentCap(kind: 'organize', level: 'prepare'),
          AgentCap(kind: 'record', level: 'off'),
        ],
        muted: [],
        weeklyFound: 0,
      );
    const look = AssistantLook(
      name: Msg('Helper', 'Aide'),
      words: _words,
      failure: _failure,
      actKind: 'organize',
    );
    await tester.pumpWidget(_app(AgentSettingsSection(host: host, look: look)));
    expect(
      find.text(
        'Your organization sets how far Helper may go: '
        'organizing: prepared for approval; changing records: off.',
      ),
      findsOneWidget,
    );
    final act = tester.widget<SwitchListTile>(find.byKey(const ValueKey('agent-act')));
    expect(act.value, isFalse);
    expect(act.onChanged, isNull);
    expect(find.text(AgentText.orgActLimited.en), findsOneWidget);
  });

  testWidgets(
    'a grouped suggestion lists its steps; Why this? says how it came; Later sets it aside',
    (tester) async {
      final host = _Host()
        ..proposals = const [
          AgentProposal(
            id: 'p1',
            kind: 'record',
            action: 'group',
            subject: ['x'],
            args: [],
            sources: ['a', 'b'],
            state: 'pending',
            createdAt: '2026-11-27T12:00:00Z',
            expiresAt: '2026-12-04T12:00:00Z',
            undoable: false,
            origin: 'look',
            steps: [
              AgentStep(action: 'one', args: []),
              AgentStep(action: 'two', args: []),
            ],
          ),
        ];
      await tester.pumpWidget(_app(AgentSuggestions(host: host, look: _look)));
      expect(find.text('• one'), findsOneWidget);
      expect(find.text('• two'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('why-p1')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Helper found this without being asked, because you chose “Do the legwork for me”.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Made on 2026-11-27 from 2 of your records, on this device.'),
        findsOneWidget,
      );
      expect(find.text('“Do it” does all 2 at once.'), findsOneWidget);
      expect(find.text(AgentText.whyKinds['record']!.en), findsOneWidget);
      expect(find.text('If you leave it, it goes away on 2026-12-04.'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('later-p1')));
      await tester.pumpAndSettle();
      expect(host.calls, ['later p1']);
      expect(find.text('Set aside. It comes back in 3 days.'), findsOneWidget);
    },
  );

  testWidgets('fewer like this from Why this?; the kinds stopped and the weekly day in settings', (
    tester,
  ) async {
    final host = _Host()
      ..agent = const AgentSettings(
        level: 'suggest',
        chosen: true,
        paused: false,
        act: [],
        dailyMax: 25,
        orgCaps: [],
        muted: [AgentStep(action: 'hr.move_due', args: [])],
        weeklyDay: 1,
        weeklyLast: '2026-11-23',
        weeklyFound: 3,
      )
      ..proposals = const [
        AgentProposal(
          id: 'p1',
          kind: 'remind',
          action: 'one',
          subject: [],
          args: [],
          sources: [],
          state: 'pending',
          createdAt: '2026-11-27T12:00:00Z',
          expiresAt: '2026-12-04T12:00:00Z',
          undoable: false,
          origin: 'weekly',
          steps: [],
        ),
      ];
    await tester.pumpWidget(_app(AgentSuggestions(host: host, look: _look)));
    await tester.tap(find.byKey(const ValueKey('why-p1')));
    await tester.pumpAndSettle();
    expect(find.text('Helper found this in your weekly look.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mute-p1')));
    await tester.pumpAndSettle();
    expect(host.calls, ['mute p1']);
    expect(find.text(AgentText.muted.en), findsOneWidget);

    // A fresh screen: the note above would cover the bottom of this one.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(AgentSettingsSection(host: host, look: _look)));
    expect(find.text('hr.move_due'), findsOneWidget);
    expect(find.textContaining('Last weekly look: 2026-11-23, 3 suggestions.'), findsOneWidget);
    expect(find.text('Mondays'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('unmute-hr.move_due')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('unmute-hr.move_due')));
    await tester.pumpAndSettle();
    expect(host.calls.last, 'unmute hr.move_due');
    await tester.ensureVisible(find.byKey(const ValueKey('agent-weekly-day')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agent-weekly-day')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fridays').last);
    await tester.pumpAndSettle();
    expect(host.calls.last, 'weekly 5');
  });

  testWidgets('a suggestion action is disabled while pending and cannot double-submit', (
    tester,
  ) async {
    final host = _GatedHost()..proposals = [proposal('p1')];
    await tester.pumpWidget(_app(AgentSuggestions(host: host, look: _look)));
    final later = find.byKey(const ValueKey('later-p1'));
    expect(tester.widget<TextButton>(later).onPressed, isNotNull);
    await tester.tap(later);
    await tester.pump();
    expect(host.laterCalls, 1);
    expect(tester.widget<TextButton>(later).onPressed, isNull);
    await tester.tap(later);
    await tester.pump();
    expect(host.laterCalls, 1);
    host.gate.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(later).onPressed, isNotNull);
  });

  testWidgets('a failed suggestion action is said instead of thrown away silently', (tester) async {
    final host = _FailingHost()..proposals = [proposal('p1')];
    await tester.pumpWidget(_app(AgentSuggestions(host: host, look: _look)));
    await tester.tap(find.byKey(const ValueKey('later-p1')));
    await tester.pumpAndSettle();
    expect(find.text('Failed'), findsOneWidget);
    expect(tester.widget<TextButton>(find.byKey(const ValueKey('later-p1'))).onPressed, isNotNull);
  });

  testWidgets('the log shows loading, failure and retry states', (tester) async {
    final host = _FailingHost()..failLog = true;
    await tester.pumpWidget(_screen(AgentLogScreen(host: host, look: _look)));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Failed'), findsOneWidget);
    host.failLog = false;
    await tester.tap(find.byIcon(LucideIcons.rotateCw));
    await tester.pumpAndSettle();
    expect(find.text('Nothing yet.'), findsOneWidget);
  });

  testWidgets(
    'the organization ceiling shows progress, blocks repeat saves, and restores failure',
    (tester) async {
      final gate = Completer<List<AgentCap>>();
      var saves = 0;
      var fail = false;
      final host = _Host()
        ..agent = const AgentSettings(
          level: 'suggest',
          chosen: true,
          paused: false,
          act: [],
          dailyMax: 25,
          orgCaps: [AgentCap(kind: 'record', level: 'prepare')],
          muted: [],
          weeklyFound: 0,
        );
      Future<List<AgentCap>> save(List<AgentCap> caps) {
        saves++;
        if (fail) return Future.error(StateError('offline'));
        return gate.future.then((kept) => kept);
      }

      await tester.pumpWidget(
        _app(
          AgentCeilingEditor(
            host: host,
            look: _look,
            kinds: const ['record'],
            title: const Msg('Ceiling', 'Plafond'),
            note: const Msg('Note', 'Note'),
            each: const Msg('Each person', 'Chaque personne'),
            save: save,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('org-cap-record')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('prepared for approval').last);
      await tester.pump();
      expect(saves, 1);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(find.byKey(const ValueKey('org-cap-record')))
            .onChanged,
        isNull,
      );
      gate.complete(const [AgentCap(kind: 'record', level: 'off')]);
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byKey(const ValueKey('org-cap-state-record-off')), findsOneWidget);

      fail = true;
      await tester.tap(find.byKey(const ValueKey('org-cap-record')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('only when asked').last);
      await tester.pumpAndSettle();
      expect(find.text('Failed'), findsOneWidget);
      expect(find.byKey(const ValueKey('org-cap-state-record-off')), findsOneWidget);
    },
  );
}
