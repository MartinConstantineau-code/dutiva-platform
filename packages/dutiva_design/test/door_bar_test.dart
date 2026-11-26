import 'package:dutiva_design/door_bar.dart';
import 'package:dutiva_design/hr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Size size, {required void Function(String) did, bool site = true}) => MaterialApp(
    theme: hrTheme(Brightness.light),
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: Scaffold(
        body: DoorBar(
          mark: DoorMark.ops,
          name: 'Dutiva Ops',
          languageLabel: 'Français',
          languageTooltip: 'Lire en français',
          onLanguage: () => did('language'),
          themeTooltip: 'Light or dark',
          themeIcon: const Icon(Icons.circle, size: 15),
          onTheme: () => did('theme'),
          siteTooltip: site ? 'Back to dutiva.ca' : null,
          onSite: site ? () => did('site') : null,
        ),
      ),
    ),
  );

  testWidgets('every door carries the mark, the name and both switches', (tester) async {
    final done = <String>[];
    await tester.pumpWidget(app(const Size(1280, 800), did: done.add));
    expect(find.text('Dutiva Ops'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('door-theme')));
    await tester.tap(find.byKey(const ValueKey('door-language')));
    await tester.tap(find.byKey(const ValueKey('door-site')));
    expect(done, ['theme', 'language', 'site']);
  });

  testWidgets('on a phone the name gives way to the mark; off the web, no way out', (
    tester,
  ) async {
    await tester.pumpWidget(app(const Size(390, 844), did: (_) {}, site: false));
    expect(find.text('Dutiva Ops'), findsNothing);
    expect(find.byKey(const ValueKey('door-site')), findsNothing);
    expect(find.bySemanticsLabel('Dutiva Ops'), findsOneWidget);
    expect(find.text('Français'), findsOneWidget);
  });

  for (final m in DoorMark.values) {
    test('${m.name} has its mark', () {
      expect(m.asset, 'packages/dutiva_design/marks/${m.name}.png');
    });
  }
}
