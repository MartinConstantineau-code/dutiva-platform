// Mira & your data (ADR-0012): where Mira thinks (Dutiva's cloud, or a
// model on the member's own computer) and where the words are kept
// (synced, this device only, or a server of the member's own), over the
// fake core. The guided path finds a model, tries it and uses it; the
// technical fields wait under Advanced and refuse a public address; the
// choices that lose something ask first; a connect link fills the own
// server's fields, in the sheet and as the app's own address; Mira says
// when her mind is the member's own and leaves photos out. Phone and
// laptop, English and French, light and dark.

import 'dart:math' as math;

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_wellness/local_model_setup.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/mira_data_screen.dart';
import 'package:dutiva_wellness/own_server.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

const phone = Size(400, 932);
const laptop = Size(1280, 800);

DateTime morning() => DateTime(2026, 11, 10, 9);

Future<(Vault, Prefs)> pumpApp(
  WidgetTester tester, {
  FakeCore? core,
  Size size = phone,
  ThemeMode theme = ThemeMode.light,
  String language = 'en',
  OwnServer? own,
  Uri? address,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = Prefs(themeMode: theme, language: language, ownServer: own, write: (_, _) async {});
  final vault = Vault(core ?? FakeCore(), now: morning);
  await vault.load();
  await tester.pumpWidget(
    WellnessApp(boot: Future.value(vault), prefs: prefs, now: morning, address: address),
  );
  await tester.pumpAndSettle();
  return (vault, prefs);
}

Future<void> goTo(WidgetTester tester, Msg place, {bool french = false}) async {
  if (identical(place, WellnessCommon.you)) {
    final you = find.byKey(const ValueKey('home-you'));
    if (you.evaluate().isEmpty) {
      await tester.scrollUntilVisible(you, -400, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(you);
    await tester.pumpAndSettle();
    await tester.tap(you);
    await tester.pumpAndSettle();
    return;
  }
  await tester.tap(find.text(french ? place.fr : place.en).last);
  await tester.pumpAndSettle();
}

/// You, then its "Mira & your data" row.
Future<void> openMindScreen(WidgetTester tester, {bool french = false}) async {
  await goTo(tester, S.placeHome, french: french);
  await goTo(tester, S.placeHome, french: french);
  await goTo(tester, WellnessCommon.you, french: french);
  final row = find.byKey(const ValueKey('you-mira-data'));
  await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(find.byType(MiraDataScreen), findsOneWidget);
}

/// Brings [finder] into view inside the screen of type [screen].
Future<void> reveal(WidgetTester tester, Finder finder, {Type screen = MiraDataScreen}) async {
  final list = find.descendant(of: find.byType(screen), matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(finder, 200, scrollable: list);
  await tester.pumpAndSettle();
}

/// Taps a choice card on its title (its middle may hold a button).
Future<void> choose(WidgetTester tester, String key, Msg title, {bool french = false}) async {
  final card = find.byKey(ValueKey(key));
  await reveal(tester, card);
  await tester.tap(find.descendant(of: card, matching: find.text(french ? title.fr : title.en)));
  await tester.pumpAndSettle();
}

String m(Msg msg, bool french) => french ? msg.fr : msg.en;

/// Mira, opened from Listeners as the app's own tests do.
Future<void> openMira(WidgetTester tester, {bool french = false}) async {
  await goTo(tester, S.placeTalk, french: french);
  await tester.tap(find.byKey(const ValueKey('talk-mira')));
  await tester.pumpAndSettle();
}

/// WCAG's contrast ratio.
double contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final (x, y) = (lum(a), lum(b));
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  group('the guided path', () {
    for (final (size, french, theme) in [
      (phone, false, ThemeMode.light),
      (phone, true, ThemeMode.dark),
      (laptop, false, ThemeMode.dark),
      (laptop, true, ThemeMode.light),
    ]) {
      final where = '${size == phone ? 'phone' : 'laptop'}, ${french ? 'FR' : 'EN'}, ${theme.name}';
      testWidgets('Find it for me finds Ollama; choosing a model and using it switches ($where)', (
        tester,
      ) async {
        final core = FakeCore();
        final (vault, _) = await pumpApp(
          tester,
          core: core,
          size: size,
          theme: theme,
          language: french ? 'fr' : 'en',
        );
        await openMindScreen(tester, french: french);
        expect(find.text(m(WellnessMind.thinksTitle, french)), findsOneWidget);
        expect(find.text(m(WellnessMind.cloudTitle, french)), findsOneWidget);
        // The cloud is on; nothing technical shows here.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('mind-cloud')),
            matching: find.text(m(WellnessMind.chipOn, french)),
          ),
          findsOneWidget,
        );
        expect(find.byType(TextField), findsNothing);

        await choose(tester, 'mind-local', WellnessMind.localTitle, french: french);
        expect(find.byType(LocalModelSetupScreen), findsOneWidget);
        // Advanced starts folded: its fields aren't shown.
        expect(find.byKey(const ValueKey('local-address')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('local-find')));
        await tester.pumpAndSettle();
        expect(find.text(m(WellnessMind.foundOllama, french)), findsOneWidget);
        expect(core.probed.first, 'http://localhost:11434');
        await reveal(
          tester,
          find.byKey(const ValueKey('local-model-llama3.2:3b')),
          screen: LocalModelSetupScreen,
        );
        expect(find.byKey(const ValueKey('local-model-llama3.2:3b')), findsOneWidget);

        await reveal(
          tester,
          find.byKey(const ValueKey('local-model-mistral:7b')),
          screen: LocalModelSetupScreen,
        );
        await tester.tap(find.byKey(const ValueKey('local-model-mistral:7b')));
        await tester.pumpAndSettle();
        await reveal(
          tester,
          find.byKey(const ValueKey('local-try')),
          screen: LocalModelSetupScreen,
        );
        // Nothing to use until a model is tried.
        expect(
          tester.widget<FilledButton>(find.byKey(const ValueKey('local-use'))).onPressed,
          isNull,
        );
        await tester.tap(find.byKey(const ValueKey('local-try')));
        await tester.pumpAndSettle();
        expect(core.keptModel?.model, 'mistral:7b');
        expect(core.keptModel?.url, 'http://localhost:11434');
        expect(find.text(m(WellnessMind.tried, french)), findsOneWidget);
        expect(core.brain, 'dutiva'); // trying never switches

        await tester.tap(find.byKey(const ValueKey('local-use')));
        await tester.pumpAndSettle();
        expect(core.brain, 'local');
        expect(vault.mira.local, isTrue);
        expect(vault.mira.localModelName, 'mistral:7b');
        expect(find.byType(LocalModelSetupScreen), findsNothing);
        expect(find.text(m(WellnessMind.switchedLocal, french)), findsOneWidget);
        await reveal(tester, find.byKey(const ValueKey('mind-local-card')));
        expect(find.text(french ? 'Modèle : mistral:7b' : 'Model: mistral:7b'), findsOneWidget);

        // And back to the cloud.
        await reveal(tester, find.byKey(const ValueKey('mind-switch-back')));
        await tester.tap(find.byKey(const ValueKey('mind-switch-back')));
        await tester.pumpAndSettle();
        expect(core.brain, 'dutiva');
        expect(vault.mira.local, isFalse);
        expect(find.byKey(const ValueKey('mind-local-card')), findsNothing);
      });
    }

    testWidgets('nothing found says so kindly, with tips', (tester) async {
      final core = FakeCore()..probeOffline = true;
      await pumpApp(tester, core: core);
      await openMindScreen(tester);
      await choose(tester, 'mind-local', WellnessMind.localTitle);
      await tester.tap(find.byKey(const ValueKey('local-find')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessMind.nothingFound.en), findsOneWidget);
      expect(find.text(WellnessMind.tipOpen.en), findsOneWidget);
      expect(core.probed, core.localModelSuggestions());
    });

    testWidgets('a server that wants a token says where to add it', (tester) async {
      final core = FakeCore()..tokenServers = {'http://localhost:11434'};
      await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
      await openMindScreen(tester, french: true);
      await choose(tester, 'mind-local', WellnessMind.localTitle, french: true);
      await tester.tap(find.byKey(const ValueKey('local-find')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessMind.errNeedsToken.fr), findsOneWidget);
    });
  });

  group('Advanced', () {
    Future<void> openAdvanced(WidgetTester tester, {bool french = false}) async {
      await choose(tester, 'mind-local', WellnessMind.localTitle, french: french);
      final advanced = find.text(m(WellnessMind.advanced, french));
      await reveal(tester, advanced, screen: LocalModelSetupScreen);
      await tester.tap(advanced);
      await tester.pumpAndSettle();
    }

    for (final (size, french, theme) in [
      (phone, false, ThemeMode.dark),
      (laptop, true, ThemeMode.light),
    ]) {
      testWidgets('a public address is not private (${french ? 'FR' : 'EN'}, ${theme.name})', (
        tester,
      ) async {
        await pumpApp(tester, size: size, theme: theme, language: french ? 'fr' : 'en');
        await openMindScreen(tester, french: french);
        await openAdvanced(tester, french: french);
        final address = find.byKey(const ValueKey('local-address'));
        await reveal(tester, address, screen: LocalModelSetupScreen);
        await tester.enterText(address, 'https://api.example.com');
        await tester.pumpAndSettle();
        expect(find.text(m(WellnessMind.errNotPrivate, french)), findsOneWidget);
        expect(
          tester.widget<OutlinedButton>(find.byKey(const ValueKey('local-look'))).onPressed,
          isNull,
        );

        await tester.enterText(address, 'not an address');
        await tester.pumpAndSettle();
        expect(find.text(m(WellnessMind.errBadAddress, french)), findsOneWidget);

        // A computer at home is fine, and is asked.
        await tester.enterText(address, 'http://192.168.1.20:1234');
        await tester.pumpAndSettle();
        expect(find.text(m(WellnessMind.errNotPrivate, french)), findsNothing);
        expect(find.text(m(WellnessMind.errBadAddress, french)), findsNothing);
        await reveal(
          tester,
          find.byKey(const ValueKey('local-look')),
          screen: LocalModelSetupScreen,
        );
        await tester.tap(find.byKey(const ValueKey('local-look')));
        await tester.pumpAndSettle();
        await reveal(
          tester,
          find.byKey(const ValueKey('local-error')),
          screen: LocalModelSetupScreen,
        );
        expect(find.text(m(WellnessMind.errOffline, french)), findsOneWidget);
      });
    }

    testWidgets('the token is hidden until asked, and the web help shows only on the web', (
      tester,
    ) async {
      await pumpApp(tester);
      await openMindScreen(tester);
      await openAdvanced(tester);
      final token = find.byKey(const ValueKey('local-token'));
      await reveal(tester, token, screen: LocalModelSetupScreen);
      expect(
        tester
            .widget<EditableText>(find.descendant(of: token, matching: find.byType(EditableText)))
            .obscureText,
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('local-token-show')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.descendant(of: token, matching: find.byType(EditableText)))
            .obscureText,
        isFalse,
      );
      expect(find.byKey(const ValueKey('local-web-origins')), findsNothing);
      expect(find.byKey(const ValueKey('local-privacy')), findsOneWidget);
    });
  });

  testWidgets('forgetting the model asks first, and can take the conversations too', (
    tester,
  ) async {
    final core = FakeCore()
      ..keptModel = const LocalModel(
        url: 'http://localhost:11434',
        model: 'llama3.2:3b',
        hasToken: false,
      )
      ..brain = 'local';
    final (vault, _) = await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark);
    await openMindScreen(tester);
    await reveal(tester, find.byKey(const ValueKey('mind-forget')));
    await tester.tap(find.byKey(const ValueKey('mind-forget')));
    await tester.pumpAndSettle();
    expect(find.text(WellnessMind.forgetTitle.en), findsOneWidget);
    expect(core.clearedLocal, 0);

    await tester.tap(find.byKey(const ValueKey('mind-forget-cancel')));
    await tester.pumpAndSettle();
    expect(core.clearedLocal, 0);
    expect(core.brain, 'local');

    await tester.tap(find.byKey(const ValueKey('mind-forget')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mind-forget-all')));
    await tester.pumpAndSettle();
    expect(core.clearedLocal, 1);
    expect(core.forgotLocalTalks, isTrue);
    expect(core.brain, 'dutiva');
    expect(vault.mira.local, isFalse);
    expect(find.text(WellnessMind.forgotten.en), findsOneWidget);
  });

  testWidgets('the cloud says invite only, and the way on, when the server says no', (
    tester,
  ) async {
    final core = FakeCore()..cloudAccess = false;
    await pumpApp(tester, core: core, language: 'fr');
    await openMindScreen(tester, french: true);
    expect(find.text(WellnessMind.chipInviteOnly.fr), findsOneWidget);
    expect(find.text(WellnessMind.cloudNotInvited.fr), findsOneWidget);
  });

  group('where the words are kept', () {
    for (final (size, french, theme) in [
      (phone, true, ThemeMode.light),
      (laptop, false, ThemeMode.dark),
    ]) {
      testWidgets('this device only asks first (${french ? 'FR' : 'EN'}, ${theme.name})', (
        tester,
      ) async {
        final core = FakeCore();
        await pumpApp(tester, core: core, size: size, theme: theme, language: french ? 'fr' : 'en');
        await openMindScreen(tester, french: french);
        await choose(tester, 'kept-device', WellnessMind.deviceTitle, french: french);
        expect(find.text(m(WellnessMind.deviceConfirmTitle, french)), findsOneWidget);
        await tester.tap(find.text(m(WellnessCommon.cancel, french)));
        await tester.pumpAndSettle();
        expect(core.storageSets, isEmpty);

        await choose(tester, 'kept-device', WellnessMind.deviceTitle, french: french);
        await tester.tap(find.text(m(WellnessMind.deviceConfirmYes, french)));
        await tester.pumpAndSettle();
        expect(core.storageSets, ['device']);
        expect(find.text(m(WellnessMind.deviceOn, french)), findsOneWidget);

        // Back to synced, without a question: nothing is lost that way.
        await choose(tester, 'kept-synced', WellnessMind.syncedTitle, french: french);
        expect(core.storageSets, ['device', 'synced']);
      });
    }

    testWidgets('a connect link fills the own server’s fields; Connect keeps it', (tester) async {
      final (_, prefs) = await pumpApp(tester, theme: ThemeMode.dark);
      await openMindScreen(tester);
      await choose(tester, 'kept-own', WellnessMind.ownTitle);
      final link = find.byKey(const ValueKey('server-link'));
      expect(link, findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const ValueKey('server-save'))).onPressed,
        isNull,
      );

      await tester.enterText(link, 'http://db.example.ca/app/?server=http://db.example.ca&key=k1');
      await tester.pumpAndSettle();
      expect(find.text(WellnessMind.connectLinkBad.en), findsOneWidget);

      await tester.enterText(
        link,
        'https://db.example.ca/app/?server=https://db.example.ca/&key=anon-123',
      );
      await tester.pumpAndSettle();
      expect(find.text('Server: db.example.ca'), findsOneWidget);
      await tester.tap(find.text(WellnessMind.advanced.en));
      await tester.pumpAndSettle();
      String field(String key) =>
          tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;
      expect(field('server-url'), 'https://db.example.ca');
      expect(field('server-key'), 'anon-123');

      await tester.tap(find.byKey(const ValueKey('server-save')));
      await tester.pumpAndSettle();
      expect(prefs.ownServer, const OwnServer(url: 'https://db.example.ca', key: 'anon-123'));
      await reveal(tester, find.byKey(const ValueKey('kept-own-back')));
      expect(find.text('Connected to db.example.ca'), findsOneWidget);
    });

    testWidgets('back to Dutiva’s server asks first, then forgets the own server', (tester) async {
      const own = OwnServer(url: 'https://db.example.ca', key: 'k');
      final (_, prefs) = await pumpApp(tester, own: own, size: laptop);
      await openMindScreen(tester);
      await reveal(tester, find.byKey(const ValueKey('kept-own-back')));
      await tester.tap(find.byKey(const ValueKey('kept-own-back')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessMind.ownBackTitle.en), findsOneWidget);
      expect(prefs.ownServer, own);
      await tester.tap(find.text(WellnessMind.ownBack.en).last);
      await tester.pumpAndSettle();
      expect(prefs.ownServer, isNull);
    });
  });

  group('the own server at sign-in and as the address', () {
    testWidgets('sign-in says which server, and offers Dutiva’s', (tester) async {
      final core = FakeCore()..email = null;
      const own = OwnServer(url: 'https://db.example.ca', key: 'k');
      final (_, prefs) = await pumpApp(tester, core: core, own: own, language: 'fr');
      expect(find.text('Connexion à votre propre serveur : db.example.ca'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sign-in-use-dutiva')));
      await tester.pumpAndSettle();
      expect(prefs.ownServer, isNull);
      expect(find.byKey(const ValueKey('sign-in-own-server')), findsNothing);
    });

    testWidgets('no line for Dutiva’s own server', (tester) async {
      await pumpApp(tester, core: FakeCore()..email = null);
      expect(find.byKey(const ValueKey('sign-in-own-server')), findsNothing);
    });

    testWidgets('a connect link as the address is offered, never applied unasked', (tester) async {
      final (_, prefs) = await pumpApp(
        tester,
        address: Uri.parse(
          'https://wellness.dutiva.ca/app/?server=https://db.example.ca&key=anon-1',
        ),
      );
      expect(find.text(WellnessMind.connectTitle.en), findsOneWidget);
      expect(prefs.ownServer, isNull);
      await tester.tap(find.text(WellnessMind.notNow.en));
      await tester.pumpAndSettle();
      expect(prefs.ownServer, isNull);
    });

    testWidgets('saying yes to the address’s link keeps the server', (tester) async {
      final (_, prefs) = await pumpApp(
        tester,
        size: laptop,
        theme: ThemeMode.dark,
        address: Uri.parse('https://wellness.dutiva.ca/app/?server=https://db.example.ca&key=k2'),
      );
      await tester.tap(find.text(WellnessMind.connect.en));
      await tester.pumpAndSettle();
      expect(prefs.ownServer, const OwnServer(url: 'https://db.example.ca', key: 'k2'));
    });

    testWidgets('a link to a server in the clear is refused', (tester) async {
      final (_, prefs) = await pumpApp(
        tester,
        address: Uri.parse('https://wellness.dutiva.ca/app/?server=http://db.example.ca&key=k'),
      );
      expect(find.text(WellnessMind.connectTitle.en), findsNothing);
      expect(find.text(WellnessMind.serverUrlBad.en), findsOneWidget);
      expect(prefs.ownServer, isNull);
    });
  });

  group('Mira on the member’s own model', () {
    FakeCore localCore() => FakeCore()
      ..keptModel = const LocalModel(
        url: 'http://localhost:11434',
        model: 'llama3.2:3b',
        hasToken: false,
      )
      ..brain = 'local';

    for (final (size, french, theme) in [
      (phone, false, ThemeMode.light),
      (laptop, true, ThemeMode.dark),
    ]) {
      testWidgets('says “On your computer” and has no photo button '
          '(${french ? 'FR' : 'EN'}, ${theme.name})', (tester) async {
        final core = localCore();
        await pumpApp(tester, core: core, size: size, theme: theme, language: french ? 'fr' : 'en');
        await openMira(tester, french: french);
        expect(find.byKey(const ValueKey('mira-local-line')), findsOneWidget);
        expect(
          find.text(
            french ? 'Sur votre ordinateur · llama3.2:3b' : 'On your computer · llama3.2:3b',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('mira-attach')), findsNothing);

        await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Long day.');
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(m(WellnessMira.send, french)));
        await tester.pumpAndSettle();
        expect(find.text(core.localReply), findsOneWidget);
        expect(core.localLog, hasLength(2));
      });
    }

    testWidgets('the cloud keeps the photo button and no local line', (tester) async {
      await pumpApp(tester);
      await openMira(tester);
      expect(find.byKey(const ValueKey('mira-local-line')), findsNothing);
      expect(find.byKey(const ValueKey('mira-attach')), findsOneWidget);
    });
  });

  group('the rules under the screen', () {
    test('a connect link names an https server and a key, nothing else', () {
      expect(
        parseConnectLink('https://x.ca/app/?server=https://DB.example.ca/&key=abc'),
        const OwnServer(url: 'https://db.example.ca', key: 'abc'),
      );
      expect(parseConnectLink('https://x.ca/app/?server=http://db.example.ca&key=abc'), isNull);
      expect(parseConnectLink('https://x.ca/app/?server=https://db.example.ca'), isNull);
      expect(parseConnectLink('https://x.ca/app/?server=https://u:p@db.example.ca&key=a'), isNull);
      expect(parseConnectLink('hello'), isNull);
      expect(ownServerAddress('https://db.example.ca:8443/'), 'https://db.example.ca:8443');
      expect(ownServerAddress('ftp://db.example.ca'), isNull);
    });

    test('each server has its own vault, the same one each time', () {
      const a = OwnServer(url: 'https://a.example.ca', key: 'k');
      const b = OwnServer(url: 'https://b.example.ca', key: 'k');
      expect(vaultFileName(null), 'wellness.db');
      expect(webVaultName(null), 'wellness');
      expect(vaultFileName(a), startsWith('wellness-a.example.ca-'));
      expect(vaultFileName(a), isNot(vaultFileName(b)));
      expect(webVaultName(a), isNot(webVaultName(b)));
      expect(webVaultName(a), webVaultName(const OwnServer(url: 'https://a.example.ca', key: 'x')));
      expect(webVaultName(a), matches(RegExp(r'^wellness-[0-9a-f]{8}$')));
    });

    test('the build’s server unless a whole own server is kept', () {
      final d = serverFor(defaultUrl: 'https://d', defaultKey: 'dk');
      expect((d.url, d.key, d.own), ('https://d', 'dk', null));
      final half = serverFor(savedUrl: 'https://o.ca', defaultUrl: 'https://d', defaultKey: 'dk');
      expect(half.own, isNull);
      final own = serverFor(
        savedUrl: 'https://o.ca',
        savedKey: 'ok',
        defaultUrl: 'https://d',
        defaultKey: 'dk',
      );
      expect((own.url, own.key), ('https://o.ca', 'ok'));
    });

    test('a model’s failures read as plain words', () {
      Msg of(FailureKind k, [String code = '']) => localModelFailure(Failure(kind: k, code: code));
      expect(of(FailureKind.rejected, 'not_private'), WellnessMind.errNotPrivate);
      expect(of(FailureKind.rejected, 'bad_address'), WellnessMind.errBadAddress);
      expect(of(FailureKind.rejected, 'needs_token'), WellnessMind.errNeedsToken);
      expect(of(FailureKind.rejected, 'no_local_model'), WellnessMind.errNoModel);
      expect(of(FailureKind.offline), WellnessMind.errOffline);
    });

    test('the screen’s colours keep the contrast floor in both themes', () {
      for (final t in [WellnessTokens.light, WellnessTokens.dark]) {
        // Text: 4.5:1.
        for (final (fg, bg) in [
          (t.text, t.accentSoft), // a chosen card's title
          (t.text2, t.accentSoft), // its line
          (t.text2, t.surface), // a card's line, a quiet chip
          (t.accentStrong, t.surface), // an on chip
          (t.text2, t.surface2), // a quiet note
          (t.text3, t.surface), // sign-in's server line
          (t.text3, t.bg), // Mira's local line
          (t.clay, t.surface), // an error, Forget
        ]) {
          expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '$fg on $bg');
        }
        // Control borders: 3:1.
        for (final (edge, bg) in [
          (t.borderStrong, t.surface), // a card not chosen
          (t.accentStrong, t.accentSoft), // the chosen card
          (t.borderStrong, t.bg),
        ]) {
          expect(contrast(edge, bg), greaterThanOrEqualTo(3), reason: '$edge on $bg');
        }
      }
    });
  });
}
