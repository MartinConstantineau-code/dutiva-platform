import 'dart:async';
import 'dart:convert';

import 'package:dutiva_vault/dutiva_vault.dart';

import 'dart:typed_data';

import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:dutiva_library/app.dart';
import 'package:dutiva_web/web_vault.dart' show WebVaultOpenFailure, WebVaultUnsupportedFailure;
import 'package:dutiva_library/core_port.dart'
    show BackupInfo, Failure, FailureKind, LibraryDevice, LibraryMetadataSync, LibraryHostedUpload;
import 'package:dutiva_library/device_state.dart';
import 'package:dutiva_library/files.dart';
import 'package:dutiva_library/first_run.dart';
import 'package:dutiva_library/portable.dart';
import 'package:dutiva_library/ui.dart'
    show backupFailureWords, failureWords, formatBytes, formatClock;
import 'package:dutiva_library/workspace.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const phone = Size(390, 844);
const laptop = Size(1280, 800);

class Pumped {
  Pumped(this.core, this.workspace, this.prefs, this.out, this.files);
  final FakeCore core;
  final Workspace workspace;
  final Prefs prefs;
  final FakeOut out;
  final MemoryFiles files;
}

class FakeFirstRunRestore implements LibraryFirstRunRestore {
  final backupsSeen = <String>[];
  final restored = <String>[];
  BackupAccess? access;
  var failBackups = false;

  static const backup = BackupInfo(
    id: 'backup-test',
    createdAt: '2026-12-27T12:00:00Z',
    files: 2,
    bytes: 4096,
  );

  @override
  Future<List<BackupInfo>> backups(String recoveryCode, BackupAccess access) async {
    backupsSeen.add(recoveryCode);
    this.access = access;
    if (failBackups) throw const Failure(kind: FailureKind.invalidShelf, code: 'unreadable');
    return const [backup];
  }

  @override
  Future<void> restore(
    String recoveryCode,
    BackupAccess access,
    String backupId,
    RestoreProgress progress,
  ) async {
    restored.add(backupId);
    progress(1, 2);
    progress(2, 2);
  }
}

Future<Pumped> pumpApp(
  WidgetTester tester, {
  Size size = phone,
  bool french = false,
  ThemeMode theme = ThemeMode.light,
  bool keyRead = true,
  List<(String, List<int>)> files = const [],
  bool? kept,
  bool canTransform = false,
  bool agentAsked = true,
  LibraryKeyWriter? saveLibraryKey,
  bool hosted = false,
  bool? syncUploads,
  bool backupActive = false,
  PrefWriter? prefWrite,
  PortablePairing? portable,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // A person who has already answered how much Library may help, unless a
  // test is about that question.
  final core = FakeCore()
    ..canTransform = canTransform
    ..agentChosen = agentAsked;
  final out = FakeOut();
  final mem = MemoryFiles();
  if (backupActive) {
    await core.ownSet('https://minio.example.com', 'shelf', '', '', 'K', 's', true);
    await core.backupBegin();
  }
  final workspace = Workspace(
    core,
    mem,
    out,
    kept: () async => kept,
    saveLibraryKey: saveLibraryKey ?? (_) async {},
    hostedOffered: hosted,
    syncUploadsOffered: syncUploads ?? hosted,
  );
  await workspace.load();
  if (files.isNotEmpty) {
    await workspace.add([
      for (final (name, bytes) in files)
        XFile.fromData(Uint8List.fromList(bytes), name: name, path: name),
    ]);
  }
  final prefs = Prefs(
    locale: french ? supportedLocales.last : supportedLocales.first,
    themeMode: theme,
    keyNoticeRead: keyRead,
    write: prefWrite ?? (key, value) async {},
  );
  await tester.pumpWidget(
    LibraryApp(boot: Future.value(workspace), prefs: prefs, hosted: hosted, portable: portable),
  );
  await tester.pumpAndSettle();
  return Pumped(core, workspace, prefs, out, mem);
}

String w(Msg m, {bool french = false}) => french ? m.fr : m.en;

/// The widget fake's endpoint validator: production validation is the core's
/// generated `LibraryCore.portableEndpointBase`; tests need only the same
/// accepted/refused shapes they exercise.
Future<String> fakePortableEndpoint(String endpoint) async {
  final trimmed = endpoint.trim();
  final loopbackHttp =
      trimmed.startsWith('http://localhost') || trimmed.startsWith('http://127.0.0.1');
  if (trimmed.isEmpty ||
      !(trimmed.startsWith('https://') || trimmed.startsWith('http://')) ||
      (trimmed.startsWith('http://') && !loopbackHttp)) {
    throw const Failure(kind: FailureKind.rejected, code: 'bad_endpoint');
  }
  var canonical = trimmed;
  while (canonical.endsWith('/')) {
    canonical = canonical.substring(0, canonical.length - 1);
  }
  return canonical;
}

PortablePairing testPortablePairing({
  String? endpoint,
  PortableEndpointWriter? writeEndpoint,
  PortableEndpointValidator? validateEndpoint,
}) => PortablePairing(
  endpoint: endpoint,
  writeEndpoint: writeEndpoint ?? (_) async {},
  validateEndpoint: validateEndpoint ?? fakePortableEndpoint,
);

/// The visible screen's outermost list; every `TextField` has a small
/// inner one, so a bare `.last` can scroll the wrong thing.
Finder screenScrollable() =>
    find.descendant(of: find.byType(Scaffold).last, matching: find.byType(Scrollable)).first;

/// Taps what [f] finds, scrolled into view first (a lazy list builds
/// only what it shows).
Future<void> tapFound(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, 200, scrollable: screenScrollable());
  }
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  await tester.tap(f.first);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String key) => tapFound(tester, find.byKey(ValueKey(key)));

/// Brings a finder into the lazy screen list before asserting it. Merely
/// asserting the finder would only prove whether the current viewport happened
/// to build it, not whether the person can scroll to it.
Future<void> reveal(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, 200, scrollable: screenScrollable());
  }
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
}

List<int> text(String s) => utf8.encode(s);

void expectStaticSelectable(WidgetTester tester, String text) {
  final finder = find.text(text);
  expect(finder, findsOneWidget);
  expect(tester.widget(finder), isA<Text>());
  expect(find.ancestor(of: finder, matching: find.byType(SelectionArea)), findsWidgets);
}

/// Back, as the app bar's button does, in either language.
Future<void> back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton).last);
  await tester.pumpAndSettle();
}

Future<void> activateHostedThroughUi(
  WidgetTester tester, {
  String email = 'ada@maple.ca',
  String code = '123456',
  String label = 'Ada’s laptop',
  bool french = false,
}) async {
  await tester.tap(find.text(w(LibraryCommon.settings, french: french)).last);
  await tester.pumpAndSettle();
  await tap(tester, 'hosted-sync');
  await tester.enterText(find.byKey(const ValueKey('hosted-email')), email);
  await tap(tester, 'send-hosted-code');
  await tester.enterText(find.byKey(const ValueKey('hosted-code')), code);
  await tester.enterText(find.byKey(const ValueKey('device-label')), label);
  await tap(tester, 'activate-hosted');
}

