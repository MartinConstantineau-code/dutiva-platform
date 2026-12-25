import 'dart:io';

import 'package:dutiva_library/files_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

int? posixMode(String path) {
  if (!Platform.isLinux && !Platform.isMacOS) return null;
  return FileStat.statSync(path).mode & 0x1ff;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory support;
  late Directory temporary;

  setUp(() async {
    support = await Directory.systemTemp.createTemp('library-support-');
    temporary = await Directory.systemTemp.createTemp('library-tmp-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => switch (call.method) {
        'getApplicationSupportDirectory' => support.path,
        'getTemporaryDirectory' => temporary.path,
        _ => null,
      },
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    );
    await support.delete(recursive: true);
    await temporary.delete(recursive: true);
  });

  test('sealed writes are exact owner-only and an existing loose store is tightened', () async {
    final libraryDir = Directory('${support.path}/library')..createSync(recursive: true);
    final oldFile = File('${libraryDir.path}/old-chunk');
    await oldFile.writeAsBytes([9]);
    if (Platform.isLinux || Platform.isMacOS) {
      await Process.run('chmod', ['755', libraryDir.path]);
      await Process.run('chmod', ['644', oldFile.path]);
    }

    final files = shelfFiles();
    await files.put('new-chunk', Uint8List.fromList([1, 2, 3]));

    expect(await files.read('new-chunk', 0, 0), [1, 2, 3]);
    if (posixMode(libraryDir.path) case final mode?) expect(mode, 0x1c0);
    if (posixMode('${libraryDir.path}/new-chunk') case final mode?) expect(mode, 0x180);
    if (posixMode(oldFile.path) case final mode?) expect(mode, 0x180);
  });

  test('a plaintext viewer copy is exact owner-only in an owner-only cache', () async {
    final source = await plainOut().source(
      Stream.fromIterable([
        Uint8List.fromList('plain '.codeUnits),
        Uint8List.fromList('copy'.codeUnits),
      ]),
      'text/plain',
      'chapter one.txt',
    );
    final file = File.fromUri(source.uri);

    expect(await file.readAsString(), 'plain copy');
    if (posixMode(file.parent.path) case final mode?) expect(mode, 0x1c0);
    if (posixMode(file.path) case final mode?) expect(mode, 0x180);

    await source.dispose();
    expect(await file.exists(), isFalse);
  });
}
