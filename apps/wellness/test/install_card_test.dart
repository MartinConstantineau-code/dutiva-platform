// The web app's install offer in You (ADR-0008), the card every app shares
// (dutiva_web's own tests cover it whole): shown only in a browser that can
// install or say how and isn't already the installed app, in both
// languages.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_web/install_card.dart';
import 'package:dutiva_web/install_offer.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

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

Future<void> pumpCard(WidgetTester tester, InstallOffer offer, {String lang = 'en'}) =>
    tester.pumpWidget(
      MaterialApp(
        theme: wellnessTheme(WellnessTokens.light, Brightness.light),
        locale: Locale(lang),
        supportedLocales: const [Locale('en'), Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: InstallCard(
            offer: offer,
            appName: WellnessCommon.appName,
            cardKey: const ValueKey('you-install'),
            buttonKey: const ValueKey('you-install-button'),
          ),
        ),
      ),
    );

void main() {
  testWidgets('a browser that can install: the card, then gone once installed', (tester) async {
    final offer = _Offer();
    await pumpCard(tester, offer);
    expect(find.text('Install ${WellnessCommon.appName.en}'), findsOneWidget);
    expect(find.text(InstallText.hint.en), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('you-install-button')));
    await tester.pumpAndSettle();
    expect(offer.asked, 1);
    expect(find.byKey(const ValueKey('you-install')), findsNothing);
  });

  testWidgets('in French too', (tester) async {
    await pumpCard(tester, _Offer(), lang: 'fr');
    expect(find.text('Installer ${WellnessCommon.appName.fr}'), findsOneWidget);
    expect(find.text(InstallText.action.fr), findsOneWidget);
  });

  testWidgets('installed, or a device: nothing', (tester) async {
    await pumpCard(tester, _Offer(isInstalled: true));
    expect(find.byKey(const ValueKey('you-install')), findsNothing);
    await pumpCard(tester, InstallOffer());
    expect(find.byKey(const ValueKey('you-install')), findsNothing);
  });

  testWidgets('iPhone with no install prompt: how to add it from Share', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pumpCard(tester, _Offer(canPrompt: false));
    expect(find.text(InstallText.ios.en), findsOneWidget);
    expect(find.byKey(const ValueKey('you-install-button')), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });
}
