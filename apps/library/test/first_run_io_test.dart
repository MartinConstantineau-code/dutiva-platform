import 'dart:io';
import 'dart:typed_data';

import 'package:dutiva_bridge/library.dart';
import 'package:dutiva_library/first_run.dart';
import 'package:dutiva_library/first_run_io.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeRestoreReader implements BackupRestoreReader {
  FakeRestoreReader(this.partsByName);

  final Map<String, List<Uint8List>> partsByName;
  final events = <String>[];
  var failWrittenValidation = false;
  final _validations = <String, int>{};

  BackupManifest get shape => BackupManifest(
    v: 1,
    createdAt: '2026-12-27T12:00:00Z',
    storeKey: 'store',
    scrubbed: const ['hosted'],
    vault: const BackupPayload(
      len: 5,
      parts: [BackupPart(object: 'vault/00000000', len: 5, blake3: 'vault')],
    ),
    files: [
      for (final entry in partsByName.entries)
        BackupFile(
          name: entry.key,
          len: entry.value.fold(0, (sum, part) => sum + part.length),
          parts: [
            for (var index = 0; index < entry.value.length; index++)
              BackupPart(
                object: 'files/${entry.key}/${index.toString().padLeft(8, '0')}',
                len: entry.value[index].length,
                blake3: '${entry.key}:$index',
              ),
          ],
        ),
    ],
  );

  @override
  Future<List<BackupInfo>> list() async => const [];

  @override
  Future<BackupManifest> manifest(String backupId) async {
    events.add('manifest');
    return shape;
  }

  @override
  Future<Uint8List> restoreVault(String backupId) async {
    events.add('vault-download');
    return Uint8List.fromList('vault'.codeUnits);
  }

  @override
  Future<Uint8List> restoreFilePart(String backupId, String name, int index) async {
    events.add('download:$name:$index');
    return partsByName[name]![index];
  }

  @override
  Future<void> validateFilePart(String backupId, String name, int index, Uint8List bytes) async {
    events.add('validate:$name:$index');
    final key = '$name:$index';
    _validations[key] = (_validations[key] ?? 0) + 1;
    if (failWrittenValidation && _validations[key] == 1) {
      throw StateError('bad validation');
    }
  }
}

Uint8List bytes(String text) => Uint8List.fromList(text.codeUnits);

BackupAccess access() => const BackupAccess(
  url: 'https://objects.example.com',
  bucket: 'library',
  prefix: '',
  region: '',
  keyId: 'key',
  secret: 'secret',
);

void main() {
  test('restore writes sealed files completely before publishing the vault', () async {
    final dir = await Directory.systemTemp.createTemp('library-restore-test');
    addTearDown(() => dir.delete(recursive: true));
    final reader = FakeRestoreReader({
      'a.chunk': [bytes('hello '), bytes('world')],
    });
    final keys = <Uint8List>[];
    final vaults = <Uint8List>[];
    final restore = ioFirstRunRestoreForTest(
      readerFactory: (_, _) async => reader,
      keyDecoder: (_) async => Uint8List(32),
      supportDirectory: () async => dir,
      writeKey: (key) async {
        reader.events.add('write-key');
        keys.add(key);
      },
      writeVault: (vault) async {
        reader.events.add('publish-vault');
        vaults.add(vault);
      },
    );
    final progress = <int>[];
    await restore.restore('AAAA-BBBB-CCCC', access(), 'b-test', (done, total) {
      progress.add(done);
      progress.add(total);
    });

    final restored = File('${dir.path}/library/a.chunk');
    expect(await restored.readAsBytes(), bytes('hello world'));
    expect(keys, hasLength(1));
    expect(vaults.single, bytes('vault'));
    expect(reader.events.last, 'publish-vault');
    expect(
      reader.events.indexOf('write-key'),
      greaterThan(reader.events.indexOf('validate:a.chunk:1')),
    );
    expect(progress.last, 3);
  });

  test('restore reuses a complete valid interrupted file download', () async {
    final dir = await Directory.systemTemp.createTemp('library-restore-test');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/library').create(recursive: true);
    await File('${dir.path}/library/a.chunk').writeAsBytes(bytes('hello world'));
    final reader = FakeRestoreReader({
      'a.chunk': [bytes('hello '), bytes('world')],
    });
    final restore = ioFirstRunRestoreForTest(
      readerFactory: (_, _) async => reader,
      keyDecoder: (_) async => Uint8List(32),
      supportDirectory: () async => dir,
      writeKey: (_) async {},
      writeVault: (_) async {},
    );

    await restore.restore('AAAA-BBBB-CCCC', access(), 'b-test', (_, _) {});
    expect(reader.events.where((event) => event.startsWith('download:')), isEmpty);
    expect(reader.events.where((event) => event.startsWith('validate:')), hasLength(2));
  });

  test('restore replaces a damaged interrupted file download', () async {
    final dir = await Directory.systemTemp.createTemp('library-restore-test');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/library').create(recursive: true);
    await File('${dir.path}/library/a.chunk').writeAsBytes(bytes('damaged'));
    final reader = FakeRestoreReader({
      'a.chunk': [bytes('hello '), bytes('world')],
    });
    final restore = ioFirstRunRestoreForTest(
      readerFactory: (_, _) async => reader,
      keyDecoder: (_) async => Uint8List(32),
      supportDirectory: () async => dir,
      writeKey: (_) async {},
      writeVault: (_) async {},
    );

    await restore.restore('AAAA-BBBB-CCCC', access(), 'b-test', (_, _) {});
    expect(reader.events.where((event) => event.startsWith('download:')), hasLength(2));
    expect(await File('${dir.path}/library/a.chunk').readAsBytes(), bytes('hello world'));
  });

  test('a file unreadable after writing stops before key or vault publication', () async {
    final dir = await Directory.systemTemp.createTemp('library-restore-test');
    addTearDown(() => dir.delete(recursive: true));
    final reader = FakeRestoreReader({
      'a.chunk': [bytes('hello')],
    })..failWrittenValidation = true;
    final keys = <Uint8List>[];
    final vaults = <Uint8List>[];
    final restore = ioFirstRunRestoreForTest(
      readerFactory: (_, _) async => reader,
      keyDecoder: (_) async => Uint8List(32),
      supportDirectory: () async => dir,
      writeKey: (key) async => keys.add(key),
      writeVault: (vault) async => vaults.add(vault),
    );

    await expectLater(
      restore.restore('AAAA-BBBB-CCCC', access(), 'b-test', (_, _) {}),
      throwsStateError,
    );
    expect(keys, isEmpty);
    expect(vaults, isEmpty);
  });
}
