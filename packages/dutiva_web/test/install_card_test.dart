// The install card every app shows in its settings (ADR-0008): the
// browser's prompt where it has one, then gone once installed; on iPhone
// or iPad how to add it from Share; on Android how to install from
// Chrome's menu (the case of a page another app opened in its own browser
// tab, which can't install); nothing on a computer without a prompt, once
// installed, or on a device. Both languages.

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_web/install_card.dart';
import 'package:dutiva_web/install_offer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Offer extends InstallOffer {
  _Offer({this.isInstalled = false, this.canPrompt = true});
  bool isInstalled;
  bool canPrompt;
  int asked = 0;

  @override
  bool get installed => isInstalled;

  @override
  bool get available => canPrompt;

  @override
  Future<bool> prompt() async {
    asked++;
    isInstalled = true;
    canPrompt = false;
    notifyListeners();
    return true;
  }
}

const _app = Msg('Dutiva HR', 'Dutiva RH');

Future<void> pumpCard(WidgetTester tester, InstallOffer offer, {String lang = 'en'}) =>
    tester.pumpWidget(
      MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('en'), Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: InstallCard(offer: offer, appName: _app),
        ),
      ),
    );

void main() {
  testWidgets('a browser that can install: the card, then gone once installed', (tester) async {
    final offer = _Offer();
    await pumpCard(tester, offer);
    expect(find.text('Install Dutiva HR'), findsOneWidget);
    expect(find.text(InstallText.hint.en), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('install-button')));
    await tester.pumpAndSettle();
    expect(offer.asked, 1);
    expect(find.byKey(const ValueKey('install')), findsNothing);
  });

  testWidgets('in French, with the app’s French name', (tester) async {
    await pumpCard(tester, _Offer(), lang: 'fr');
    expect(find.text('Installer Dutiva RH'), findsOneWidget);
    expect(find.text(InstallText.action.fr), findsOneWidget);
  });

  testWidgets('installed, or a device: nothing', (tester) async {
    await pumpCard(tester, _Offer(isInstalled: true));
    expect(find.byKey(const ValueKey('install')), findsNothing);
    await pumpCard(tester, InstallOffer());
    expect(find.byKey(const ValueKey('install')), findsNothing);
  });

  testWidgets('iPhone with no install prompt: how to add it from Share', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pumpCard(tester, _Offer(canPrompt: false));
    expect(find.text(InstallText.ios.en), findsOneWidget);
    expect(find.byKey(const ValueKey('install-button')), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Android with no install prompt: from Chrome’s menu, opened in Chrome first', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pumpCard(tester, _Offer(canPrompt: false), lang: 'fr');
    expect(find.text(InstallText.android.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('install-button')), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a computer with no install prompt: nothing', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await pumpCard(tester, _Offer(canPrompt: false));
    expect(find.byKey(const ValueKey('install')), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });
}
