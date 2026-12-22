import 'dart:io';
import 'dart:typed_data';

import 'package:dutiva_files/dutiva_files.dart';
import 'package:flutter_test/flutter_test.dart';

int? posixMode(String path) {
  if (!Platform.isLinux && !Platform.isMacOS) return null;
  return FileStat.statSync(path).mode & 0x1ff;
}

void main() {
  test('string writes are exact and owner-only before replacement', () async {
    final dir = await Directory.systemTemp.createTemp('dutiva-files-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/export.json';

    final first = await writeOwnerOnlyString(path, '{"sensitive":true}', flush: true);
    expect(await File(first).readAsString(), '{"sensitive":true}');
    if (posixMode(path) case final mode?) expect(mode, 0x180);

    final loose = File(path);
    await Process.run('chmod', ['644', path]);
    final second = await writeOwnerOnlyString(
      path,
      '{"sensitive":false}',
      flush: true,
      replace: true,
    );
    expect(await File(second).readAsString(), '{"sensitive":false}');
    if (posixMode(path) case final mode?) expect(mode, 0x180);
    expect(loose.path, second);
  });

  test('byte writes are exact owner-only and leave no temporary sibling', () async {
    final dir = await Directory.systemTemp.createTemp('dutiva-files-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/chunk.part';

    await writeOwnerOnlyBytes(path, Uint8List.fromList([1, 2, 3, 250]), flush: true);
    expect(await File(path).readAsBytes(), [1, 2, 3, 250]);
    if (posixMode(path) case final mode?) expect(mode, 0x180);
    expect(await dir.list().where((entity) => entity.path.contains('.dutiva-')).length, 0);
  });

  test('stream writes are exact owner-only and publish only after the stream closes', () async {
    final dir = await Directory.systemTemp.createTemp('dutiva-files-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/plain-copy.txt';

    await writeOwnerOnlyStream(
      path,
      Stream.fromIterable([
        Uint8List.fromList('hello '.codeUnits),
        Uint8List.fromList('library'.codeUnits),
      ]),
    );

    expect(await File(path).readAsString(), 'hello library');
    if (posixMode(path) case final mode?) expect(mode, 0x180);
  });

  test('an existing name fails closed without replacement and keeps its bytes', () async {
    final dir = await Directory.systemTemp.createTemp('dutiva-files-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/chunk.part';
    await File(path).writeAsString('original');

    await expectLater(
      writeOwnerOnlyString(path, 'replacement'),
      throwsA(isA<FileSystemException>()),
    );
    expect(await File(path).readAsString(), 'original');
  });

  test('exclusive directory creation reports an existing directory without replacing it', () async {
    final dir = await Directory.systemTemp.createTemp('dutiva-files-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/exclusive';

    expect(await createOwnerOnlyDirectoryExclusive(path), isTrue);
    expect(await createOwnerOnlyDirectoryExclusive(path), isFalse);
    if (posixMode(path) case final mode?) expect(mode, 0x1c0);

    final file = File('${dir.path}/occupied');
    await file.writeAsBytes([1]);
    await expectLater(
      createOwnerOnlyDirectoryExclusive(file.path),
      throwsA(isA<OwnerOnlyFileFailure>()),
    );
    expect(await file.readAsBytes(), [1]);
  });

  test('directory creation is owner-only and a final link fails closed', () async {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    final dir = await Directory.systemTemp.createTemp('dutiva-files-');
    addTearDown(() => dir.delete(recursive: true));
    final created = '${dir.path}/private';

    await createOwnerOnlyDirectory(created);
    expect(posixMode(created), 0x1c0);

    final victim = Directory('${dir.path}/victim')..createSync();
    final link = Link('${dir.path}/redirect');
    await link.create(victim.path);
    await expectLater(createOwnerOnlyDirectory(link.path), throwsA(isA<OwnerOnlyFileFailure>()));
  });

  test('tightening helpers repair existing loose file and directory modes', () async {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    final dir = await Directory.systemTemp.createTemp('dutiva-files-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/existing.bin');
    await file.writeAsBytes([1]);
    await Process.run('chmod', ['755', dir.path]);
    await Process.run('chmod', ['644', file.path]);

    await makeDirectoryOwnerOnly(dir.path);
    await makeFileOwnerOnly(file.path);

    expect(posixMode(dir.path), 0x1c0);
    expect(posixMode(file.path), 0x180);
  });
}
