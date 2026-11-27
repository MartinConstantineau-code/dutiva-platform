import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_bridge/dutiva_bridge.dart'
    show AgentCap, AgentProposal, AgentRun, AgentSettings;
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter_test/flutter_test.dart';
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
  Future<AgentProposal> undo(String id) => throw UnimplementedError();
  @override
  Future<List<AgentProposal>> agentLog() async => const [];
}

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
}
