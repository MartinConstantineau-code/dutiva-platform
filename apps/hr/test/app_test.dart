import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTabBar;
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_hr/app.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const phone = Size(390, 844);
const laptop = Size(1280, 800);

Future<FakeCore> pumpApp(
  WidgetTester tester, {
  Size size = phone,
  bool french = false,
  ThemeMode theme = ThemeMode.light,
  Prefs? prefs,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final core = FakeCore();
  await tester.pumpWidget(
    HrApp(
      core: core,
      prefs: prefs ?? Prefs(locale: french ? supportedLocales.last : null, themeMode: theme),
    ),
  );
  await tester.pumpAndSettle();
  return core;
}

String en(Msg m) => m.en;
String fr(Msg m) => m.fr;

Future<void> openTab(WidgetTester tester, Msg tab, {bool french = false}) async {
  await tester.tap(find.text(french ? tab.fr : tab.en).last);
  await tester.pumpAndSettle();
}

/// Scrolls the page until [finder] is built and on screen.
Future<void> reach(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 300, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  final field = find.byKey(ValueKey(key));
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pump();
}

Future<void> press(WidgetTester tester, String key) async {
  final button = find.byKey(ValueKey(key));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  group('the shell', () {
    testWidgets('a phone has the bottom bar with the five destinations', (tester) async {
      await pumpApp(tester);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      for (final tab in [
        HrCommon.home,
        HrCommon.advisor,
        HrCommon.people,
        HrCommon.cases,
        HrCommon.allAreas,
      ]) {
        expect(find.text(tab.en), findsWidgets);
      }
      // Home starts empty on purpose: no sample person or number.
      expect(find.text(HrCommon.homeEmpty.en), findsOneWidget);
    });

    testWidgets('a laptop window has the rail, in French and dark', (tester) async {
      await pumpApp(tester, size: laptop, french: true, theme: ThemeMode.dark);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text(HrCommon.homeTitle.fr), findsOneWidget);
      final context = tester.element(find.text(HrCommon.homeTitle.fr));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(DutivaTokens.of(context), DutivaTokens.dark);
      // Titles in Lora, HR's one face of its own.
      final title = tester.widget<Text>(find.text(HrCommon.homeTitle.fr));
      expect(
        title.style?.fontFamily ?? Theme.of(context).textTheme.headlineSmall?.fontFamily,
        hrDisplayFamily,
      );
    });

    testWidgets('iOS gets the Cupertino tab bar', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await pumpApp(tester);
        expect(find.byType(CupertinoTabBar), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('People and Cases start empty', (tester) async {
      await pumpApp(tester);
      await openTab(tester, HrCommon.people);
      expect(find.text(HrCommon.peopleEmpty.en), findsOneWidget);
      await openTab(tester, HrCommon.cases);
      expect(find.text(HrCommon.casesEmpty.en), findsOneWidget);
    });
  });

  group('the statutory estimates', () {
    testWidgets('Ontario termination pay is the core\'s figure, in CA dollars', (tester) async {
      final core = await pumpApp(tester);
      await openTab(tester, HrCommon.advisor);
      await type(tester, 'salary', '62400');
      await type(tester, 'years', '6');
      await press(tester, 'estimate-notice');
      expect(core.asked.last, 'notice ON 72 62400');
      expect(find.byKey(const ValueKey('notice-result')), findsOneWidget);
      expect(find.text('6 weeks of notice'), findsOneWidget);
      expect(find.text('CA\$7,200.00, the statutory minimum'), findsOneWidget);
      expect(find.text(HrEstimates.verify.en), findsWidgets);
    });

    testWidgets('in French, amounts take the French form and one week is singular', (tester) async {
      await pumpApp(tester, french: true, theme: ThemeMode.dark);
      await openTab(tester, HrCommon.advisor, french: true);
      await type(tester, 'salary', '62400');
      await type(tester, 'months', '6');
      await press(tester, 'estimate-notice');
      expect(find.text('1 semaine de préavis'), findsOneWidget);
      final pay = formatMoney('1200.00', 'CAD', french: true);
      expect(find.text('$pay, le minimum prévu par la loi'), findsOneWidget);
    });

    testWidgets('Québec gets its statute and a hedge, never a figure', (tester) async {
      await pumpApp(tester);
      await openTab(tester, HrCommon.advisor);
      await tester.tap(find.text(HrEstimates.quebec.en).first);
      await tester.pumpAndSettle();
      await type(tester, 'salary', '62400');
      await type(tester, 'years', '6');
      await press(tester, 'estimate-notice');
      expect(find.byKey(const ValueKey('not-encoded')), findsOneWidget);
      expect(find.text(HrEstimates.qcNoticeStatute.en), findsOneWidget);
      expect(find.text(HrEstimates.notEncoded.en), findsOneWidget);
      expect(find.textContaining('CA\$'), findsNothing);
    });

    testWidgets('a salary that is not an amount says so under the field', (tester) async {
      await pumpApp(tester);
      await openTab(tester, HrCommon.advisor);
      await press(tester, 'estimate-notice');
      expect(find.text(HrEstimates.invalid.en), findsOneWidget);
      expect(find.byKey(const ValueKey('notice-result')), findsNothing);
    });

    testWidgets('Ontario overtime: hours over 44 at one and a half', (tester) async {
      final core = await pumpApp(tester, size: laptop);
      await openTab(tester, HrCommon.advisor);
      await type(tester, 'rate', '22');
      await type(tester, 'hours', '50');
      await press(tester, 'estimate-overtime');
      expect(core.asked.last, 'overtime ON 50 22');
      expect(find.text('6 overtime hours at CA\$33.00'), findsOneWidget);
      expect(find.text('CA\$198.00 overtime pay for the week'), findsOneWidget);
    });
  });

  group('all areas', () {
    testWidgets('an area not in the app yet says where it is', (tester) async {
      await pumpApp(tester);
      await openTab(tester, HrCommon.allAreas);
      await tester.tap(find.text(HrCommon.policies.en));
      await tester.pumpAndSettle();
      expect(find.text(HrCommon.notHereYet.en), findsOneWidget);
      // Back returns within the tab; the bar stays.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(HrCommon.groupLaw.en), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('language and theme switch at once', (tester) async {
      final prefs = Prefs();
      await pumpApp(tester, prefs: prefs);
      await openTab(tester, HrCommon.allAreas);
      final french = find.text('Français');
      await reach(tester, french);
      await tester.tap(french);
      await tester.pumpAndSettle();
      expect(prefs.locale?.languageCode, 'fr');
      expect(find.text(HrCommon.allAreas.fr), findsWidgets);
      final dark = find.text(HrCommon.themeDark.fr);
      await reach(tester, dark);
      await tester.tap(dark);
      await tester.pumpAndSettle();
      expect(prefs.themeMode, ThemeMode.dark);
    });

    testWidgets('the crisis line is there, in its fixed words', (tester) async {
      await pumpApp(tester);
      await openTab(tester, HrCommon.allAreas);
      final call = find.byKey(const ValueKey('call-988'));
      await reach(tester, call);
      expect(call, findsOneWidget);
      expect(find.text(HrCommon.crisisLine.en), findsOneWidget);
      expect(find.text(HrCommon.notScreening.en), findsOneWidget);
    });
  });
}
