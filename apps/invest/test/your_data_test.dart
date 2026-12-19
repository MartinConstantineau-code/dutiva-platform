// Your data (phase 6): a copy of everything handed over as a file, and
// erasing the account after the platform's question, then sign-in again.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_files/dutiva_files.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_invest/book.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_invest/your_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show openYou, pumpApp;
import 'fake_core.dart';

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the copy is handed over as a dated JSON file', (tester) async {
    final book = Book(FakeCore());
    await book.load();
    final saved = <(String, String)>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: dutivaTheme(DutivaTokens.light, Brightness.light),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: YourData(book: book, save: (json, name, _) async => saved.add((json, name))),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('export')));
    await tester.pumpAndSettle();
    expect(saved.single.$1, contains('invest_orders'));
    expect(saved.single.$2, matches(RegExp(r'^dutiva-invest-export-\d{4}-\d{2}-\d{2}\.json$')));
  });

  testWidgets('a copy that cannot be saved is said instead of thrown away silently', (
    tester,
  ) async {
    final book = Book(FakeCore());
    await book.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: dutivaTheme(DutivaTokens.light, Brightness.light),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: YourData(book: book, save: (_, _, _) async => throw const OwnerOnlyFileFailure()),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('export')));
    await tester.pumpAndSettle();
    expect(find.text(S.exportFailed.en), findsOneWidget);
  });

  testWidgets('incomplete erasure signs out and says the server is finishing', (tester) async {
    final core = FakeCore()..deleteIncomplete = true;
    await pumpApp(tester, core: core);
    await openYou(tester);
    await tap(tester, find.byKey(const ValueKey('erase')));
    await tester.tap(find.text(S.eraseConfirm.en));
    await tester.pumpAndSettle();
    expect(core.erased, isTrue);
    expect(find.byKey(const ValueKey('erase')), findsNothing);
    expect(find.text(ErasureText.serverFinishing.en), findsOneWidget);
  });

  testWidgets('erasing asks first, then the app returns to sign-in (French)', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, language: 'fr');
    await openYou(tester, french: true);
    await tap(tester, find.byKey(const ValueKey('erase')));
    expect(find.text(S.eraseBody.fr), findsOneWidget);
    await tester.tap(find.text(S.eraseConfirm.fr));
    await tester.pumpAndSettle();
    expect(core.erased, isTrue);
    expect(find.byKey(const ValueKey('erase')), findsNothing);
  });
}
