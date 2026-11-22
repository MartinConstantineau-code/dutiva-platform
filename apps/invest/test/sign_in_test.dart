// Sign-in by emailed link: no code to type. The email goes out, the
// screen says to check it, a new link can be sent, and a link that was
// used or ran out says so. Phone and laptop, English and French, light
// and dark.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_invest/book.dart';
import 'package:dutiva_invest/main.dart';
import 'package:dutiva_invest/settings.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, phone;
import 'fake_core.dart';

Future<void> pumpSignIn(
  WidgetTester tester, {
  required FakeCore core,
  Failure? linkFailure,
  Size size = phone,
  String language = 'en',
  ThemeMode theme = ThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final book = Book(core);
  await book.load();
  book.linkFailure = linkFailure;
  final prefs = Prefs(themeMode: theme, language: language, write: (_, _) async {});
  await tester.pumpWidget(InvestApp(boot: Future.value(book), prefs: prefs));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the email gets a link, and a new one can follow', (tester) async {
    final core = FakeCore()..email = null;
    await pumpSignIn(tester, core: core);
    expect(find.text(S.signInBody.en), findsOneWidget);
    expect(find.text(S.sendLink.en), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('sign-in-email')), ' m@example.ca ');
    await tester.tap(find.text(S.sendLink.en));
    await tester.pumpAndSettle();
    expect(core.linksSent, ['m@example.ca']);
    expect(find.text(S.checkEmail.en), findsOneWidget);
    expect(find.text(S.linkSent.en.replaceAll('{email}', 'm@example.ca')), findsOneWidget);
    // No code field anywhere: the link is the only way in.
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text(S.resendLink.en));
    await tester.pumpAndSettle();
    expect(core.linksSent, ['m@example.ca', 'm@example.ca']);
    expect(find.text(S.linkResent.en), findsOneWidget);

    await tester.tap(find.text(S.otherEmail.en));
    await tester.pumpAndSettle();
    expect(find.text(S.sendLink.en), findsOneWidget);
  });

  testWidgets('too many links in an hour says so (French, dark, laptop)', (tester) async {
    final core = FakeCore()
      ..email = null
      ..requestFailure = const Failure(kind: FailureKind.rejected, code: 'rate_limited');
    await pumpSignIn(tester, core: core, language: 'fr', theme: ThemeMode.dark, size: laptop);
    await tester.enterText(find.byKey(const ValueKey('sign-in-email')), 'm@example.ca');
    await tester.tap(find.text(S.sendLink.fr));
    await tester.pumpAndSettle();
    expect(find.text(S.linkRateLimited.fr), findsOneWidget);
    expect(find.text(S.checkEmail.fr), findsNothing);
  });

  testWidgets('a link that was used or ran out opens the screen saying so', (tester) async {
    final core = FakeCore()..email = null;
    await pumpSignIn(
      tester,
      core: core,
      linkFailure: const Failure(kind: FailureKind.rejected, code: 'link_expired'),
    );
    expect(find.text(S.linkExpired.en), findsOneWidget);
    expect(find.text(S.sendLink.en), findsOneWidget);
  });

  testWidgets('a link that did not work says so in French', (tester) async {
    final core = FakeCore()..email = null;
    await pumpSignIn(
      tester,
      core: core,
      language: 'fr',
      linkFailure: const Failure(kind: FailureKind.signedOut, code: ''),
    );
    expect(find.text(S.badLink.fr), findsOneWidget);
  });
}
