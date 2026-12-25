import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_web/web_vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => webVaultSaveFailed.value = false);

  testWidgets('a failed browser vault write is explained until a save succeeds', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: dutivaTheme(DutivaTokens.light, Brightness.light),
        home: const VaultSaveWarning(child: Text('app')),
      ),
    );
    expect(find.text('app'), findsOneWidget);
    expect(find.textContaining('couldn’t save the latest copy'), findsNothing);

    webVaultSaveFailed.value = true;
    await tester.pump();
    expect(find.text('app'), findsOneWidget);
    expect(find.textContaining('couldn’t save the latest copy'), findsOneWidget);
    expect(find.textContaining('export or copy anything you can’t lose'), findsOneWidget);

    webVaultSaveFailed.value = false;
    await tester.pump();
    expect(find.textContaining('couldn’t save the latest copy'), findsNothing);
  });

  testWidgets('the warning is French in French and readable in the dark theme', (tester) async {
    webVaultSaveFailed.value = true;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr', 'CA'),
        supportedLocales: const [Locale('en'), Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: dutivaTheme(DutivaTokens.dark, Brightness.dark),
        home: const VaultSaveWarning(child: Text('app')),
      ),
    );
    expect(find.textContaining('n’a pas pu enregistrer la dernière copie'), findsOneWidget);
    expect(
      find.textContaining('exportez ou copiez ce que vous ne pouvez pas perdre'),
      findsOneWidget,
    );
  });
}
