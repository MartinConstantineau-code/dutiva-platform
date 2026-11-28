// The card every assistant shows while it thinks on this device and no
// model there can answer (ADR-0018, amended 2026-11-28).

import 'dart:async';

import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Port implements DeviceSetupPort {
  _Port(this._status, {this.ready = false});

  DeviceAiStatus _status;
  bool ready;
  int asked = 0;
  int prepared = 0;
  final _download = StreamController<double>();

  @override
  Future<DeviceAiStatus> status() async {
    asked++;
    return _status;
  }

  @override
  Future<bool> gemmaReady() async => ready;

  @override
  Future<void> prepareBuiltIn() async {
    prepared++;
    _status = const DeviceAiStatus(builtIn: 'available', builtInName: 'Chrome', gemma: true);
  }

  @override
  Stream<double> downloadGemma() => _download.stream;

  @override
  GemmaModel get gemma => GemmaModel.gemma4E2B;
}

Future<void> _pump(WidgetTester tester, Widget child, {Locale locale = const Locale('en', 'CA')}) =>
    tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: ListView(children: [child])),
      ),
    );

const _chrome = DeviceAiStatus(builtIn: 'downloadable', builtInName: 'Chrome', gemma: true);

void main() {
  testWidgets('a model that can answer: no card, and it is warmed', (tester) async {
    var warmed = 0;
    await _pump(
      tester,
      DeviceSetupCard(
        port: _Port(_chrome, ready: true),
        assistant: const Msg('Mira', 'Mira'),
        warmUp: () async => warmed++,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('device-setup')), findsNothing);
    expect(warmed, 1);
  });

  testWidgets('no model yet: turn on the built-in one, or download Gemma', (tester) async {
    final port = _Port(_chrome);
    var warmed = 0;
    await _pump(
      tester,
      DeviceSetupCard(
        port: port,
        assistant: const Msg('Mira', 'Mira'),
        warmUp: () async => warmed++,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mira thinks on this device'), findsOneWidget);
    expect(find.text('Turn on the built-in model (Chrome)'), findsOneWidget);
    expect(find.byKey(const ValueKey('device-setup-gemma')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('device-setup-builtin')));
    await tester.pumpAndSettle();
    expect(port.prepared, 1);
    expect(find.byKey(const ValueKey('device-setup')), findsNothing);
    expect(warmed, 1);
  });

  testWidgets('a device with no model at all says so plainly, in French too', (tester) async {
    await _pump(
      tester,
      DeviceSetupCard(
        port: _Port(DeviceAiStatus.none),
        assistant: const Msg('The Advisor', 'Le Conseiller'),
      ),
      locale: const Locale('fr', 'CA'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Le Conseiller réfléchit sur cet appareil'), findsOneWidget);
    expect(find.textContaining('Chrome sur un ordinateur le peut'), findsOneWidget);
    expect(find.byKey(const ValueKey('device-setup-gemma')), findsNothing);
  });

  testWidgets('the gate shows the card only while the assistant thinks here', (tester) async {
    var brain = 'dutiva';
    await _pump(
      tester,
      DeviceSetupGate(
        brain: () async => brain,
        port: _Port(_chrome),
        assistant: const Msg('Tally', 'Tally'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('device-setup')), findsNothing);
    brain = 'device';
    await _pump(
      tester,
      DeviceSetupGate(
        key: const ValueKey('again'),
        brain: () async => brain,
        port: _Port(_chrome),
        assistant: const Msg('Tally', 'Tally'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('device-setup')), findsOneWidget);
  });
}
