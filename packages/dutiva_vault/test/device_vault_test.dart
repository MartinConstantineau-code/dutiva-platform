import 'dart:io';

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('device vault filenames are bare portable file names', () async {
    for (final bad in ['', '.', '..', 'a/b', r'a\b', 'foo.', 'con.db']) {
      await expectLater(deviceVaultPath(bad), throwsArgumentError);
    }
  });

  test('quarantine moves database and SQLite sidecars without replacing bytes', () async {
    final dir = await Directory.systemTemp.createTemp('dutiva-vault-quarantine');
    addTearDown(() => dir.delete(recursive: true));
    final db = '${dir.path}/product.db';
    await File(db).writeAsBytes([1, 2, 3]);
    await File('$db-wal').writeAsBytes([4]);
    await File('$db-shm').writeAsBytes([5]);
    await File('$db-journal').writeAsBytes([6]);

    await quarantineNativeVault(db);

    expect(FileSystemEntity.typeSync(db, followLinks: false), FileSystemEntityType.notFound);
    expect(FileSystemEntity.typeSync('$db-wal', followLinks: false), FileSystemEntityType.notFound);
    final quarantines = dir.listSync().whereType<Directory>().toList();
    expect(quarantines, hasLength(1));
    final moved = quarantines.single
        .listSync()
        .whereType<File>()
        .map((file) => file.path.split(Platform.pathSeparator).last)
        .toList();
    expect(
      moved,
      unorderedEquals(['product.db', 'product.db-wal', 'product.db-shm', 'product.db-journal']),
    );
    expect(await File('${quarantines.single.path}/product.db').readAsBytes(), [1, 2, 3]);
    expect(await File('${quarantines.single.path}/product.db-wal').readAsBytes(), [4]);
    expect(await File('${quarantines.single.path}/product.db-shm').readAsBytes(), [5]);
    expect(await File('${quarantines.single.path}/product.db-journal').readAsBytes(), [6]);
    if (Platform.isLinux || Platform.isMacOS) {
      expect(quarantines.single.statSync().mode & 0x1ff, 0x1c0);
    }
  });

  test('quarantine never replaces a prior quarantined copy', () async {
    final dir = await Directory.systemTemp.createTemp('dutiva-vault-quarantine-race');
    addTearDown(() => dir.delete(recursive: true));
    final db = '${dir.path}/product.db';
    await File(db).writeAsBytes([1]);
    await quarantineNativeVault(db);
    await File(db).writeAsBytes([2]);
    await quarantineNativeVault(db);

    final copies = <List<int>>[];
    for (final quarantine in dir.listSync().whereType<Directory>()) {
      copies.add(await File('${quarantine.path}/product.db').readAsBytes());
    }
    expect(
      copies,
      unorderedEquals([
        [1],
        [2],
      ]),
    );
  });

  testWidgets('device recovery requires confirmation and reports failure', (tester) async {
    var calls = 0;
    Future<void> reset() async {
      calls += 1;
      throw StateError('quarantine failed');
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: dutivaTheme(DutivaTokens.light, Brightness.light),
        locale: const Locale('en'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('en'), Locale('fr')],
        home: Scaffold(body: DeviceVaultRecoveryButton(reset: reset)),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.startFreshDeviceBody.en), findsOneWidget);
    await tester.tap(find.text(FrameText.cancel.en));
    await tester.pumpAndSettle();
    expect(calls, 0);

    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FrameText.startFreshDevice.en).last);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text(FrameText.startFreshDeviceFailed.en), findsOneWidget);
  });

  testWidgets('device recovery scope replaces a failed boot after quarantine', (tester) async {
    var boots = 0;
    Future<void> Function()? resetDeviceCopy;
    await tester.pumpWidget(
      DeviceVaultRecoveryScope<int>(
        boot: () async {
          boots += 1;
          if (boots == 1) throw StateError('store locked');
          return boots;
        },
        quarantine: () async {},
        builder: (boot, reset) {
          resetDeviceCopy = reset;
          return FutureBuilder<int>(
            future: boot,
            builder: (_, snap) => Text(
              snap.hasError ? 'failed' : 'boot ${snap.data}',
              textDirection: TextDirection.ltr,
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('failed'), findsOneWidget);

    await resetDeviceCopy!();
    await tester.pumpAndSettle();
    expect(boots, 2);
    expect(find.text('boot 2'), findsOneWidget);
  });

  testWidgets('device recovery scope reboots only after quarantine succeeds', (tester) async {
    var quarantined = false;
    var boots = 0;
    Future<void> Function() resetDeviceCopy = () async {};
    await tester.pumpWidget(
      DeviceVaultRecoveryScope<int>(
        boot: () async => ++boots,
        quarantine: () async {
          if (!quarantined) throw StateError('not yet');
        },
        builder: (boot, reset) {
          resetDeviceCopy = reset;
          return FutureBuilder<int>(
            future: boot,
            builder: (_, snap) => Text('boot ${snap.data}', textDirection: TextDirection.ltr),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('boot 1'), findsOneWidget);

    await expectLater(resetDeviceCopy(), throwsA(isA<StateError>()));
    await tester.pumpAndSettle();
    expect(boots, 1);

    quarantined = true;
    await resetDeviceCopy();
    await tester.pumpAndSettle();
    expect(boots, 2);
    expect(find.text('boot 2'), findsOneWidget);
  });
}