void main() {
  for (final size in [phone, laptop]) {
    for (final french in [false, true]) {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        final name =
            '${size == phone ? 'phone' : 'laptop'}, ${french ? 'FR' : 'EN'}, ${theme.name}';

        testWidgets('every place opens: $name', (tester) async {
          await pumpApp(tester, size: size, french: french, theme: theme, keyRead: false);
          // The testing build says so on every screen; the key's notice
          // comes before the first file; the shelf starts empty.
          expect(find.byKey(const ValueKey('testing-notice')), findsOneWidget);
          expect(find.text(w(LibraryCommon.testingNotice, french: french)), findsOneWidget);
          expect(find.byKey(const ValueKey('key-notice')), findsOneWidget);
          expect(find.text(w(LibraryShelf.emptyTitle, french: french)), findsOneWidget);
          // A bar on a phone, a rail on a laptop.
          expect(find.byType(NavigationBar), size == phone ? findsOneWidget : findsNothing);
          expect(find.byType(NavigationRail), size == phone ? findsNothing : findsOneWidget);
          for (final place in [
            LibraryCommon.collections,
            LibraryCommon.search,
            LibraryCommon.settings,
            LibraryCommon.library,
          ]) {
            await tester.tap(find.text(w(place, french: french)).last);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          expect(find.text(w(LibraryShelf.noCollectionsTitle, french: french)), findsNothing);
        });

        testWidgets('the key screen opens: $name', (tester) async {
          await pumpApp(tester, size: size, french: french, theme: theme);
          await tester.tap(find.text(w(LibraryCommon.settings, french: french)).last);
          await tester.pumpAndSettle();
          await tap(tester, 'library-key');
          expect(find.text(w(LibraryCommon.aboutKey, french: french)), findsOneWidget);
          expect(find.text(w(LibraryCommon.recoveryCode, french: french)), findsWidgets);
          final addDevice = find.text(w(LibraryCommon.addDevice, french: french));
          if (addDevice.evaluate().isEmpty) {
            await tester.scrollUntilVisible(addDevice, 200, scrollable: screenScrollable());
          }
          expect(addDevice, findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('a file is kept, opened, edited and deleted: $name', (tester) async {
          final p = await pumpApp(
            tester,
            size: size,
            french: french,
            theme: theme,
            files: [('letter.txt', text('The notary confirmed the estate.'))],
          );
          expect(find.text('letter'), findsOneWidget);
          // Sealed files are kept by the app, by the names the core gives.
          expect(p.files.files.keys, ['item-1-0.piece', 'item-1-1.piece']);
          await tap(tester, 'item-item-1');
          final kept = find.text(w(LibraryShelf.keptDevice, french: french));
          await tester.scrollUntilVisible(kept, 200, scrollable: screenScrollable());
          expect(kept, findsOneWidget);
          expectStaticSelectable(tester, formatBytes(32, french: french));
          await tap(tester, 'open');
          expect(find.byKey(const ValueKey('text-view')), findsOneWidget);
          // Flutter web exposes a read-only editable-text control as an empty
          // semantics node; the browser regression needs this static text shape.
          expect(
            find.ancestor(
              of: find.byKey(const ValueKey('text-view')),
              matching: find.byType(SelectionArea),
            ),
            findsOneWidget,
          );
          expect(find.text('The notary confirmed the estate.'), findsOneWidget);
          await back(tester);
          await tester.pumpAndSettle();
          // Editing: the core's rule in words, then saved.
          await tap(tester, 'edit');
          await tester.enterText(find.byKey(const ValueKey('edit-title')), '  ');
          await tap(tester, 'edit-save');
          expect(find.text(w(LibraryRules.codes['blank_title']!, french: french)), findsOneWidget);
          await tester.enterText(find.byKey(const ValueKey('edit-title')), 'Estate letter');
          await tester.enterText(find.byKey(const ValueKey('edit-tags')), 'family, 2026');
          await tap(tester, 'edit-save');
          expect(find.text('Estate letter'), findsWidgets);
          expect(find.text('family, 2026'), findsOneWidget);
          await tap(tester, 'save-copy');
          expect(p.out.saved, ['letter.txt']);
          // The snackbar goes before the button under it is pressed.
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
          // Deleting goes to Recently deleted, with a way back.
          await tap(tester, 'delete');
          expect(find.text(w(LibraryShelf.deleted, french: french)), findsOneWidget);
          expect(find.text(w(LibraryShelf.emptyTitle, french: french)), findsOneWidget);
          await tester.tap(find.text(w(LibraryShelf.undo, french: french)));
          await tester.pumpAndSettle();
          expect(find.text('Estate letter'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('the key notice is agreed to once and gives the recovery code', (tester) async {
    final p = await pumpApp(tester, keyRead: false);
    await tap(tester, 'key-agree');
    expect(p.prefs.keyNoticeRead, isTrue);
    expect(find.byKey(const ValueKey('key-notice')), findsNothing);
    expectStaticSelectable(tester, FakeCore.fakeRecoveryCode);
    await tester.tap(find.text(LibraryCommon.close.en));
    await tester.pumpAndSettle();
    expect(find.text(FakeCore.fakeRecoveryCode), findsNothing);
  });

  testWidgets('a slow key-notice write still gives the recovery code', (tester) async {
    final write = Completer<void>();
    await pumpApp(
      tester,
      keyRead: false,
      prefWrite: (key, value) => key == keyNoticeKey ? write.future : Future.value(),
    );
    await tester.tap(find.byKey(const ValueKey('key-agree')));
    await tester.pump();
    expect(find.byKey(const ValueKey('key-notice')), findsNothing);
    write.complete();
    await tester.pumpAndSettle();
    expectStaticSelectable(tester, FakeCore.fakeRecoveryCode);
    await tester.tap(find.text(LibraryCommon.close.en));
    await tester.pumpAndSettle();
  });

  testWidgets('recovery and device transfer adopt the key and persist it', (tester) async {
    final saved = <Uint8List>[];
    final p = await pumpApp(tester, saveLibraryKey: (key) async => saved.add(key));
    await tester.tap(find.text(LibraryCommon.settings.en).last);
    await tester.pumpAndSettle();
    await tap(tester, 'library-key');

    await tester.enterText(find.byKey(const ValueKey('recovery-input')), FakeCore.fakeRecoveryCode);
    await tap(tester, 'use-recovery');
    expect(p.core.keyAdoptions, 1);
    expect(saved, hasLength(1));
    expect(find.text(LibraryCommon.recoveryDone.en), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tapFound(tester, find.text(LibraryCommon.receiveTransfer.en).last);
    await tester.pumpAndSettle();
    await tap(tester, 'start-transfer');
    expectStaticSelectable(tester, FakeCore.fakeInvitation);
    await tester.enterText(find.byKey(const ValueKey('offer-input')), FakeCore.fakeOffer);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offer-verified')), findsOneWidget);
    await tap(tester, 'offer-verified');
    await tap(tester, 'accept-transfer');
    expect(p.core.keyAdoptions, 2);
    expect(saved, hasLength(2));
    expect(find.text(LibraryCommon.transferDone.en), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tapFound(tester, find.text(LibraryCommon.sendTransfer.en).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('invitation-input')), FakeCore.fakeInvitation);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('invitation-verified')), findsOneWidget);
    await tap(tester, 'invitation-verified');
    await tap(tester, 'make-transfer');
    expectStaticSelectable(tester, FakeCore.fakeOffer);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kinds filter the shelf, and a file this device cannot open says so', (tester) async {
    await pumpApp(
      tester,
      files: [
        ('notes.txt', text('a note')),
        ('blob.bin', [0, 1, 2, 3, 0, 9]),
      ],
    );
    expect(find.text('notes'), findsOneWidget);
    expect(find.text('blob'), findsOneWidget);
    await tap(tester, 'kind-other');
    expect(find.text('notes'), findsNothing);
    await tap(tester, 'item-item-2');
    expect(find.byKey(const ValueKey('cant-open')), findsOneWidget);
    expect(find.byKey(const ValueKey('open')), findsNothing);
    expect(find.byKey(const ValueKey('save-copy')), findsOneWidget);
    await back(tester);
    await tester.pumpAndSettle();
    await tap(tester, 'kind-video');
    expect(find.text(LibraryShelf.emptyKind.en), findsOneWidget);
  });

  testWidgets('a book reads by chapter and keeps where it was left off', (tester) async {
    final epub = latin1.encode('PK\x03\x04${'\x00' * 26}mimetypeapplication/epub+zip and more');
    final p = await pumpApp(tester, size: laptop, files: [('harbour.epub', epub)]);
    await tap(tester, 'item-item-1');
    await tap(tester, 'open');
    expect(find.text('Arrival'), findsOneWidget);
    expect(find.text('Chapter 1 of 2'), findsOneWidget);
    await tap(tester, 'chapter-next');
    expect(find.text('A keeper named Odile.'), findsOneWidget);
    expect(p.core.leftOffs['item-1'], ('chapter:1', 1.0));
  });

  testWidgets('collections hold items, and their names follow the rules', (tester) async {
    await pumpApp(tester, files: [('trip.txt', text('ferry tickets'))]);
    await tester.tap(find.text(LibraryCommon.collections.en).last);
    await tester.pumpAndSettle();
    expect(find.text(LibraryShelf.noCollectionsTitle.en), findsOneWidget);
    await tap(tester, 'new-collection');
    await tester.enterText(find.byKey(const ValueKey('collection-name')), 'Trip');
    await tap(tester, 'collection-save');
    expect(find.text('Trip'), findsOneWidget);
    await tap(tester, 'new-collection');
    await tester.enterText(find.byKey(const ValueKey('collection-name')), 'trip');
    await tap(tester, 'collection-save');
    expect(find.text(LibraryRules.codes['name_taken']!.en), findsOneWidget);
    await tester.tap(find.text(LibraryCommon.cancel.en));
    await tester.pumpAndSettle();
    // Put the item in it from its details.
    await tester.tap(find.text(LibraryCommon.library.en).last);
    await tester.pumpAndSettle();
    await tap(tester, 'item-item-1');
    await tap(tester, 'in-collection-2');
    await back(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text(LibraryCommon.collections.en).last);
    await tester.pumpAndSettle();
    expect(find.text('1 item'), findsOneWidget);
    await tap(tester, 'collection-collection-2');
    expect(find.byKey(const ValueKey('item-item-1')), findsOneWidget);
  });

  testWidgets('search finds words inside files', (tester) async {
    await pumpApp(
      tester,
      french: true,
      files: [
        ('lettre.txt', text('Le notaire a confirmé la succession.')),
        ('liste.txt', text('oeufs, farine')),
      ],
    );
    await tester.tap(find.text(LibraryCommon.search.fr).last);
    await tester.pumpAndSettle();
    expect(find.text(LibraryShelf.searchLocal.fr), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'notaire');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('row-item-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('row-item-2')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'rien');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text(LibraryShelf.noMatches.fr), findsOneWidget);
  });

  testWidgets('search results follow a deletion instead of reopening it', (tester) async {
    await pumpApp(tester, files: [('a.txt', text('zebra'))]);
    await tester.tap(find.text(LibraryCommon.search.en).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'zebra');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('row-item-1')), findsOneWidget);
    await tap(tester, 'row-item-1');
    await tap(tester, 'delete');
    // Back on search, the mutation listener has run the same search again:
    // Recently deleted is not a normal shelf result.
    expect(find.byKey(const ValueKey('row-item-1')), findsNothing);
    expect(find.text(LibraryShelf.noMatches.en), findsOneWidget);
  });

  testWidgets('an item deleted elsewhere offers restore, not ordinary actions', (tester) async {
    final p = await pumpApp(tester, files: [('a.txt', text('zebra'))]);
    await tap(tester, 'item-item-1');
    expect(find.byKey(const ValueKey('open')), findsOneWidget);
    await p.workspace.delete((await p.core.item('item-1'))!);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('restore-deleted')), findsOneWidget);
    expect(find.byKey(const ValueKey('open')), findsNothing);
    expect(find.byKey(const ValueKey('delete')), findsNothing);
    await tap(tester, 'restore-deleted');
    expect(find.byKey(const ValueKey('open')), findsOneWidget);
  });

  testWidgets('recently deleted restores, and deletes for good once asked', (tester) async {
    final p = await pumpApp(
      tester,
      size: laptop,
      files: [('a.txt', text('first')), ('b.txt', text('second'))],
    );
    await p.workspace.delete((await p.core.item('item-1'))!);
    await p.workspace.delete((await p.core.item('item-2'))!);
    await tester.pumpAndSettle();
    await tester.tap(find.text(LibraryCommon.settings.en).last);
    await tester.pumpAndSettle();
    await tap(tester, 'recently-deleted');
    expect(find.text(LibraryShelf.deletedIntro.en), findsOneWidget);
    await tap(tester, 'restore-item-1');
    expect(find.byKey(const ValueKey('row-item-1')), findsNothing);
    await tap(tester, 'forever-item-2');
    await tap(tester, 'confirm-yes');
    expect(find.text(LibraryShelf.nothingDeleted.en), findsOneWidget);
    // Its sealed files are gone with it; the restored one's stay.
    expect(p.files.files.keys, ['item-1-0.piece']);
  });

  testWidgets('a hosted build offers Dutiva sync in settings', (tester) async {
    await pumpApp(tester, hosted: true);
    await tester.tap(find.text(LibraryCommon.settings.en).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('hosted-sync')), findsOneWidget);
  });

  for (final size in [phone, laptop]) {
    for (final french in [false, true]) {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        final name =
            '${size == phone ? 'phone' : 'laptop'}, ${french ? 'FR' : 'EN'}, ${theme.name}';
        testWidgets('the hosted sign-in screen opens: $name', (tester) async {
          await pumpApp(tester, size: size, french: french, theme: theme, hosted: true);
          await tester.tap(find.text(w(LibraryCommon.settings, french: french)).last);
          await tester.pumpAndSettle();
          await tap(tester, 'hosted-sync');
          expect(find.text(w(LibraryCommon.hostedIntro, french: french)), findsOneWidget);
          expect(find.text(w(LibraryCommon.hostedChoice, french: french)), findsOneWidget);
          expect(find.text(w(LibraryCommon.sendCode, french: french)), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('hosted sign-in activates this device and starts encrypted sync', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    expect(find.byKey(const ValueKey('testing-notice')), findsNothing);

    await activateHostedThroughUi(tester);

    expect(find.byKey(const ValueKey('hosted-active')), findsOneWidget);
    expect(p.workspace.hostedActive, isTrue);
    expect(p.workspace.hostedEmail, 'ada@maple.ca');
    expect(p.workspace.hostedRegistration?.label, 'Ada’s laptop');
    expect(p.core.requestedCodes, ['ada@maple.ca']);
    expect(p.core.registrationCalls, 1);
    expect(p.core.deviceRegistered, isTrue);
    final uploads = p.core.hostedCalls.indexOf('uploads');
    final commit = p.core.hostedCalls.indexOf('commit');
    final metadata = p.core.hostedCalls.indexOf('metadata');
    expect(uploads, isNonNegative);
    expect(commit, greaterThan(uploads));
    expect(metadata, greaterThan(commit));

    final before = p.core.hostedCalls.length;
    await tap(tester, 'hosted-sync-now');
    expect(p.core.hostedCalls.length, greaterThan(before));
    expect(find.text(LibraryCommon.hostedSyncDone.en), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final french in [false, true]) {
    testWidgets('active hosted sync shows the server storage gauge: ${french ? 'FR' : 'EN'}', (
      tester,
    ) async {
      final p = await pumpApp(tester, french: french, hosted: true);
      p.core.hostedUsageStoredBytes = 43;
      p.core.hostedUsageMetadataBytes = 17;

      await activateHostedThroughUi(tester, french: french);

      expect(find.byKey(const ValueKey('hosted-usage')), findsOneWidget);
      expect(
        find.text(
          '${w(LibraryCommon.hostedStorageLine, french: french).replaceAll('{used}', formatBytes(43, french: french)).replaceAll('{allowance}', formatBytes(5000000000, french: french))}\n'
          '${w(LibraryCommon.hostedMetadataLine, french: french).replaceAll('{metadata}', formatBytes(17, french: french))}',
        ),
        findsOneWidget,
      );
      expect(p.workspace.hostedUsage?.storedBytes, 43);
      expect(p.workspace.hostedUsage?.metadataBytes, 17);
      expect(p.workspace.hostedUsage?.allowanceBytes, 5000000000);

      p.core.hostedUsageStoredBytes = 44;
      await tap(tester, 'hosted-sync-now');
      expect(
        find.text(
          '${w(LibraryCommon.hostedStorageLine, french: french).replaceAll('{used}', formatBytes(44, french: french)).replaceAll('{allowance}', formatBytes(5000000000, french: french))}\n'
          '${w(LibraryCommon.hostedMetadataLine, french: french).replaceAll('{metadata}', formatBytes(17, french: french))}',
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('a failed hosted usage read is unavailable, never stale', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    p.core.hostedUsageStoredBytes = 43;

    await activateHostedThroughUi(tester);

    expect(find.byKey(const ValueKey('hosted-usage')), findsOneWidget);
    expect(p.workspace.hostedUsage?.storedBytes, 43);

    p.core.hostedUsageStoredBytes = 44;
    p.core.hostedUsageFailure = const Failure(kind: FailureKind.offline, code: '');
    await tap(tester, 'hosted-sync-now');

    expect(find.byKey(const ValueKey('hosted-usage')), findsNothing);
    expect(find.byKey(const ValueKey('hosted-usage-unavailable')), findsOneWidget);
    expect(find.text(LibraryCommon.hostedStorageUnavailable.en), findsOneWidget);
    expect(p.workspace.hostedUsage, isNull);

    p.core.hostedUsageFailure = null;
    await tap(tester, 'hosted-sync-now');
    expect(find.byKey(const ValueKey('hosted-usage')), findsOneWidget);
    expect(find.byKey(const ValueKey('hosted-usage-unavailable')), findsNothing);
    expect(p.workspace.hostedUsage?.storedBytes, 44);
  });

  testWidgets('active hosted sync lists this and its other devices', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    p.core.hostedDeviceRows.addAll([
      const LibraryDevice(
        id: 'device-2',
        label: 'Ada’s tablet',
        registeredAt: '2026-12-18T00:00:00Z',
        revoked: false,
      ),
      const LibraryDevice(
        id: 'device-3',
        label: 'Old phone',
        registeredAt: '2026-12-17T00:00:00Z',
        revoked: true,
      ),
    ]);
    await activateHostedThroughUi(tester);

    await reveal(tester, find.text(LibraryCommon.hostedDevicesTitle.en));
    await reveal(tester, find.byKey(const ValueKey('hosted-device-device-2')));
    expect(find.text(LibraryCommon.hostedDevicesTitle.en), findsOneWidget);
    expect(find.text('Ada’s laptop'), findsWidgets);
    expect(find.text('Ada’s tablet'), findsOneWidget);
    expect(find.text('Old phone'), findsOneWidget);
    expect(find.text(LibraryCommon.hostedDeviceRevoked.en), findsOneWidget);
    expect(find.byKey(const ValueKey('hosted-device-device-2')), findsOneWidget);
  });

  for (final size in [phone, laptop]) {
    for (final french in [false, true]) {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        final name =
            '${size == phone ? 'phone' : 'laptop'}, ${french ? 'FR' : 'EN'}, ${theme.name}';
        testWidgets('the active hosted device list renders: $name', (tester) async {
          final p = await pumpApp(tester, size: size, french: french, theme: theme, hosted: true);
          p.core.hostedDeviceRows.add(
            const LibraryDevice(
              id: 'device-2',
              label:
                  'Ada’s tablet with a very long name that still stays readable on a small phone',
              registeredAt: '2026-12-18T00:00:00Z',
              revoked: true,
            ),
          );
          await activateHostedThroughUi(tester, french: french);
          final titleFinder = find.text(w(LibraryCommon.hostedDevicesTitle, french: french));
          await tester.scrollUntilVisible(titleFinder, 200, scrollable: screenScrollable());
          expect(titleFinder, findsOneWidget);
          final deviceName = find.text(
            'Ada’s tablet with a very long name that still stays readable on a small phone',
          );
          await reveal(tester, deviceName);
          expect(deviceName, findsOneWidget);
          expect(find.text(w(LibraryCommon.hostedDeviceRevoked, french: french)), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('active hosted devices can be renamed and the inventory refreshes', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    p.core.hostedDeviceRows.addAll([
      const LibraryDevice(
        id: 'device-2',
        label: 'Ada’s tablet',
        registeredAt: '2026-12-18T00:00:00Z',
        revoked: false,
      ),
      const LibraryDevice(
        id: 'device-3',
        label: 'Ada’s old tablet',
        registeredAt: '2026-12-17T00:00:00Z',
        revoked: true,
      ),
    ]);
    await activateHostedThroughUi(tester);

    await reveal(tester, find.byKey(const ValueKey('rename-device-device-2')));
    expect(find.byKey(const ValueKey('rename-device-device-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('rename-device-device-3')), findsNothing);
    await tap(tester, 'rename-device-device-2');
    expect(find.byKey(const ValueKey('rename-device-label')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('rename-device-label')),
      'Ada’s kitchen tablet',
    );
    await tap(tester, 'rename-device-save');

    expect(p.core.renameCalls, [('device-2', 'Ada’s kitchen tablet')]);
    expect(find.text('Ada’s kitchen tablet'), findsOneWidget);
    expect(find.text('Ada’s tablet'), findsNothing);

    await tap(tester, 'rename-device-device-1');
    await tester.enterText(find.byKey(const ValueKey('rename-device-label')), 'Ada’s work laptop');
    await tap(tester, 'rename-device-save');
    expect(p.core.renameCalls.last, ('device-1', 'Ada’s work laptop'));
    expect(p.workspace.hostedRegistration?.label, 'Ada’s work laptop');
    expect(find.text('Ada’s work laptop'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('another active hosted device can be revoked with truthful limits', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    p.core.hostedDeviceRows.add(
      const LibraryDevice(
        id: 'device-2',
        label: 'Ada’s tablet',
        registeredAt: '2026-12-18T00:00:00Z',
        revoked: false,
      ),
    );
    await activateHostedThroughUi(tester);

    await reveal(tester, find.byKey(const ValueKey('revoke-device-device-2')));
    expect(find.byKey(const ValueKey('revoke-device-device-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('revoke-device-device-1')), findsNothing);
    await tap(tester, 'revoke-device-device-2');
    expect(find.text('Revoke Ada’s tablet?'), findsOneWidget);
    expect(find.textContaining('Files already on the device are not erased'), findsOneWidget);
    expect(find.textContaining('shared library key does not change'), findsOneWidget);

    await tap(tester, 'revoke-device-cancel');
    expect(p.core.revokeCalls, isEmpty);
    expect(find.text(LibraryCommon.hostedDeviceRevoked.en), findsNothing);

    await tap(tester, 'revoke-device-device-2');
    await tap(tester, 'revoke-device-confirm');
    expect(p.core.revokeCalls, ['device-2']);
    expect(find.text(LibraryCommon.hostedDeviceRevoked.en), findsOneWidget);
    expect(find.byKey(const ValueKey('revoke-device-device-2')), findsNothing);
    expect(find.text(LibraryShelf.deviceRegistrationRevoked.en), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a revoked hosted registration returns to device setup', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    await activateHostedThroughUi(tester);
    expect(find.byKey(const ValueKey('hosted-active')), findsOneWidget);

    p.core.currentDeviceRevoked = true;
    await tap(tester, 'hosted-sync-now');

    expect(p.workspace.hostedRegistration, isNull);
    expect(p.workspace.hostedActive, isFalse);
    expect(find.byKey(const ValueKey('hosted-active')), findsNothing);
    expect(find.byKey(const ValueKey('hosted-pending')), findsOneWidget);
    expect(find.byKey(const ValueKey('finish-hosted')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed hosted device revocation stays in its dialog and can retry', (
    tester,
  ) async {
    final p = await pumpApp(tester, hosted: true);
    p.core.revokeFailures = 1;
    p.core.hostedDeviceRows.add(
      const LibraryDevice(
        id: 'device-2',
        label: 'Ada’s tablet',
        registeredAt: '2026-12-18T00:00:00Z',
        revoked: false,
      ),
    );
    await activateHostedThroughUi(tester);

    await tap(tester, 'revoke-device-device-2');
    await tap(tester, 'revoke-device-confirm');
    expect(find.byKey(const ValueKey('revoke-device-error')), findsOneWidget);
    expect(p.core.revokeCalls, ['device-2']);

    await tap(tester, 'revoke-device-confirm');
    expect(p.core.revokeCalls, ['device-2', 'device-2']);
    expect(find.text(LibraryCommon.hostedDeviceRevoked.en), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the hosted device revocation dialog reads in French, dark and wide', (tester) async {
    final p = await pumpApp(
      tester,
      size: laptop,
      french: true,
      theme: ThemeMode.dark,
      hosted: true,
    );
    p.core.hostedDeviceRows.add(
      const LibraryDevice(
        id: 'device-2',
        label: 'Ada’s tablet',
        registeredAt: '2026-12-18T00:00:00Z',
        revoked: false,
      ),
    );
    await activateHostedThroughUi(tester, french: true);

    await tap(tester, 'revoke-device-device-2');
    expect(find.text('Révoquer Ada’s tablet?'), findsOneWidget);
    expect(
      find.textContaining('Les fichiers déjà présents sur l’appareil ne sont pas effacés'),
      findsOneWidget,
    );
    expect(find.textContaining('la clé partagée de la bibliothèque ne change pas'), findsOneWidget);
    expect(find.text(LibraryShelf.revokeDeviceConfirm.fr), findsOneWidget);
    await tap(tester, 'revoke-device-confirm');
    expect(p.core.revokeCalls, ['device-2']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the hosted device rename dialog reads in French, dark and wide', (tester) async {
    final p = await pumpApp(
      tester,
      size: laptop,
      french: true,
      theme: ThemeMode.dark,
      hosted: true,
    );
    p.core.hostedDeviceRows.add(
      const LibraryDevice(
        id: 'device-2',
        label: 'Ada’s tablet',
        registeredAt: '2026-12-18T00:00:00Z',
        revoked: false,
      ),
    );
    await activateHostedThroughUi(tester, french: true);

    await tap(tester, 'rename-device-device-2');
    expect(find.text(LibraryShelf.rename.fr), findsOneWidget);
    expect(find.text(LibraryCommon.deviceName.fr), findsOneWidget);
    expect(find.text(LibraryCommon.cancel.fr), findsOneWidget);
    expect(find.text(LibraryCommon.save.fr), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('rename-device-label')), 'Tablette du salon');
    await tap(tester, 'rename-device-save');
    expect(p.core.renameCalls, [('device-2', 'Tablette du salon')]);
    expect(find.text('Tablette du salon'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a hosted device-list failure is explained and retried with sync', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    p.core.hostedDevicesFailure = const Failure(kind: FailureKind.offline, code: '');
    await activateHostedThroughUi(tester);

    expect(find.byKey(const ValueKey('hosted-active')), findsOneWidget);
    await reveal(tester, find.text(LibraryCommon.hostedDevicesError.en));
    expect(find.text(LibraryCommon.hostedDevicesError.en), findsOneWidget);

    p.core.hostedDevicesFailure = null;
    p.core.hostedDeviceRows.add(
      const LibraryDevice(
        id: 'device-2',
        label: 'Ada’s tablet',
        registeredAt: '2026-12-18T00:00:00Z',
        revoked: false,
      ),
    );
    await tap(tester, 'hosted-sync-now');
    expect(find.text(LibraryCommon.hostedDevicesError.en), findsNothing);
    await reveal(tester, find.text('Ada’s tablet'));
    expect(find.text('Ada’s tablet'), findsOneWidget);
  });

  testWidgets('hosted sign-out keeps this device’s library and ends the sign-in', (tester) async {
    final p = await pumpApp(tester, hosted: true, files: [('keep.txt', text('keep'))]);
    await activateHostedThroughUi(tester);
    expect(p.workspace.hostedUsage, isNotNull);

    expect(find.text('Sign out'), findsOneWidget);
    await tap(tester, 'hosted-sign-out');
    expect(find.text(LibraryCommon.hostedSignOutTitle.en), findsOneWidget);
    expect(find.textContaining('1 item on this device only'), findsOneWidget);
    expect(find.textContaining('0 sync or cleanup steps are waiting'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.workspace.hostedEmail, isNull);
    expect(p.workspace.hostedActive, isFalse);
    expect(p.workspace.hostedUsage, isNull);
    expect(p.core.signOutCalls, ['ada@maple.ca']);
    expect(p.core.deviceLabel, 'Ada’s laptop');
    expect(p.workspace.items.map((item) => item.fileName), contains('keep.txt'));
    expect(find.byKey(const ValueKey('hosted-email')), findsOneWidget);
    expect(find.text(LibraryCommon.hostedSignOutDone.en), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hosted account erasure wipes the device library and persists its fresh key', (
    tester,
  ) async {
    final written = <Uint8List>[];
    final p = await pumpApp(
      tester,
      hosted: true,
      files: [('erase.txt', text('erase me'))],
      saveLibraryKey: (bytes) async => written.add(bytes),
    );
    await activateHostedThroughUi(tester);
    expect(p.workspace.hostedUsage, isNotNull);
    expect(p.files.files, isNotEmpty);

    await tap(tester, 'hosted-erase-account');
    expect(find.text(LibraryCommon.hostedEraseTitle.en), findsOneWidget);
    expect(find.textContaining('1 item on this device only'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.core.eraseCalls, 1);
    expect(p.files.files, isEmpty);
    expect(p.workspace.items, isEmpty);
    expect(p.workspace.hostedUsage, isNull);
    expect(p.workspace.hostedEmail, isNull);
    expect(p.workspace.hostedRegistration, isNull);
    expect(written, hasLength(1));
    expect(written.single, hasLength(32));
    expect(find.byKey(const ValueKey('hosted-email')), findsOneWidget);
    expect(find.text(LibraryCommon.hostedEraseDone.en), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hosted erasure server cleanup is honest while the device is wiped', (tester) async {
    final p = await pumpApp(tester, hosted: true, files: [('erase.txt', text('erase me'))]);
    await activateHostedThroughUi(tester);
    p.core.eraseIncomplete = true;

    await tap(tester, 'hosted-erase-account');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.core.eraseCalls, 1);
    expect(p.files.files, isEmpty);
    expect(p.workspace.items, isEmpty);
    expect(find.text(LibraryCommon.hostedEraseServerFinishing.en), findsOneWidget);
    expect(find.text(LibraryCommon.hostedEraseDone.en), findsNothing);
  });

  testWidgets('hosted erasure device cleanup failure is honest', (tester) async {
    final p = await pumpApp(tester, hosted: true, files: [('erase.txt', text('erase me'))]);
    await activateHostedThroughUi(tester);
    final sealed = p.files.files.keys.single;
    p.files.blockedDeletes.add(sealed);

    await tap(tester, 'hosted-erase-account');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.core.eraseCalls, 1);
    expect(p.files.files, contains(sealed));
    expect(p.workspace.items, isEmpty);
    expect(find.text(LibraryCommon.hostedEraseDeviceFinishing.en), findsOneWidget);
    expect(find.text(LibraryCommon.hostedEraseDone.en), findsNothing);
  });

  testWidgets('hosted erasure key persistence failure is honest', (tester) async {
    final p = await pumpApp(
      tester,
      hosted: true,
      files: [('erase.txt', text('erase me'))],
      saveLibraryKey: (_) async => throw StateError('key store unavailable'),
    );
    await activateHostedThroughUi(tester);

    await tap(tester, 'hosted-erase-account');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.core.eraseCalls, 1);
    expect(p.files.files, isEmpty);
    expect(find.text(LibraryCommon.hostedEraseDeviceFinishing.en), findsOneWidget);
    expect(find.text(LibraryCommon.hostedEraseDone.en), findsNothing);
  });

  testWidgets('pre-commit hosted erasure refusal forgets nothing', (tester) async {
    final p = await pumpApp(tester, hosted: true, files: [('keep.txt', text('keep'))]);
    await activateHostedThroughUi(tester);
    p.core.eraseRefusal = 'rate_limited';

    await tap(tester, 'hosted-erase-account');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.core.eraseCalls, 1);
    expect(p.files.files, isNotEmpty);
    expect(p.workspace.items.map((item) => item.fileName), contains('keep.txt'));
    expect(p.workspace.hostedEmail, 'ada@maple.ca');
    expect(find.text(LibraryCommon.tooMany.en), findsOneWidget);
    expect(find.byKey(const ValueKey('hosted-active')), findsOneWidget);
  });

  testWidgets('busy hosted erasure explains that nothing was forgotten', (tester) async {
    final p = await pumpApp(tester, hosted: true, files: [('keep.txt', text('keep'))]);
    await activateHostedThroughUi(tester);
    p.core.eraseInvalid = 'busy';

    await tap(tester, 'hosted-erase-account');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.files.files, isNotEmpty);
    expect(p.workspace.hostedEmail, 'ada@maple.ca');
    expect(find.text(LibraryRules.codes['busy']!.en), findsOneWidget);
  });

  testWidgets('uncertain hosted erasure forgets nothing and can be retried', (tester) async {
    final p = await pumpApp(tester, hosted: true, files: [('keep.txt', text('keep'))]);
    await activateHostedThroughUi(tester);
    p.core.eraseFailures = 1;

    await tap(tester, 'hosted-erase-account');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(find.text(LibraryCommon.offline.en), findsOneWidget);
    expect(p.files.files, isNotEmpty);
    expect(p.workspace.hostedEmail, 'ada@maple.ca');

    await tap(tester, 'hosted-erase-account');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.core.eraseCalls, 2);
    expect(p.files.files, isEmpty);
    expect(p.workspace.hostedEmail, isNull);
    expect(find.text(LibraryCommon.hostedEraseDone.en), findsOneWidget);
  });

  testWidgets('hosted erasure confirmation is bilingual', (tester) async {
    await pumpApp(tester, hosted: true, french: true, files: [('efface.txt', text('efface'))]);
    await activateHostedThroughUi(tester, french: true);

    await tap(tester, 'hosted-erase-account');
    expect(find.text(LibraryCommon.hostedEraseTitle.fr), findsOneWidget);
    expect(find.textContaining('1 élément seulement sur cet appareil'), findsOneWidget);
    await tester.tap(find.text(LibraryCommon.cancel.fr));
    await tester.pumpAndSettle();
  });

  testWidgets('hosted sign-out cancellation keeps the session', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    await activateHostedThroughUi(tester);

    await tap(tester, 'hosted-sign-out');
    await tester.tap(find.text(LibraryCommon.cancel.en));
    await tester.pumpAndSettle();

    expect(p.workspace.hostedEmail, 'ada@maple.ca');
    expect(p.core.signOutCalls, isEmpty);
    expect(find.byKey(const ValueKey('hosted-active')), findsOneWidget);
  });

  testWidgets('uncertain hosted sign-out stays retryable', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    await activateHostedThroughUi(tester);
    p.core.signOutFailures = 1;

    await tap(tester, 'hosted-sign-out');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(find.text(LibraryCommon.offline.en), findsOneWidget);
    expect(p.workspace.hostedEmail, 'ada@maple.ca');
    expect(p.core.signOutCalls, ['ada@maple.ca']);

    await tap(tester, 'hosted-sign-out');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.workspace.hostedEmail, isNull);
    expect(p.core.signOutCalls, ['ada@maple.ca', 'ada@maple.ca']);
    expect(find.byKey(const ValueKey('hosted-email')), findsOneWidget);
  });

  testWidgets('hosted sign-out confirmation is bilingual', (tester) async {
    await pumpApp(tester, hosted: true, french: true, files: [('garde.txt', text('garde'))]);
    await activateHostedThroughUi(tester, french: true);

    await tap(tester, 'hosted-sign-out');
    expect(find.text(LibraryCommon.hostedSignOutTitle.fr), findsOneWidget);
    expect(find.textContaining('1 élément seulement sur cet appareil'), findsOneWidget);
    await tester.tap(find.text(LibraryCommon.cancel.fr));
    await tester.pumpAndSettle();
  });

  testWidgets('hosted activation explains an incompatible device key', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    p.core.registrationRefusal = 'incompatible_devices';
    await activateHostedThroughUi(tester);

    expect(find.byKey(const ValueKey('hosted-pending')), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text(LibraryRules.codes['incompatible_devices']!.en), findsOneWidget);
    expect(p.core.deviceRegistered, isFalse);
    expect(p.workspace.hostedActive, isFalse);

    await tap(tester, 'hosted-sign-out');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();
    expect(p.workspace.hostedEmail, isNull);
    expect(find.byKey(const ValueKey('hosted-email')), findsOneWidget);
  });

  testWidgets('a signed-in unregistered hosted device can erase the account', (tester) async {
    final p = await pumpApp(tester, hosted: true, files: [('erase.txt', text('erase me'))]);
    p.core.registrationRefusal = 'incompatible_devices';
    await activateHostedThroughUi(tester);
    expect(find.byKey(const ValueKey('hosted-pending')), findsOneWidget);

    await tap(tester, 'hosted-erase-account');
    await tester.tap(find.byKey(const ValueKey('confirm-yes')));
    await tester.pumpAndSettle();

    expect(p.core.eraseCalls, 1);
    expect(p.files.files, isEmpty);
    expect(p.workspace.hostedEmail, isNull);
    expect(find.byKey(const ValueKey('hosted-email')), findsOneWidget);
    expect(find.text(LibraryCommon.hostedEraseDone.en), findsOneWidget);
  });

  testWidgets('hosted sign-in explains a bad email and a bad code', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    await tester.tap(find.text(LibraryCommon.settings.en).last);
    await tester.pumpAndSettle();
    await tap(tester, 'hosted-sync');

    await tester.enterText(find.byKey(const ValueKey('hosted-email')), 'not-an-email');
    await tap(tester, 'send-hosted-code');
    expect(find.text(LibraryCommon.badEmail.en), findsOneWidget);
    expect(p.core.requestedCodes, isEmpty);

    await tester.enterText(find.byKey(const ValueKey('hosted-email')), 'ada@maple.ca');
    await tap(tester, 'send-hosted-code');
    await tester.enterText(find.byKey(const ValueKey('hosted-code')), '000000');
    await tap(tester, 'activate-hosted');
    expect(find.text(LibraryCommon.badSignInCode.en), findsOneWidget);
    expect(p.workspace.hostedEmail, isNull);
    expect(p.core.registrationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('manual hosted sync says when ciphertext is still waiting', (tester) async {
    final p = await pumpApp(tester, hosted: true);
    await activateHostedThroughUi(tester);
    p.core.hostedJobs = [
      const LibraryHostedUpload(itemId: 'item-1', chunks: ['missing.chunk']),
    ];

    await tap(tester, 'hosted-sync-now');

    expect(find.text(LibraryCommon.hostedSyncWaiting.en), findsOneWidget);
    expect(find.text(LibraryCommon.hostedSyncDone.en), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an interrupted hosted activation finishes the same device registration', (
    tester,
  ) async {
    final p = await pumpApp(tester, hosted: true);
    p.core.registrationFailures = 1;

    await activateHostedThroughUi(tester);

    expect(find.byKey(const ValueKey('hosted-pending')), findsOneWidget);
    expect(find.text(LibraryCommon.offline.en), findsOneWidget);
    expect(p.workspace.hostedActive, isFalse);
    expect(p.core.registrationCalls, 1);

    await tap(tester, 'finish-hosted');

    expect(find.byKey(const ValueKey('hosted-active')), findsOneWidget);
    expect(p.workspace.hostedActive, isTrue);
    expect(p.core.registrationCalls, 2);
    expect(p.core.deviceLabel, 'Ada’s laptop');
    expect(tester.takeException(), isNull);
  });

  testWidgets('an activated device moves an item to Dutiva sync and back', (tester) async {
    final p = await pumpApp(
      tester,
      hosted: true,
      files: [('letter.txt', text('The notary confirmed the estate.'))],
    );
    await activateHostedThroughUi(tester);
    await back(tester);
    await tester.tap(find.text(LibraryCommon.library.en).last);
    await tester.pumpAndSettle();

    await tap(tester, 'item-item-1');
    await tester.scrollUntilVisible(
      find.text(LibraryShelf.keptDevice.en),
      200,
      scrollable: screenScrollable(),
    );
    await tap(tester, 'move-synced');
    expect(find.text(LibraryShelf.keptSynced.en), findsOneWidget);
    expect(p.workspace.items.single.place, 'synced');

    await tap(tester, 'move-device');
    expect(find.text(LibraryShelf.keptDevice.en), findsOneWidget);
    expect(p.workspace.items.single.place, 'device');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a synced item can return to device while hosted setup is interrupted', (
    tester,
  ) async {
    final p = await pumpApp(
      tester,
      hosted: true,
      files: [('letter.txt', text('The notary confirmed the estate.'))],
    );
    await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', false);
    final item = p.workspace.items.single;
    await p.workspace.setPlace(item, 'synced');
    await tester.pumpAndSettle();

    await tap(tester, 'item-item-1');

    expect(find.byKey(const ValueKey('move-device')), findsOneWidget);
    expect(find.byKey(const ValueKey('move-own')), findsOneWidget);
    await tap(tester, 'move-device');
    expect(find.text(LibraryShelf.keptDevice.en), findsOneWidget);
    expect(p.workspace.items.single.place, 'device');
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings show what the device holds, and change theme and language', (tester) async {
    final p = await pumpApp(tester, files: [('a.txt', text('hello'))]);
    await tester.tap(find.text(LibraryCommon.settings.en).last);
    await tester.pumpAndSettle();
    expect(find.text('1 item · 5 B'), findsOneWidget);
    await tapFound(tester, find.text('Français'));
    expect(p.prefs.locale?.languageCode, 'fr');
    final usage = find.text('1 élément · 5 o');
    await tester.scrollUntilVisible(usage, -200, scrollable: screenScrollable());
    expect(usage, findsOneWidget);
    await tapFound(tester, find.text(LibraryCommon.themeDark.fr));
    expect(p.prefs.themeMode, ThemeMode.dark);
  });

  testWidgets('a browser that may clear the library says so in settings', (tester) async {
    await pumpApp(tester, kept: false);
    await tester.tap(find.text(LibraryCommon.settings.en).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('not-kept')), findsOneWidget);
    expect(find.text(LibraryCommon.notKept.en), findsOneWidget);
  });

  testWidgets('unfinished sealed-file cleanup stays visible in settings', (tester) async {
    final p = await pumpApp(tester, files: [('a.txt', text('secret'))]);
    final item = p.workspace.items.single;
    await p.workspace.delete(item);
    p.files.blockedDeletes.addAll(p.files.files.keys);
    await expectLater(p.workspace.deleteForever(item.id), throwsA(isA<ShelfFileDeleteFailure>()));
    await tester.tap(find.text(LibraryCommon.settings.en).last);
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('file-cleanup-failed'));
    await tester.scrollUntilVisible(tile, -200, scrollable: screenScrollable());
    expect(tile, findsOneWidget);
    expect(find.text(LibraryCommon.fileCleanupFailed.en), findsOneWidget);
  });

  testWidgets('keeping PNGs as pixels waits for the person, where the device repacks', (
    tester,
  ) async {
    // A browser doesn't repack images: no such setting.
    await pumpApp(tester);
    await tester.tap(find.text(LibraryCommon.settings.en).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('png-pixels')), findsNothing);
  });

  for (final french in [false, true]) {
    testWidgets('a device that repacks asks once about PNGs (${french ? 'FR' : 'EN'})', (
      tester,
    ) async {
      final p = await pumpApp(tester, canTransform: true, french: french);
      await tester.tap(find.text(w(LibraryCommon.settings, french: french)).last);
      await tester.pumpAndSettle();
      expect(find.text(w(LibraryCommon.pngPixels, french: french)), findsOneWidget);
      expect(find.text(w(LibraryCommon.pngPixelsBody, french: french)), findsOneWidget);
      expect(p.core.pngPixels, isFalse);
      await tap(tester, 'png-pixels');
      expect(p.core.pngPixels, isTrue);
      await tap(tester, 'png-pixels');
      expect(p.core.pngPixels, isFalse);
    });
  }

  for (final french in [false, true]) {
    testWidgets(
      'the person chooses large hosted uploads on metered networks (${french ? 'FR' : 'EN'})',
      (tester) async {
        final p = await pumpApp(
          tester,
          size: french ? laptop : phone,
          french: french,
          theme: french ? ThemeMode.dark : ThemeMode.light,
          hosted: true,
        );
        await tester.tap(find.text(w(LibraryCommon.settings, french: french)).last);
        await tester.pumpAndSettle();
        expect(find.text(w(LibraryCommon.largeUploadsOnMetered, french: french)), findsOneWidget);
        expect(
          find.text(w(LibraryCommon.largeUploadsOnMeteredBody, french: french)),
          findsOneWidget,
        );
        expect(p.core.largeUploadsOnMetered, isFalse);
        await tap(tester, 'large-uploads-metered');
        expect(p.core.largeUploadsOnMetered, isTrue);
        await tap(tester, 'large-uploads-metered');
        expect(p.core.largeUploadsOnMetered, isFalse);
      },
    );
  }

  testWidgets('an unreadable browser copy offers a confirmed fresh start', (tester) async {
    final boot = Future<Workspace>.error(
      WebVaultOpenFailure(vaultName: 'library', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(LibraryApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start in French', (
    tester,
  ) async {
    final boot = Future<Workspace>.error(
      WebVaultOpenFailure(vaultName: 'library', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(
      LibraryApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable device copy offers a confirmed fresh start', (tester) async {
    var quarantines = 0;
    var reboots = 0;
    final boot = Future<Workspace>.error(
      const Failure(kind: FailureKind.storeLocked, code: 'wrong_key'),
    )..ignore();
    await tester.pumpWidget(
      LibraryApp(
        boot: boot,
        prefs: Prefs(),
        reboot: () {
          reboots++;
          return Future<Workspace>.error(StateError('test reboot stops here'))..ignore();
        },
        quarantineDeviceCopy: () async => quarantines++,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.deviceCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FrameText.startFreshDevice.en).last);
    await tester.pumpAndSettle();
    expect((quarantines, reboots), (1, 1));
  });

  testWidgets('an unreadable device copy offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(
      const Failure(kind: FailureKind.storeLocked, code: 'wrong_key'),
    )..ignore();
    await tester.pumpWidget(
      LibraryApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
        reboot: () => Future<Workspace>.error(StateError('test reboot stops here'))..ignore(),
        quarantineDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.deviceCopyNotOpened.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsOneWidget);
  });

  testWidgets('a key-store failure never offers a fresh start', (tester) async {
    final boot = Future<Workspace>.error(
      const NativeKeyStoreFailure('read', 'secret_service_unavailable'),
    )..ignore();
    await tester.pumpWidget(
      LibraryApp(
        boot: boot,
        prefs: Prefs(),
        reboot: () => Future<Workspace>.error(StateError('test reboot stops here'))..ignore(),
        quarantineDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.keyStoreNotUsed.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsNothing);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('a key-store failure never offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(
      const NativeKeyStoreFailure('read', 'secret_service_unavailable'),
    )..ignore();
    await tester.pumpWidget(
      LibraryApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
        reboot: () => Future<Workspace>.error(StateError('test reboot stops here'))..ignore(),
        quarantineDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.keyStoreNotUsed.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsNothing);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start', (tester) async {
    final boot = Future<Workspace>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(LibraryApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      LibraryApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  group('recompaction', () {
    late DateTime now;
    late FakeCore core;
    late MemoryFiles files;
    Workspace make(DeviceState device) =>
        Workspace(core, files, FakeOut(), device: device, clock: () => now);

    setUp(() async {
      now = DateTime.utc(2026, 11, 24, 12);
      core = FakeCore();
      files = MemoryFiles();
      await Workspace(
        core,
        files,
        FakeOut(),
      ).add([XFile.fromData(Uint8List(40), name: 'a.bin', path: 'a.bin')]);
    });

    test('waits for charging, an unmetered network and two idle minutes', () async {
      for (final d in [const FakeDevice(false, true), const FakeDevice(true, false)]) {
        final w = make(d);
        now = now.add(const Duration(minutes: 5));
        expect(await w.recompactNow(), 0);
      }
      final w = make(const FakeDevice(true, true));
      now = now.add(const Duration(seconds: 119));
      expect(await w.recompactNow(), 0);
      expect(core.tried, isEmpty);
    });

    test('rewrites what the core hands back and reports each kept', () async {
      final w = make(const FakeDevice(true, true));
      now = now.add(const Duration(minutes: 3));
      final pieces = await core.files();
      expect(pieces, hasLength(greaterThan(1)));
      expect(await w.recompactNow(), pieces.length);
      expect(core.keptAfterRecompaction, pieces);
      expect(files.files.keys, unorderedEquals(pieces));
      // Input resets the idle count: nothing more until it is idle again.
      core.tried.clear();
      w.touch();
      expect(await w.recompactNow(), 0);
    });

    test('a missing remote-only piece does not block the pieces this device holds', () async {
      final w = make(const FakeDevice(true, true));
      now = now.add(const Duration(minutes: 3));
      final pieces = await core.files();
      files.files.remove(pieces.first);
      expect(await w.recompactNow(), pieces.length - 1);
      expect(core.keptAfterRecompaction, pieces.skip(1));
    });

    test('a durable hosted rewrite repairs a missing piece before reporting it', () async {
      final w = make(const FakeDevice(true, true));
      now = now.add(const Duration(minutes: 3));
      final pieces = await core.files();
      final repair = Uint8List.fromList([7, 8, 9]);
      core.durableRecompactions[pieces.first] = repair;
      files.files.remove(pieces.first);

      expect(await w.recompactNow(), pieces.length);
      expect(files.files[pieces.first], repair);
      expect(core.keptAfterRecompaction, pieces);
    });

    test('a device that can\'t tell never recompacts', () async {
      final w = make(const UnknownDevice());
      now = now.add(const Duration(hours: 1));
      expect(await w.recompactNow(), 0);
    });
  });

  test('a JPEG kept as JPEG XL is read whole through the core', () async {
    final core = FakeCore()..canTransform = true;
    final w = Workspace(core, MemoryFiles(), FakeOut());
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);
    await w.add([XFile.fromData(jpeg, name: 'a.jpg', path: 'a.jpg')]);
    await w.refresh();
    final item = w.items.single;
    expect(item.transform, 'jpeg_jxl');
    expect(await w.whole(item), jpeg);
    expect(core.originals, [item.id]);
  });

  testWidgets('a kept library shows no warning', (tester) async {
    await pumpApp(tester, kept: true);
    await tester.tap(find.text(LibraryCommon.settings.en).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('not-kept')), findsNothing);
  });

  test('a transient sealed-file delete failure is retried before deletion completes', () async {
    final core = FakeCore();
    final files = MemoryFiles();
    final w = Workspace(core, files, FakeOut());
    await w.add([XFile.fromData(Uint8List.fromList(text('secret')), name: 'a.txt', path: 'a.txt')]);
    await w.refresh();
    final item = w.items.single;
    await w.delete(item);
    files.failNextDelete = true;

    await w.deleteForever(item.id);

    expect(files.files, isEmpty);
  });

  test('a lasting sealed-file delete failure is honest and maintenance recovers it', () async {
    final core = FakeCore();
    final files = MemoryFiles();
    final w = Workspace(core, files, FakeOut());
    await w.add([XFile.fromData(Uint8List.fromList(text('secret')), name: 'a.txt', path: 'a.txt')]);
    await w.refresh();
    final item = w.items.single;
    await w.delete(item);
    files.blockedDeletes.addAll(files.files.keys);

    await expectLater(w.deleteForever(item.id), throwsA(isA<ShelfFileDeleteFailure>()));
    expect(files.files, isNotEmpty);
    expect(w.fileCleanupFailed, isTrue);

    await w.load();
    expect(files.files, isNotEmpty);
    expect(w.fileCleanupFailed, isTrue);

    files.blockedDeletes.clear();
    await w.load();
    expect(files.files, isEmpty);
    expect(w.fileCleanupFailed, isFalse);
  });

  test('a file no item owns is removed on open, and a kept one stays', () async {
    final core = FakeCore();
    final files = MemoryFiles();
    final w = Workspace(core, files, FakeOut());
    await w.add([XFile.fromData(Uint8List.fromList(text('kept')), name: 'a.txt', path: 'a.txt')]);
    // An import the app was closed in the middle of.
    await files.put('half-written.chunk', Uint8List(10));
    await Workspace(core, files, FakeOut()).load();
    expect(files.files.keys, ['item-1-0.piece']);
  });

  test('hosted object sync carries only the sealed chunks the core names', () async {
    final core = FakeCore()
      ..hostedCommits = 2
      ..hostedJobs = [
        const LibraryHostedUpload(itemId: 'item-1', chunks: ['a.chunk', 'missing.chunk']),
      ];
    final files = MemoryFiles();
    final bytes = Uint8List.fromList([1, 2, 3]);
    await files.put('a.chunk', bytes);
    final w = Workspace(core, files, FakeOut());

    expect(await w.hostedObjectSync(), 2);
    expect(core.hostedPuts.keys, ['a.chunk']);
    expect(core.hostedPuts['a.chunk'], bytes);
  });

  test('hosted object sync completes a missing chunk already ledgered by another device', () async {
    final core = FakeCore()
      ..hostedCommits = 1
      ..hostedObjects['missing.chunk'] = Uint8List.fromList([9])
      ..hostedJobs = [
        const LibraryHostedUpload(itemId: 'item-1', chunks: ['missing.chunk']),
      ];
    final w = Workspace(core, MemoryFiles(), FakeOut());

    final pass = await w.hostedSync();

    expect(pass.complete, isTrue);
    expect(core.hostedPuts, isEmpty);
    expect(core.hostedCalls, ['uploads', 'present:missing.chunk', 'commit', 'metadata', 'uploads']);
  });

  test('a large hosted upload waits on a metered network without blocking a small item', () async {
    final core = FakeCore()
      ..hostedLargeItems.add('item-large')
      ..hostedJobs = [
        const LibraryHostedUpload(itemId: 'item-large', chunks: ['large.chunk']),
        const LibraryHostedUpload(itemId: 'item-small', chunks: ['small.chunk']),
      ];
    final files = MemoryFiles();
    await files.put('large.chunk', Uint8List.fromList([1]));
    await files.put('small.chunk', Uint8List.fromList([2]));
    final w = Workspace(core, files, FakeOut(), device: const FakeDevice(true, false));

    final pass = await w.hostedSync();

    expect(core.hostedPuts.keys, ['small.chunk']);
    expect(pass.complete, isFalse);
    expect(w.hostedLargeUploadsWaiting, isTrue);
  });

  test('a deferred large hosted upload retries when the network becomes unmetered', () async {
    final core = FakeCore()
      ..hostedLargeItems.add('item-large')
      ..hostedJobs = [
        const LibraryHostedUpload(itemId: 'item-large', chunks: ['large.chunk']),
      ];
    final files = MemoryFiles();
    await files.put('large.chunk', Uint8List.fromList([1]));
    final device = MutableDevice();
    final w = Workspace(core, files, FakeOut(), device: device);

    expect((await w.hostedSync()).complete, isFalse);
    expect(core.hostedPuts, isEmpty);
    device.unmeteredAnswer = true;
    await w.retryHostedLargeUploads();

    expect(core.hostedPuts.keys, ['large.chunk']);
    expect(w.hostedLargeUploadsWaiting, isFalse);
  });

  test('one hosted pass commits object transfer before metadata sync', () async {
    final core = FakeCore()
      ..hostedCommits = 1
      ..hostedJobs = [
        const LibraryHostedUpload(itemId: 'item-1', chunks: ['a.chunk']),
      ];
    final bytes = Uint8List.fromList([1, 2, 3]);
    final files = MemoryFiles();
    await files.put('a.chunk', bytes);
    final w = Workspace(core, files, FakeOut());

    final pass = await w.hostedSync();

    expect(pass.metadata, const LibraryMetadataSync(pulled: 0, pushed: 0, conflicts: 0));
    expect(pass.objects, 1);
    expect(pass.complete, isTrue);
    expect(core.hostedCalls, ['uploads', 'put:a.chunk', 'commit', 'metadata', 'uploads']);
  });

  test('hosted chunk download writes then confirms the bytes actually stored', () async {
    final bytes = Uint8List.fromList([4, 5, 6]);
    final core = FakeCore()..hostedObjects['a.chunk'] = bytes;
    final files = MemoryFiles();
    final w = Workspace(core, files, FakeOut());

    await w.hostedChunkDownload('item-1', 'a.chunk');
    expect(files.files['a.chunk'], bytes);
    expect(core.hostedDownloaded['a.chunk'], bytes);
  });

  test('a missing hosted sealed chunk is repaired before the item opens', () async {
    final core = FakeCore();
    final files = MemoryFiles();
    final w = Workspace(core, files, FakeOut());
    final plain = Uint8List.fromList(text('hosted repair'));
    await w.add([XFile.fromData(plain, name: 'a.txt', path: 'a.txt')]);
    await w.refresh();
    final item = w.items.single;
    final piece = (await core.pieces(item.id)).single;
    final sealed = files.files[piece.file]!;
    core.hostedObjects[piece.file] = sealed;
    files.files.remove(piece.file);
    await core.setPlace(item.id, 'synced');
    await w.refresh();

    expect(await w.whole(w.items.single), plain);
    expect(files.files[piece.file], sealed);
    expect(core.hostedDownloaded[piece.file], sealed);
  });

  test(
    'taking a hosted item back downloads every missing piece before the place changes',
    () async {
      final core = FakeCore();
      final files = MemoryFiles();
      final w = Workspace(core, files, FakeOut());
      final plain = Uint8List(40);
      await w.add([XFile.fromData(plain, name: 'a.bin', path: 'a.bin')]);
      await w.refresh();
      final item = w.items.single;
      final pieces = await core.pieces(item.id);
      expect(pieces.length, greaterThan(1));
      for (final piece in pieces) {
        core.hostedObjects[piece.file] = files.files[piece.file]!;
      }
      files.files.clear();
      await core.setPlace(item.id, 'synced');
      await w.refresh();

      final moved = await w.setPlace(w.items.single, 'device');

      expect(moved.place, 'device');
      expect(files.files.keys, unorderedEquals(pieces.map((p) => p.file)));
      expect(core.hostedDownloaded.keys, unorderedEquals(pieces.map((p) => p.file)));
    },
  );

  group('your own storage (ADR-0028, decision 14)', () {
    /// The pushed screen's own list: its `Scaffold`'s outermost
    /// `Scrollable` — each `TextField` has an inner one too, unmounted
    /// when it scrolls out, so `.last` isn't stable.
    Finder screenList() =>
        find.descendant(of: find.byType(Scaffold).last, matching: find.byType(Scrollable)).first;

    /// Scrolls the pushed screen's list until [key] shows — below the
    /// fold most often, above once the list was scrolled down.
    Future<void> scrollTo(WidgetTester tester, String key) async {
      final f = find.byKey(ValueKey(key));
      if (f.evaluate().isEmpty) {
        for (final delta in [200.0, -400.0, 200.0]) {
          try {
            await tester.scrollUntilVisible(f, delta, scrollable: screenList(), maxScrolls: 12);
          } on StateError {
            // It wasn't that way.
          }
          if (f.evaluate().isNotEmpty) break;
        }
      }
      await tester.ensureVisible(f.first);
      await tester.pumpAndSettle();
    }

    /// A field on the own screen, filled, scrolled into view first.
    Future<void> fill(WidgetTester tester, String key, String value) async {
      await scrollTo(tester, key);
      await tester.enterText(find.byKey(ValueKey(key)), value);
      await tester.pumpAndSettle();
    }

    /// A button on the own screen, pressed, scrolled into view first.
    Future<void> press(WidgetTester tester, String key) async {
      await scrollTo(tester, key);
      await tester.tap(find.byKey(ValueKey(key)).first);
      await tester.pumpAndSettle();
    }

    /// [text] is found once, scrolling the screen's list if it isn't
    /// built yet.
    Future<void> see(WidgetTester tester, String text) async {
      var f = find.text(text);
      if (f.evaluate().isEmpty) {
        for (final delta in [200.0, -400.0, 200.0]) {
          try {
            await tester.scrollUntilVisible(f, delta, scrollable: screenList(), maxScrolls: 12);
          } on StateError {
            // It wasn't that way.
          }
          if (find.text(text).evaluate().isNotEmpty) break;
        }
        f = find.text(text);
      }
      expect(f, findsOneWidget);
    }

    testWidgets('is set up, tested and forgotten from settings', (tester) async {
      final p = await pumpApp(tester, files: [('a.txt', text('hello'))]);
      await tester.tap(find.text(LibraryCommon.settings.en).last);
      await tester.pumpAndSettle();
      await tap(tester, 'own-storage');
      await see(tester, LibraryCommon.ownIntro.en);
      // A refused address is worded plainly.
      await fill(tester, 'own-url', 'ftp://example.com');
      await press(tester, 'own-save');
      await see(tester, LibraryRules.rejected['bad_address']!.en);
      // http:// only reaches a server on the person's own network.
      await fill(tester, 'own-url', 'http://203.0.113.9:9000');
      await fill(tester, 'own-bucket', 'shelf');
      await fill(tester, 'own-key-id', 'AKID');
      await fill(tester, 'own-secret', 'secret');
      await press(tester, 'own-save');
      await see(tester, LibraryRules.rejected['not_private']!.en);
      // A good setup saves and tests.
      await fill(tester, 'own-url', 'http://192.168.1.20:9000');
      await press(tester, 'own-test');
      await see(tester, LibraryCommon.ownTestOk.en);
      expect(p.workspace.own?.url, 'http://192.168.1.20:9000');
      // The item added before the server existed stays on the device.
      expect(p.workspace.items.single.place, 'device');
      // Syncing sends nothing yet, and says so.
      await press(tester, 'own-sync-now');
      await see(tester, '0 sent · 0 received · 0 removed');
      // Forgetting asks once, then the screen closes back to settings.
      await press(tester, 'own-forget');
      await tap(tester, 'confirm-yes');
      expect(p.workspace.own, isNull);
      expect(find.text(LibraryCommon.ownStorageHint.en), findsOneWidget);
    });

    testWidgets('the same screen reads in French', (tester) async {
      final p = await pumpApp(tester, french: true);
      await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', true);
      await tester.tap(find.text(LibraryCommon.settings.fr).last);
      await tester.pumpAndSettle();
      expect(find.text(LibraryCommon.ownStorage.fr), findsWidgets);
      await tap(tester, 'own-storage');
      expect(find.text(LibraryCommon.ownIntroWeb.fr), findsNothing);
      await see(tester, LibraryCommon.ownIntro.fr);
      // The kept key isn't read back; the field only offers to change it.
      await scrollTo(tester, 'own-secret');
      final kept = find.text(LibraryCommon.ownSecretKept.fr);
      expect(kept, findsOneWidget);
      expect(tester.getSize(kept).height, greaterThan(30));
      await scrollTo(tester, 'own-test');
      expect(find.text(LibraryCommon.ownTest.fr), findsOneWidget);
      await scrollTo(tester, 'own-forget');
      expect(find.text(LibraryCommon.ownForget.fr), findsOneWidget);
    });

    testWidgets('an item moves to your server and back', (tester) async {
      final p = await pumpApp(tester, files: [('a.txt', text('hello'))]);
      await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', false);
      await tester.pumpAndSettle();
      await tap(tester, 'item-item-1');
      await tester.scrollUntilVisible(
        find.text(LibraryShelf.keptDevice.en),
        200,
        scrollable: screenScrollable(),
      );
      // No move until a server is set up — but it is, so it offers.
      await tap(tester, 'move-place');
      expect(find.text(LibraryShelf.keptOwn.en), findsOneWidget);
      // Its sealed pieces went to the server on the sync the move ran.
      expect(p.core.sent.keys, ['item-1-0.piece']);
      // A piece the device no longer holds comes back from the server.
      p.files.files.remove('item-1-0.piece');
      await tap(tester, 'open');
      expect(find.text('hello'), findsOneWidget);
      await back(tester);
      // Even with the copy dropped again after reading, taking the item
      // back downloads it before the server is told to forget it.
      p.files.files.remove('item-1-0.piece');
      await tap(tester, 'move-place');
      expect(find.text(LibraryShelf.keptDevice.en), findsOneWidget);
      // Taking it back first brought the sealed piece home: the server
      // forgetting it can never strand the only copy.
      expect(p.files.files.keys, contains('item-1-0.piece'));
    });

    testWidgets('new files go to your server once it asks for that', (tester) async {
      final p = await pumpApp(tester);
      await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', true);
      await p.workspace.add([
        XFile.fromData(Uint8List.fromList(text('sent later')), name: 'b.txt', path: 'b.txt'),
      ]);
      await tester.pumpAndSettle();
      expect(p.workspace.items.single.place, 'own');
      // The quiet pass after adding sent its piece.
      expect(p.core.sent.keys, contains('item-1-0.piece'));
    });

    testWidgets('a server refusal on sync is worded plainly', (tester) async {
      final p = await pumpApp(tester);
      await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', false);
      await tester.tap(find.text(LibraryCommon.settings.en).last);
      await tester.pumpAndSettle();
      await tap(tester, 'own-storage');
      p.core.rejected = 'no_space';
      await press(tester, 'own-sync-now');
      await see(tester, LibraryRules.rejected['no_space']!.en);
    });
  });

  test('backup failures use backup meanings, not item or key meanings', () {
    final changed = backupFailureWords(
      const Failure(kind: FailureKind.invalidShelf, code: 'backup_changed'),
    );
    expect(changed.en, contains('original location'));
    expect(changed.fr, contains('emplacement d’origine'));
  });

  test('a full hosted allowance is worded without promising instant cleanup', () {
    final words = failureWords(const Failure(kind: FailureKind.rejected, code: 'quota_exceeded'));
    expect(words.en, contains('synced library is full'));
    expect(words.en, contains('on this device only'));
    expect(words.fr, contains('bibliothèque synchronisée est pleine'));
    expect(words.fr, contains('seulement sur cet appareil'));
  });

  test('a different hosted account is refused without threatening this library', () {
    final words = failureWords(
      const Failure(kind: FailureKind.rejected, code: 'different_account'),
    );
    expect(words.en, contains('Nothing was erased or changed'));
    expect(words.fr, contains('Rien n’a été effacé ni modifié'));
  });

  test('sizes and times read the person\'s way', () {
    expect(formatBytes(999, french: false), '999 B');
    expect(formatBytes(12400000000, french: false), '12.4 GB');
    expect(formatBytes(12400000000, french: true), '12,4 Go');
    expect(formatBytes(183210477, french: true), '183 Mo');
    expect(formatClock(const Duration(seconds: 245)), '4:05');
    expect(formatClock(const Duration(hours: 1, minutes: 2, seconds: 9)), '1:02:09');
  });

  group('object-only backup and first-run restore', () {
    Future<void> openBackup(WidgetTester tester, {bool french = false}) async {
      await tester.tap(find.text(w(LibraryCommon.settings, french: french)).last);
      await tester.pumpAndSettle();
      await tapFound(tester, find.byKey(const ValueKey('backup')));
    }

    testWidgets('publishes an exact resumable backup and lists it from settings', (tester) async {
      final p = await pumpApp(tester, files: [('a.txt', text('hello')), ('b.txt', text('world'))]);
      await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', true);
      p.core.backupPartSize = 4;
      await tester.pumpAndSettle();
      await openBackup(tester);
      expect(find.text(LibraryCommon.backupBody.en), findsOneWidget);
      expect(find.text(LibraryCommon.backupNone.en), findsOneWidget);
      expect(p.core.backupSweeps, 1);
      await tap(tester, 'backup-now');
      expect(p.core.backupInfos, hasLength(1));
      expect(p.core.backupVaultPuts, [0]);
      expect(
        p.core.backupFilePuts.keys,
        unorderedEquals([
          'item-1-0.piece/0',
          'item-1-0.piece/1',
          'item-2-0.piece/0',
          'item-2-0.piece/1',
        ]),
      );
      expect(p.core.backupFilePuts['item-1-0.piece/0'], text('hell'));
      expect(p.core.backupFilePuts['item-1-0.piece/1'], text('o'));
      expect(p.core.backupFilePuts['item-2-0.piece/0'], text('worl'));
      expect(p.core.backupFilePuts['item-2-0.piece/1'], text('d'));
      expect(p.workspace.backupJob, isNull);
      expect(find.text(LibraryCommon.backupNone.en), findsNothing);
      expect(find.byKey(const ValueKey('backup-b-test')), findsOneWidget);
      expect(find.textContaining('128 B'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an interrupted backup does not block opening and resumes honestly', (
      tester,
    ) async {
      final p = await pumpApp(
        tester,
        backupActive: true,
        files: [('a.txt', text('hello')), ('b.txt', text('world'))],
      );
      expect(p.workspace.backupJob?.id, 'b-test');
      expect(p.workspace.backupTotalParts, 1);
      await openBackup(tester);
      expect(find.text(LibraryCommon.backupResume.en), findsOneWidget);
      expect(find.textContaining('0 of 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancelling an incomplete backup asks once and clears it', (tester) async {
      final p = await pumpApp(tester, backupActive: true);
      await openBackup(tester);
      await tap(tester, 'backup-cancel');
      expect(find.text(LibraryCommon.backupCancelBody.en), findsOneWidget);
      await tap(tester, 'confirm-yes');
      expect(p.core.backupCancelled, ['b-test']);
      expect(p.workspace.backupJob, isNull);
      expect(find.text(LibraryCommon.backupNow.en), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a backup load failure stays visible', (tester) async {
      const small = Size(390, 500);
      final p = await pumpApp(tester, size: small);
      await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', true);
      p.core.backupListFails = true;
      await tester.pumpAndSettle();
      await openBackup(tester);
      final error = find.byKey(const ValueKey('backup-error'));
      expect(error, findsOneWidget);
      final rect = tester.getRect(error);
      expect(rect.top >= 0, isTrue);
      expect(rect.bottom <= small.height, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an upload failure stays visible from deep in backup history', (tester) async {
      const small = Size(390, 500);
      final p = await pumpApp(tester, size: small, files: [('a.txt', text('hello'))]);
      addTearDown(() {
        if (!p.core.backupVaultRelease.isCompleted) p.core.backupVaultRelease.complete();
      });
      await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', true);
      for (var index = 0; index < 20; index++) {
        p.core.backupInfos.add(
          BackupInfo(
            id: 'b-history-$index',
            createdAt: '2026-12-27T12:00:00Z',
            files: 1,
            bytes: 128,
          ),
        );
      }
      p.core.backupVaultWaits = true;
      await tester.pumpAndSettle();
      await openBackup(tester);
      await reveal(tester, find.byKey(const ValueKey('backup-now')));
      await tester.tap(find.byKey(const ValueKey('backup-now')));
      await tester.pump();
      await reveal(tester, find.byKey(const ValueKey('backup-b-history-19')));
      final beforeFailure = tester.state<ScrollableState>(screenScrollable()).position.pixels;
      expect(beforeFailure, greaterThan(0));
      p.core.backupVaultFails = true;
      p.core.backupVaultRelease.complete();
      await tester.pumpAndSettle();
      final afterFailure = tester.state<ScrollableState>(screenScrollable()).position.pixels;
      expect(afterFailure, closeTo(beforeFailure, 0.1));
      final error = find.byKey(const ValueKey('backup-error'));
      expect(error, findsOneWidget);
      expect(find.ancestor(of: error, matching: find.byType(CopyableText)), findsOneWidget);
      final rect = tester.getRect(error);
      expect(rect.top >= 0, isTrue);
      expect(rect.bottom <= small.height, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a cleanup failure does not hide complete backups', (tester) async {
      final p = await pumpApp(tester);
      await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', true);
      p.core.backupInfos.add(
        const BackupInfo(id: 'b-test', createdAt: '2026-12-27T12:00:00Z', files: 1, bytes: 128),
      );
      p.core.backupSweepFails = true;
      await tester.pumpAndSettle();
      await openBackup(tester);
      expect(p.core.backupSweeps, 1);
      expect(find.byKey(const ValueKey('backup-b-test')), findsOneWidget);
      expect(find.byKey(const ValueKey('backup-error')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the backup screen reads in French dark mode on a laptop', (tester) async {
      final p = await pumpApp(
        tester,
        size: laptop,
        french: true,
        theme: ThemeMode.dark,
        files: [('a.txt', text('hello'))],
      );
      await p.workspace.ownSave('https://minio.example.com', 'shelf', '', '', 'K', 's', true);
      await tester.pumpAndSettle();
      await openBackup(tester, french: true);
      expect(find.text(LibraryCommon.backupBody.fr), findsOneWidget);
      expect(find.text(LibraryCommon.backupNone.fr), findsOneWidget);
      expect(find.text(LibraryCommon.backupNow.fr), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    Future<(FakeFirstRunRestore, bool Function())> pumpFirstRun(
      WidgetTester tester, {
      bool french = false,
      ThemeMode theme = ThemeMode.light,
      Size size = phone,
      PortablePairing? portable,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fake = FakeFirstRunRestore();
      var released = false;
      final core = FakeCore()..agentChosen = true;
      final workspace = Workspace(core, MemoryFiles(), FakeOut())..touch();
      await workspace.load();
      final boot = Completer<Workspace>();
      final prefs = Prefs(
        locale: french ? supportedLocales.last : supportedLocales.first,
        themeMode: theme,
      );
      await tester.pumpWidget(
        LibraryApp(
          boot: boot.future,
          firstRunRestore: fake,
          firstRunReady: () {
            released = true;
            if (!boot.isCompleted) boot.complete(workspace);
          },
          prefs: prefs,
          portable: portable,
        ),
      );
      await tester.pumpAndSettle();
      return (fake, () => released);
    }

    testWidgets('first run starts empty without waiting for backup access', (tester) async {
      final (_, released) = await pumpFirstRun(tester);
      expect(find.text(LibraryCommon.firstRunBody.en), findsOneWidget);
      await tap(tester, 'first-start-empty');
      expect(released(), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a first-run backup-access failure is scrolled into view', (tester) async {
      const small = Size(390, 500);
      final (fake, _) = await pumpFirstRun(tester, size: small);
      fake.failBackups = true;
      await tap(tester, 'first-restore');
      await tester.enterText(find.byKey(const ValueKey('first-recovery-code')), 'code');
      await tester.enterText(
        find.byKey(const ValueKey('first-own-url')),
        'https://minio.example.com',
      );
      await tester.enterText(find.byKey(const ValueKey('first-own-bucket')), 'shelf');
      await tester.enterText(find.byKey(const ValueKey('first-own-key-id')), 'K');
      await tester.enterText(find.byKey(const ValueKey('first-own-secret')), 's');
      await tap(tester, 'first-find-backups');
      expect(fake.backupsSeen, ['code']);
      final error = find.byKey(const ValueKey('first-run-error'));
      expect(error, findsOneWidget);
      final rect = tester.getRect(error);
      expect(rect.top >= 0, isTrue);
      expect(rect.bottom <= small.height, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduced motion makes first-run failure scrolling immediate', (tester) async {
      const small = Size(390, 500);
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final (fake, _) = await pumpFirstRun(tester, size: small);
      fake.failBackups = true;
      await tap(tester, 'first-restore');
      await tester.enterText(find.byKey(const ValueKey('first-recovery-code')), 'code');
      await tester.enterText(
        find.byKey(const ValueKey('first-own-url')),
        'https://minio.example.com',
      );
      await tester.enterText(find.byKey(const ValueKey('first-own-bucket')), 'shelf');
      await tester.enterText(find.byKey(const ValueKey('first-own-key-id')), 'K');
      await tester.enterText(find.byKey(const ValueKey('first-own-secret')), 's');
      await reveal(tester, find.byKey(const ValueKey('first-find-backups')));
      await tester.tap(find.byKey(const ValueKey('first-find-backups')));
      await tester.pump();
      await tester.pump();
      final position = tester.state<ScrollableState>(screenScrollable()).position;
      final immediate = position.pixels;
      await tester.pumpAndSettle();
      expect(position.pixels, immediate);
      expect(find.byKey(const ValueKey('first-run-error')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('first run finds and restores a backup in French dark mode', (tester) async {
      final (fake, released) = await pumpFirstRun(tester, french: true, theme: ThemeMode.dark);
      await tap(tester, 'first-restore');
      await tester.enterText(find.byKey(const ValueKey('first-recovery-code')), 'code');
      await tester.enterText(
        find.byKey(const ValueKey('first-own-url')),
        'https://minio.example.com',
      );
      await tester.enterText(find.byKey(const ValueKey('first-own-bucket')), 'shelf');
      await tester.enterText(find.byKey(const ValueKey('first-own-key-id')), 'K');
      await tester.enterText(find.byKey(const ValueKey('first-own-secret')), 's');
      await tap(tester, 'first-find-backups');
      expect(fake.backupsSeen, ['code']);
      await tap(tester, 'backup-backup-test');
      await tap(tester, 'first-restore-selected');
      expect(fake.restored, ['backup-test']);
      expect(released(), isTrue);
      expect(fake.access?.secret, 's');
      expect(tester.takeException(), isNull);
    });

    testWidgets('first run carries portable setup without writing the pairing secret', (
      tester,
    ) async {
      final endpointWrites = <String?>[];
      final portable = testPortablePairing(
        writeEndpoint: (endpoint) async => endpointWrites.add(endpoint),
      );
      final (_, released) = await pumpFirstRun(tester, portable: portable);
      await tap(tester, 'first-portable');
      expect(find.text(LibraryCommon.portableIntro.en), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('first-portable-endpoint')),
        'https://sync.example.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('first-pairing-code')),
        'DLP1-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA',
      );
      await tap(tester, 'first-pair-portable');
      expect(released(), isTrue);
      expect(endpointWrites, ['https://sync.example.com']);
      expect(portable.endpoint, 'https://sync.example.com');
      expect(portable.pairingSecret, 'DLP1-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA');
      expect(portable.deviceLabel, LibraryCommon.thisDevice.en);
      expect(endpointWrites.any((value) => value?.contains('DLP1-') ?? false), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an unusable portable endpoint is refused before the vault boot', (tester) async {
      final endpointWrites = <String?>[];
      final portable = testPortablePairing(
        writeEndpoint: (endpoint) async => endpointWrites.add(endpoint),
      );
      final (_, released) = await pumpFirstRun(tester, portable: portable);
      await tap(tester, 'first-portable');
      await tester.enterText(
        find.byKey(const ValueKey('first-portable-endpoint')),
        'http://sync.example',
      );
      await tester.enterText(
        find.byKey(const ValueKey('first-pairing-code')),
        'DLP1-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA',
      );
      await tap(tester, 'first-pair-portable');
      expect(find.text(LibraryCommon.portableEndpointInvalid.en), findsOneWidget);
      expect(endpointWrites, isEmpty);
      expect(released(), isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('portable encrypted sync pairing', () {
    const endpoint = 'https://sync.example.com';
    const code = 'DLP1-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA';

    test('first-run endpoint validation delegates to the core canonical form', () async {
      final inputs = <String>[];
      final portable = testPortablePairing(
        validateEndpoint: (input) async {
          inputs.add(input);
          return 'https://sync.example/library';
        },
      );
      await portable.begin(' HTTPS://SYNC.EXAMPLE/library/ ', code, LibraryCommon.thisDevice.en);
      expect(inputs, [' HTTPS://SYNC.EXAMPLE/library/ ']);
      expect(portable.endpoint, 'https://sync.example/library');
    });

    Future<void> openPortable(WidgetTester tester, {bool french = false}) async {
      await tester.tap(find.text(w(LibraryCommon.settings, french: french)).last);
      await tester.pumpAndSettle();
      await tap(tester, 'portable-sync');
    }

    for (final size in [phone, laptop]) {
      for (final french in [false, true]) {
        for (final theme in [ThemeMode.light, ThemeMode.dark]) {
          testWidgets('the portable setup reads: ${size == phone ? 'phone' : 'laptop'}, '
              '${french ? 'FR' : 'EN'}, ${theme.name}', (tester) async {
            final portable = testPortablePairing(endpoint: endpoint);
            await pumpApp(tester, size: size, french: french, theme: theme, portable: portable);
            await openPortable(tester, french: french);
            expect(find.text(w(LibraryCommon.portableIntro, french: french)), findsOneWidget);
            expect(find.text(endpoint), findsOneWidget);
            await reveal(tester, find.byKey(const ValueKey('portable-pairing-code')));
            expect(find.byKey(const ValueKey('portable-pairing-code')), findsOneWidget);
            await reveal(tester, find.byKey(const ValueKey('portable-device-label')));
            expect(find.byKey(const ValueKey('portable-device-label')), findsOneWidget);
            await reveal(tester, find.byKey(const ValueKey('portable-pair')));
            expect(find.byKey(const ValueKey('portable-pair')), findsOneWidget);
            expect(tester.takeException(), isNull);
          });
        }
      }
    }

    testWidgets('first-run setup opens the explicit finish step after the vault boots', (
      tester,
    ) async {
      final portable = testPortablePairing(endpoint: endpoint);
      await portable.begin(endpoint, code, LibraryCommon.thisDevice.en);
      await pumpApp(tester, portable: portable);
      expect(find.byKey(const ValueKey('portable-pairing-code')), findsOneWidget);
      await reveal(tester, find.byKey(const ValueKey('portable-pair')));
      expect(find.byKey(const ValueKey('portable-pair')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pairing stays separate from registration before finishing', (tester) async {
      final portable = testPortablePairing(endpoint: endpoint);
      final p = await pumpApp(tester, portable: portable);
      await openPortable(tester);
      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await tap(tester, 'portable-pair');
      expect(p.core.portablePairingCalls, [code]);
      expect(p.core.registrationCalls, 0);
      expect(portable.pairingSecret, isNull);
      expect(portable.deviceLabel, LibraryCommon.thisDevice.en);
      await reveal(tester, find.text(LibraryCommon.portablePending.en));
      expect(find.text(LibraryCommon.portablePending.en), findsOneWidget);

      await tap(tester, 'portable-pair');
      expect(p.core.portablePairingCalls, [code]);
      expect(p.core.registrationCalls, 1);
      expect(portable.deviceLabel, isNull);
      expect(find.text(LibraryCommon.portableOn.en), findsOneWidget);
      expect(find.byKey(const ValueKey('portable-error')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('portable pairing commits the vault between preparation and submission', () async {
      final core = FakeCore();
      var stepsAtFlush = <String>[];
      final workspace = Workspace(
        core,
        MemoryFiles(),
        FakeOut(),
        flushVault: () async => stepsAtFlush = List.of(core.portablePairingSteps),
      );
      await workspace.pairPortable(code);
      expect(stepsAtFlush, ['prepare']);
      expect(core.portablePairingSteps, ['prepare', 'finish']);
    });

    testWidgets('portable sync offers the large-upload choice without hosted sign-in', (
      tester,
    ) async {
      final portable = testPortablePairing(endpoint: endpoint);
      final p = await pumpApp(tester, portable: portable, syncUploads: true);
      await tester.tap(find.text(LibraryCommon.settings.en).last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('large-uploads-metered')), findsOneWidget);
      expect(p.core.largeUploadsOnMetered, isFalse);
      await tap(tester, 'large-uploads-metered');
      expect(p.core.largeUploadsOnMetered, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('endpoint correction is explicit and does not pair by itself', (tester) async {
      const corrected = 'https://sync-corrected.example.com';
      final endpointWrites = <String?>[];
      final portable = testPortablePairing(
        endpoint: endpoint,
        writeEndpoint: (value) async => endpointWrites.add(value),
      );
      final p = await pumpApp(tester, portable: portable);
      await openPortable(tester);
      await tap(tester, 'portable-correct-endpoint');
      expect(find.text(LibraryCommon.portableEndpointChangeBody.en), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('portable-endpoint-input')), corrected);
      await tap(tester, 'portable-use-endpoint');
      expect(p.core.portableEndpointReplacements, [corrected]);
      expect(endpointWrites, [corrected]);
      expect(portable.endpoint, corrected);
      expect(p.core.portablePairingCalls, isEmpty);
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('portable-pairing-code'))).enabled,
        isTrue,
      );
      expect(find.text(corrected), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an invalid corrected endpoint changes nothing', (tester) async {
      final endpointWrites = <String?>[];
      final portable = testPortablePairing(
        endpoint: endpoint,
        writeEndpoint: (value) async => endpointWrites.add(value),
      );
      final p = await pumpApp(tester, portable: portable);
      await openPortable(tester);
      await tap(tester, 'portable-correct-endpoint');
      await tester.enterText(
        find.byKey(const ValueKey('portable-endpoint-input')),
        'http://192.168.1.20:8787',
      );
      await tap(tester, 'portable-use-endpoint');
      expect(find.text(LibraryCommon.portableEndpointInvalid.en), findsOneWidget);
      expect(p.core.portableEndpointReplacements, isEmpty);
      expect(endpointWrites, isEmpty);
      expect(portable.endpoint, endpoint);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a refused pairing code is explained and nothing is registered', (tester) async {
      final portable = testPortablePairing(endpoint: endpoint);
      final p = await pumpApp(tester, portable: portable);
      p.core.portablePairingFailure = const Failure(
        kind: FailureKind.rejected,
        code: 'pairing_consumed',
      );
      await openPortable(tester);
      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await tap(tester, 'portable-pair');
      expect(find.text(LibraryCommon.portablePairingRefused.en), findsOneWidget);
      expect(p.core.registrationCalls, 0);
      expect(portable.pairingSecret, code);
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('portable-pairing-code'))).enabled,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an uncertain pairing attempt keeps its exact retry input locked', (tester) async {
      final portable = testPortablePairing(endpoint: endpoint);
      final p = await pumpApp(tester, portable: portable);
      p.core.portablePairingFailure = const Failure(kind: FailureKind.offline, code: '');
      await openPortable(tester);
      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await tap(tester, 'portable-pair');
      expect(portable.pairingSecret, code);
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('portable-pairing-code'))).enabled,
        isFalse,
      );

      p.core.portablePairingFailure = null;
      await tap(tester, 'portable-pair');
      expect(p.core.portablePairingCalls, [code, code]);
      expect(p.core.registrationCalls, 0);
      await reveal(tester, find.text(LibraryCommon.portablePending.en));
      expect(find.text(LibraryCommon.portablePending.en), findsOneWidget);

      await tap(tester, 'portable-pair');
      expect(p.core.registrationCalls, 1);
      expect(find.text(LibraryCommon.portableOn.en), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pending registration offers library-key adoption before finishing', (
      tester,
    ) async {
      final portable = testPortablePairing(endpoint: endpoint);
      await pumpApp(tester, portable: portable);
      await openPortable(tester);
      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await tap(tester, 'portable-pair');
      await tap(tester, 'portable-key-first');
      expect(find.text(LibraryCommon.aboutKey.en), findsOneWidget);
      expect(find.byKey(const ValueKey('use-recovery')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an interrupted registration retries exactly, without pairing again', (
      tester,
    ) async {
      final portable = testPortablePairing(endpoint: endpoint);
      final p = await pumpApp(tester, portable: portable);
      p.core.registrationFailures = 1;
      await openPortable(tester);
      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await tap(tester, 'portable-pair');
      await tap(tester, 'portable-pair');
      await reveal(tester, find.text(LibraryCommon.portablePending.en));
      expect(find.text(LibraryCommon.portablePending.en), findsOneWidget);
      expect(p.core.portablePairingCalls, [code]);
      expect(p.core.registrationCalls, 1);
      expect(portable.pairingSecret, isNull);
      expect(portable.deviceLabel, LibraryCommon.thisDevice.en);
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('portable-device-label'))).enabled,
        isFalse,
      );

      await tap(tester, 'portable-pair');
      expect(p.core.portablePairingCalls, [code]);
      expect(p.core.registrationCalls, 2);
      expect(p.core.deviceLabel, LibraryCommon.thisDevice.en);
      expect(find.text(LibraryCommon.portableOn.en), findsOneWidget);
      expect(p.core.hostedMetadataSyncs, 1);
      expect(p.core.hostedCalls, contains('metadata'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('active portable sync retries and manages endpoint devices', (tester) async {
      final portable = testPortablePairing(endpoint: endpoint);
      final p = await pumpApp(tester, portable: portable);
      p.core.hostedDeviceRows.add(
        const LibraryDevice(
          id: 'device-2',
          label: 'Ada’s tablet',
          registeredAt: '2026-12-18T00:00:00Z',
          revoked: false,
        ),
      );
      await openPortable(tester);
      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await tap(tester, 'portable-pair');
      await tap(tester, 'portable-pair');
      expect(find.text(LibraryCommon.portableOn.en), findsOneWidget);

      await reveal(tester, find.text(LibraryCommon.hostedDevicesTitle.en));
      await reveal(tester, find.byKey(const ValueKey('hosted-device-device-2')));
      expect(find.text('Ada’s tablet'), findsOneWidget);
      await tap(tester, 'revoke-device-device-2');
      expect(find.text(LibraryShelf.revokeDeviceBody.en), findsOneWidget);
      expect(find.textContaining('hosted storage'), findsNothing);
      expect(find.textContaining('sign-in'), findsNothing);
      await tap(tester, 'revoke-device-confirm');
      expect(p.core.revokeCalls, ['device-2']);
      expect(find.text(LibraryCommon.hostedDeviceRevoked.en), findsOneWidget);

      final before = p.core.hostedCalls.length;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await reveal(tester, find.byKey(const ValueKey('portable-sync-now')));
      await tap(tester, 'portable-sync-now');
      expect(p.core.hostedCalls.length, greaterThan(before));
      expect(find.text(LibraryCommon.hostedSyncDone.en), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('portable access loss uses pairing language', (tester) async {
      final portable = testPortablePairing(endpoint: endpoint);
      final p = await pumpApp(tester, portable: portable);
      await openPortable(tester);
      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await tap(tester, 'portable-pair');
      await tap(tester, 'portable-pair');
      expect(find.text(LibraryCommon.portableOn.en), findsOneWidget);

      p.core.hostedSyncFailure = const Failure(kind: FailureKind.signedOut, code: '');
      await reveal(tester, find.byKey(const ValueKey('portable-sync-now')));
      await tap(tester, 'portable-sync-now');
      expect(find.text(LibraryCommon.portableAccessEnded.en), findsOneWidget);
      expect(find.text(LibraryCommon.sessionEnded.en), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('endpoint recovery explains replacement pairing and hides endpoint correction', (
      tester,
    ) async {
      final portable = testPortablePairing(endpoint: endpoint);
      final p = await pumpApp(tester, portable: portable);
      await openPortable(tester);
      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await tap(tester, 'portable-pair');
      await tap(tester, 'portable-pair');
      expect(find.text(LibraryCommon.portableOn.en), findsOneWidget);

      p.core.email = null;
      await reveal(tester, find.byKey(const ValueKey('portable-sync-now')));
      await tap(tester, 'portable-sync-now');
      expect(find.text(LibraryCommon.portableRecoveryBody.en), findsOneWidget);
      expect(find.text(LibraryCommon.portableRenewal.en), findsOneWidget);
      expect(find.byKey(const ValueKey('portable-correct-endpoint')), findsNothing);
      expect(find.byKey(const ValueKey('portable-endpoint-input')), findsNothing);
      expect(find.byKey(const ValueKey('portable-use-endpoint')), findsNothing);
      await reveal(tester, find.byKey(const ValueKey('portable-pairing-code')));
      expect(find.byKey(const ValueKey('portable-pairing-code')), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await reveal(tester, find.byKey(const ValueKey('portable-pair')));
      await tap(tester, 'portable-pair');
      expect(p.core.portablePairingCalls, [code, code]);
      expect(find.text(LibraryCommon.portablePending.en), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('portable item placement uses endpoint-neutral sync language', (tester) async {
      final portable = testPortablePairing(endpoint: endpoint);
      await pumpApp(
        tester,
        portable: portable,
        files: [('letter.txt', text('The notary confirmed the estate.'))],
      );
      await openPortable(tester);
      await tester.enterText(find.byKey(const ValueKey('portable-pairing-code')), code);
      await tap(tester, 'portable-pair');
      await tap(tester, 'portable-pair');
      await back(tester);
      await tester.tap(find.text(LibraryCommon.library.en).last);
      await tester.pumpAndSettle();

      await tap(tester, 'item-item-1');
      await reveal(tester, find.byKey(const ValueKey('move-synced')));
      expect(find.text('Keep with Dutiva sync'), findsNothing);
      expect(find.text('Keep with encrypted sync'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Library’s help (ADR-0034)', () {
    for (final size in [phone, laptop]) {
      for (final french in [false, true]) {
        final name = '${size == phone ? 'phone' : 'laptop'}, ${french ? 'FR' : 'EN'}';

        testWidgets('asked once, then a copy is suggested, done on approval and undone: $name', (
          tester,
        ) async {
          final p = await pumpApp(
            tester,
            size: size,
            french: french,
            agentAsked: false,
            files: [
              ('report.txt', text('the same words')),
              ('report copy.txt', text('the same words')),
            ],
          );
          // Asked once, after the first file: three choices, none pushed.
          expect(find.byKey(const ValueKey('agent-question')), findsOneWidget);
          expect(find.text(w(AgentText.prepare, french: french)), findsOneWidget);
          expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
          await tap(tester, 'agent-choose-prepare');
          expect(find.byKey(const ValueKey('agent-question')), findsNothing);
          // The copy is suggested; nothing changed yet.
          expect(find.byKey(const ValueKey('agent-suggestions')), findsOneWidget);
          final copy = french
              ? 'Déplacer « report copy » dans Supprimés récemment?'
              : 'Move “report copy” to Recently deleted?';
          expect(find.textContaining(copy), findsOneWidget);
          expect((await p.core.item('item-2'))!.deletedAt, isNull);
          await tap(tester, 'approve-p-1');
          expect((await p.core.item('item-2'))!.deletedAt, isNotNull);
          expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
          // The log has it, with Undo; undoing brings the copy back.
          await tester.tap(find.text(w(LibraryCommon.settings, french: french)).last);
          await tester.pumpAndSettle();
          await tap(tester, 'agent-log');
          expect(find.text(w(AgentText.byYou, french: french)), findsOneWidget);
          await tap(tester, 'undo-p-1');
          expect((await p.core.item('item-2'))!.deletedAt, isNull);
          expect(find.text(w(AgentText.stateUndone, french: french)), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('“Just let me work” means no suggestions, and no switches to act', (tester) async {
      final p = await pumpApp(
        tester,
        agentAsked: false,
        files: [('a.txt', text('twin')), ('b.txt', text('twin'))],
      );
      await tap(tester, 'agent-choose-off');
      expect(p.core.agentLevel, 'off');
      expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
      await tester.tap(find.text(LibraryCommon.settings.en).last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('agent-log')),
        200,
        scrollable: screenScrollable(),
      );
      expect(find.byKey(const ValueKey('agent-act')), findsNothing);
      expect(find.byKey(const ValueKey('agent-look')), findsNothing);
    });

    testWidgets('“Help when I ask” looks only on Look now, and never acts', (tester) async {
      final p = await pumpApp(
        tester,
        agentAsked: false,
        files: [('a.txt', text('twin')), ('b.txt', text('twin'))],
      );
      await tap(tester, 'agent-choose-suggest');
      expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
      await tester.tap(find.text(LibraryCommon.settings.en).last);
      await tester.pumpAndSettle();
      // Acting without asking needs the level that prepares.
      await tapFound(tester, find.byKey(const ValueKey('agent-act')));
      expect(p.core.agentActs, isFalse);
      await tap(tester, 'agent-look');
      expect(find.text(AgentText.lookedOne.en), findsOneWidget);
      expect((await p.core.item('item-2'))!.deletedAt, isNull);
      expect(p.workspace.proposals, hasLength(1));
    });

    testWidgets('allowed to tidy without asking, it does and says so in the log', (tester) async {
      final p = await pumpApp(tester, agentAsked: false, files: [('a.txt', text('first'))]);
      await tap(tester, 'agent-choose-prepare');
      await tester.tap(find.text(LibraryCommon.settings.en).last);
      await tester.pumpAndSettle();
      await tap(tester, 'agent-act');
      expect(p.core.agentActs, isTrue);
      await p.workspace.add([
        XFile.fromData(Uint8List.fromList(text('first')), name: 'again.txt', path: 'again.txt'),
      ]);
      await tester.pumpAndSettle();
      expect((await p.core.item('item-2'))!.deletedAt, isNotNull);
      await tap(tester, 'agent-log');
      expect(find.text(AgentText.byRule.en), findsOneWidget);
      expect(find.byKey(const ValueKey('undo-p-1')), findsOneWidget);
    });

    testWidgets('declined, it isn’t suggested again; paused, nothing new comes', (tester) async {
      final p = await pumpApp(
        tester,
        agentAsked: false,
        files: [('a.txt', text('twin')), ('b.txt', text('twin'))],
      );
      await tap(tester, 'agent-choose-prepare');
      await tap(tester, 'decline-p-1');
      expect(
        find.text(AgentText.declined.en.replaceAll('{assistant}', LibraryAgent.assistant.en)),
        findsOneWidget,
      );
      await p.workspace.refresh();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
      await p.workspace.setAgentPaused(true);
      await p.workspace.add([
        XFile.fromData(Uint8List.fromList(text('other')), name: 'c.txt', path: 'c.txt'),
        XFile.fromData(Uint8List.fromList(text('other')), name: 'd.txt', path: 'd.txt'),
      ]);
      await tester.pumpAndSettle();
      expect(p.workspace.proposals, isEmpty);
    });
  });
}
