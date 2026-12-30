import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _ExtraTheme extends ThemeExtension<_ExtraTheme> {
  const _ExtraTheme(this.value);
  final int value;
  @override
  _ExtraTheme copyWith({int? value}) => _ExtraTheme(value ?? this.value);
  @override
  _ExtraTheme lerp(_ExtraTheme? other, double t) => other ?? this;
}

void main() {
  test('kept under the same names in every app, and read back', () {
    expect(AccessSetting.lowStimulation.key('wellness'), 'wellness.low_stimulation');
    expect(AccessSetting.focusMode.key('hr'), 'hr.focus_mode');
    final kept = {'hr.larger_text': 'on', 'hr.hide_counts': 'on', 'hr.reduce_motion': 'off'};
    final s = AccessSettings.fromStored((k) => kept[k], 'hr');
    expect(
      (s.largerText, s.hideCounts, s.reduceMotion, s.focusMode, s.highContrast),
      (true, true, false, false, false),
    );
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
    final contrast = applyAccess(device, const AccessSettings({AccessSetting.highContrast}));
    expect(contrast.highContrast, isTrue);
    const deviceContrast = MediaQueryData(highContrast: true);
    expect(applyAccess(deviceContrast, const AccessSettings()).highContrast, isTrue);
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

  test('high contrast strengthens secondary text and borders in one palette', () {
    final base = ThemeData(
      extensions: const [DutivaTokens.light, WellnessTokens.light, EconomieTokens.light],
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    );
    final strong = highContrastTheme(base);
    expect(strong.colorScheme.onSurfaceVariant, strong.colorScheme.onSurface);
    expect(strong.dividerColor, DutivaTokens.light.text2);
    expect(strong.textTheme.bodyMedium!.color, strong.colorScheme.onSurface);
    final dutiva = strong.extension<DutivaTokens>()!;
    expect(dutiva.text2, DutivaTokens.light.text1);
    expect(dutiva.line, DutivaTokens.light.lineStrong);
    expect(dutiva.lineStrong, DutivaTokens.light.text2);
    final wellness = strong.extension<WellnessTokens>()!;
    expect(wellness.text2, WellnessTokens.light.text1);
    expect(wellness.line, WellnessTokens.light.lineStrong);
    expect(wellness.lineStrong, WellnessTokens.light.text2);
    final economie = strong.extension<EconomieTokens>()!;
    expect(economie.text2, EconomieTokens.light.text1);
    expect(economie.line, EconomieTokens.light.lineStrong);
    expect(economie.lineStrong, EconomieTokens.light.text2);
    final border = strong.inputDecorationTheme.border! as OutlineInputBorder;
    expect(border.borderSide.color, DutivaTokens.light.text1);
  });

  test('high contrast rebuilds component themes and keeps unrelated extensions', () {
    final base = dutivaTheme(
      DutivaTokens.light,
      Brightness.light,
    ).copyWith(extensions: const [DutivaTokens.light, _ExtraTheme(3)]);
    final strong = highContrastTheme(base);
    final tokens = strong.extension<DutivaTokens>()!;
    expect(strong.extension<_ExtraTheme>()?.value, 3);
    expect(
      strong.outlinedButtonTheme.style?.side?.resolve({})?.color,
      tokens.lineStrong,
      reason: 'button borders come from the contrasted tokens, not the captured originals',
    );
    expect(strong.chipTheme.side?.color, tokens.lineStrong);
  });

  test('high contrast keeps Économie product tokens inside its own theme', () {
    final base = economieTheme(EconomieTokens.light, Brightness.light);
    final strong = highContrastTheme(base);
    final tokens = strong.extension<EconomieTokens>()!;
    expect(tokens.text2, EconomieTokens.light.text1);
    expect(tokens.line, EconomieTokens.light.lineStrong);
    expect(tokens.signal, EconomieTokens.light.signal);
    expect(strong.extension<DutivaTokens>()!.signal, EconomieTokens.light.signal);
  });

  test('high contrast keeps Wellness its own theme while strengthening it', () {
    final base = wellnessTheme(WellnessTokens.light, Brightness.light);
    final strong = highContrastTheme(base);
    expect(strong.extension<DutivaTokens>()!.text2, DutivaTokens.light.text1);
    expect(strong.extension<WellnessTokens>()!.text2, WellnessTokens.light.text1);
    expect(strong.textTheme.titleLarge?.fontFamily, base.textTheme.titleLarge?.fontFamily);
    expect(
      strong.appBarTheme.titleTextStyle?.fontFamily,
      base.appBarTheme.titleTextStyle?.fontFamily,
    );
  });

  testWidgets('high contrast follows the setting or the device once, at the root', (tester) async {
    Future<ColorScheme> scheme(MediaQueryData media, AccessSettings settings) async {
      late ColorScheme found;
      await tester.pumpWidget(
        MediaQuery(
          data: applyAccess(media, settings),
          child: MaterialApp(
            theme: ThemeData(),
            home: HighContrastTheme(
              child: Builder(
                builder: (context) {
                  found = Theme.of(context).colorScheme;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      return found;
    }

    expect(
      (await scheme(const MediaQueryData(), const AccessSettings())).onSurfaceVariant,
      isNot(ThemeData().colorScheme.onSurface),
    );
    expect(
      (await scheme(
        const MediaQueryData(),
        const AccessSettings({AccessSetting.highContrast}),
      )).onSurfaceVariant,
      ThemeData().colorScheme.onSurface,
    );
    expect(
      (await scheme(
        const MediaQueryData(highContrast: true),
        const AccessSettings(),
      )).onSurfaceVariant,
      ThemeData().colorScheme.onSurface,
    );
  });

  testWidgets('a measure writes its digits beside the visual amount', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MeasureBar(label: 'Portfolio weight', value: '24 %', fraction: 0.24),
        ),
      ),
    );
    expect(find.text('Portfolio weight'), findsOneWidget);
    expect(find.text('24 %'), findsOneWidget);
    final handle = tester.ensureSemantics();
    await tester.pump();
    expect(find.bySemanticsLabel('Portfolio weight, 24 %'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a non-finite measure draws as empty rather than throwing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MeasureBar(label: 'Progress', value: 'unknown', fraction: double.nan),
        ),
      ),
    );
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scan pieces reveal more only by choice', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Disclosure(title: 'More', toggleKey: 'more', child: Text('Inside')),
              CappedList(
                count: 4,
                cap: 2,
                toggleKey: 'things',
                row: (i) => Text('row $i'),
                showAllLabel: () => 'All',
                showFewerLabel: 'Fewer',
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Inside'), findsNothing);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('more'))),
      matchesSemantics(
        label: 'More',
        isButton: true,
        isFocusable: true,
        hasExpandedState: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    expect(find.byKey(const ValueKey('disclosure-more')), findsOneWidget);
    expect(find.byKey(const ValueKey('more-closed')), findsOneWidget);
    expect(find.byKey(const ValueKey('capped-list-things')), findsOneWidget);
    expect(find.text('row 0'), findsOneWidget);
    expect(find.text('row 2'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('more')));
    await tester.pump();
    expect(find.byKey(const ValueKey('more-open')), findsOneWidget);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('more'))),
      matchesSemantics(
        label: 'More',
        isButton: true,
        isFocusable: true,
        hasExpandedState: true,
        isExpanded: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    expect(find.text('Inside'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('things')));
    await tester.pump();
    expect(find.text('row 2'), findsOneWidget);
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
