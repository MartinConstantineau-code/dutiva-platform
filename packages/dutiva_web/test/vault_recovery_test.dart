import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_web/web_vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('browser vault recovery asks before erasing the unreadable copy', (tester) async {
    final resets = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: dutivaTheme(DutivaTokens.light, Brightness.light),
        home: Scaffold(
          body: VaultRecoveryButton(
            vaultName: 'test-product',
            reset: (name) async => resets.add(name),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('start-fresh')));
    await tester.pumpAndSettle();
    expect(find.textContaining('erases only this browser’s encrypted copy'), findsOneWidget);
    expect(resets, isEmpty);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(resets, isEmpty);

    await tester.tap(find.byKey(const ValueKey('start-fresh')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start fresh on this browser').last);
    await tester.pumpAndSettle();
    expect(resets, ['test-product']);
  });

  testWidgets('browser vault recovery is French in French', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr', 'CA'),
        supportedLocales: const [Locale('en'), Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: dutivaTheme(DutivaTokens.light, Brightness.light),
        home: Scaffold(
          body: VaultRecoveryButton(vaultName: 'test-product', reset: (_) async {}),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('start-fresh')));
    await tester.pumpAndSettle();
    expect(find.textContaining('copie chiffrée de ce navigateur'), findsOneWidget);
    expect(find.text('Annuler'), findsOneWidget);
  });
}
