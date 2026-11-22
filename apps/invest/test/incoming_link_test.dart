// The sign-in email's link opening the app on a phone or tablet (App
// Links, Universal Links): the whole address goes to the core, at start or
// while the app runs; a refused link lands on the sign-in screen saying so.
// Phone and laptop, English and French, light and dark.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_invest/book.dart';
import 'package:dutiva_invest/home_shell.dart';
import 'package:dutiva_invest/incoming_links.dart';
import 'package:dutiva_invest/main.dart';
import 'package:dutiva_invest/settings.dart';
import 'package:dutiva_invest/sign_in.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, phone;
import 'fake_core.dart';

const _session =
    'https://invest.dutiva.ca/app#access_token=fake&refresh_token=fake&token_type=bearer';
const _expired =
    'https://invest.dutiva.ca/app#error=access_denied&error_code=otp_expired'
    '&error_description=Email+link+is+invalid+or+has+expired';

Future<StreamController<String>> pumpWithLinks(
  WidgetTester tester, {
  required FakeCore core,
  Size size = phone,
  String language = 'en',
  ThemeMode theme = ThemeMode.light,
  String? opensWith,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // Held until the app listens, as the system holds the link that
  // launched the app until it asks.
  final links = StreamController<String>();
  addTearDown(links.close);
  if (opensWith != null) links.add(opensWith);
  final book = Book(core);
  await book.load();
  final prefs = Prefs(themeMode: theme, language: language, write: (_, _) async {});
  await tester.pumpWidget(InvestApp(boot: Future.value(book), prefs: prefs, links: links.stream));
  await tester.pumpAndSettle();
  return links;
}

void main() {
  test('only the web app address with a session or a refusal is a sign-in link', () {
    expect(isSignInLink(_session), isTrue);
    expect(isSignInLink(_expired), isTrue);
    expect(isSignInLink('https://invest.dutiva.ca/app/#access_token=x'), isTrue);
    expect(isSignInLink('https://invest.dutiva.ca/app'), isFalse);
    expect(isSignInLink('https://invest.dutiva.ca/application#access_token=x'), isFalse);
    expect(isSignInLink('https://invest.dutiva.ca/#access_token=x'), isFalse);
    expect(isSignInLink('https://evil.example/app#access_token=x'), isFalse);
    expect(isSignInLink('http://invest.dutiva.ca/app#access_token=x'), isFalse);
  });

  testWidgets('a link with a session signs in and opens the app', (tester) async {
    final core = FakeCore()..email = null;
    final links = await pumpWithLinks(tester, core: core);
    expect(find.byType(SignInScreen), findsOneWidget);

    links.add(_session);
    await tester.pumpAndSettle();
    expect(core.linksAccepted, [_session]);
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('the app launched by a link signs in from it', (tester) async {
    final core = FakeCore()..email = null;
    await pumpWithLinks(tester, core: core, opensWith: _session);
    expect(core.linksAccepted, [_session]);
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('the app launched by a refused link opens on sign-in saying so', (tester) async {
    final core = FakeCore()
      ..email = null
      ..acceptFailure = const Failure(kind: FailureKind.rejected, code: 'bad_link');
    await pumpWithLinks(tester, core: core, opensWith: _session);
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.text(S.badLink.en), findsOneWidget);
  });

  testWidgets('a link that ran out says so on the sign-in screen', (tester) async {
    final core = FakeCore()
      ..email = null
      ..acceptFailure = const Failure(kind: FailureKind.rejected, code: 'link_expired');
    final links = await pumpWithLinks(tester, core: core);
    links.add(_expired);
    await tester.pumpAndSettle();
    expect(core.linksAccepted, [_expired]);
    expect(find.text(S.linkExpired.en), findsOneWidget);
    expect(find.text(S.sendLink.en), findsOneWidget);
  });

  testWidgets('a refused token says the link did not work (French, dark, laptop)', (tester) async {
    final core = FakeCore()
      ..email = null
      ..acceptFailure = const Failure(kind: FailureKind.rejected, code: 'bad_link');
    final links = await pumpWithLinks(
      tester,
      core: core,
      language: 'fr',
      theme: ThemeMode.dark,
      size: laptop,
    );
    links.add(_session);
    await tester.pumpAndSettle();
    expect(find.text(S.badLink.fr), findsOneWidget);

    // A new link is sent, which clears the note; when that one is refused
    // too, the screen already showing says so again.
    await tester.enterText(find.byKey(const ValueKey('sign-in-email')), 'm@example.ca');
    await tester.tap(find.text(S.sendLink.fr));
    await tester.pumpAndSettle();
    expect(find.text(S.badLink.fr), findsNothing);
    links.add(_session);
    await tester.pumpAndSettle();
    expect(core.linksAccepted, [_session, _session]);
    expect(find.text(S.badLink.fr), findsOneWidget);
  });

  testWidgets('a link that ran out says so (French, light, phone)', (tester) async {
    final core = FakeCore()
      ..email = null
      ..acceptFailure = const Failure(kind: FailureKind.rejected, code: 'link_expired');
    final links = await pumpWithLinks(tester, core: core, language: 'fr');
    links.add(_expired);
    await tester.pumpAndSettle();
    expect(find.text(S.linkExpired.fr), findsOneWidget);
  });

  testWidgets('a session link signs in (English, dark, laptop)', (tester) async {
    final core = FakeCore()..email = null;
    final links = await pumpWithLinks(tester, core: core, theme: ThemeMode.dark, size: laptop);
    links.add(_session);
    await tester.pumpAndSettle();
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('an address without a session never reaches the core', (tester) async {
    final core = FakeCore()..email = null;
    final links = await pumpWithLinks(tester, core: core);
    links.add('https://invest.dutiva.ca/app');
    await tester.pumpAndSettle();
    expect(core.linksAccepted, isEmpty);
    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('a signed-in app leaves a link alone', (tester) async {
    final core = FakeCore();
    final links = await pumpWithLinks(tester, core: core);
    links.add(_session);
    await tester.pumpAndSettle();
    expect(core.linksAccepted, isEmpty);
    expect(find.byType(HomeShell), findsOneWidget);
  });
}
