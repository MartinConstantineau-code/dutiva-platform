import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('kept under the same names in every app, and read back', () {
    expect(AccessSetting.lowStimulation.key('wellness'), 'wellness.low_stimulation');
    expect(AccessSetting.focusMode.key('hr'), 'hr.focus_mode');
    final kept = {'hr.larger_text': 'on', 'hr.hide_counts': 'on', 'hr.reduce_motion': 'off'};
    final s = AccessSettings.fromStored((k) => kept[k], 'hr');
    expect((s.largerText, s.hideCounts, s.reduceMotion, s.focusMode), (true, true, false, false));
    expect(
      s.with_(AccessSetting.largerText, false),
      const AccessSettings({AccessSetting.hideCounts}),
    );
  });

  test('larger text is one step on top of the device; reduce motion joins it', () {
    const device = MediaQueryData(textScaler: TextScaler.linear(1.5));
    final larger = applyAccess(device, const AccessSettings({AccessSetting.largerText}));
    expect(larger.textScaler.scale(10), closeTo(18.75, 0.001));
    expect(larger.disableAnimations, isFalse);
    final still = applyAccess(device, const AccessSettings({AccessSetting.reduceMotion}));
    expect(still.disableAnimations, isTrue);
    // The device's own setting stills the app whatever the member chose.
    const deviceStill = MediaQueryData(disableAnimations: true);
    expect(applyAccess(deviceStill, const AccessSettings()).disableAnimations, isTrue);
  });

  test('reading-friendly type loosens every style and keeps the face', () {
    final base = ThemeData(fontFamily: 'Lora');
    final read = accessTheme(base, const AccessSettings({AccessSetting.readingType}));
    final body = read.textTheme.bodyMedium!;
    expect(body.letterSpacing, (base.textTheme.bodyMedium!.letterSpacing ?? 0) + 0.2);
    expect(body.height, greaterThan(base.textTheme.bodyMedium!.height ?? 1.0));
    expect(body.fontFamily, base.textTheme.bodyMedium!.fontFamily);
    expect(identical(accessTheme(base, const AccessSettings()), base), isTrue);
  });

  testWidgets('the panel names each setting and says what it does here', (tester) async {
    var turned = <(AccessSetting, bool)>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: supportedLocales.last,
        supportedLocales: supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccessPanel(
              settings: const AccessSettings({AccessSetting.focusMode}),
              hints: const {AccessSetting.largerText: AccessText.largerTextHint},
              onChanged: (s, on) => turned = [...turned, (s, on)],
            ),
          ),
        ),
      ),
    );
    for (final s in AccessSetting.values) {
      expect(find.text(s.label.fr), findsOneWidget);
    }
    expect(find.text(AccessText.largerTextHint.fr), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('access-hide_counts')));
    await tester.tap(find.byKey(const ValueKey('access-focus_mode')));
    expect(turned, [(AccessSetting.hideCounts, true), (AccessSetting.focusMode, false)]);
  });
}
