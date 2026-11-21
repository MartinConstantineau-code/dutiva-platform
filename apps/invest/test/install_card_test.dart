// The web app's install offer on Your plan (ADR-0008): shown only in a
// browser that can install and isn't already the installed app, in both
// languages and both themes.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_invest/plan_screen.dart';
import 'package:dutiva_invest/strings.dart';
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

Future<void> pumpCard(
  WidgetTester tester,
  InstallOffer offer, {
  String lang = 'en',
  bool dark = false,
}) => tester.pumpWidget(
  MaterialApp(
    theme: dark
        ? dutivaTheme(DutivaTokens.dark, Brightness.dark)
        : dutivaTheme(DutivaTokens.light, Brightness.light),
    locale: Locale(lang),
    supportedLocales: const [Locale('en'), Locale('fr')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(body: InstallCard(offer: offer)),
  ),
);

void main() {
  testWidgets('a browser that can install: the card, then gone once installed', (tester) async {
    final offer = _Offer();
    await pumpCard(tester, offer);
    expect(find.text(S.installTitle.en), findsOneWidget);
    expect(find.text(S.installHint.en), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('plan-install-button')));
    await tester.pumpAndSettle();
    expect(offer.asked, 1);
    expect(find.byKey(const ValueKey('plan-install')), findsNothing);
  });

  testWidgets('in French, dark', (tester) async {
    await pumpCard(tester, _Offer(), lang: 'fr', dark: true);
    expect(find.text(S.installTitle.fr), findsOneWidget);
    expect(find.text(S.installAction.fr), findsOneWidget);
  });

  testWidgets('installed, or a device: nothing', (tester) async {
    await pumpCard(tester, _Offer(isInstalled: true));
    expect(find.byKey(const ValueKey('plan-install')), findsNothing);
    await pumpCard(tester, InstallOffer());
    expect(find.byKey(const ValueKey('plan-install')), findsNothing);
  });

  testWidgets('iPhone with no install prompt: how to add it from Share', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pumpCard(tester, _Offer(canPrompt: false));
    expect(find.text(S.installIos.en), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-install-button')), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });
}
