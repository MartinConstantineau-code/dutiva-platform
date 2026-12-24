import 'dart:io';

import 'package:dutiva_wellness/your_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class FakePathProvider extends PathProviderPlatform {
  FakePathProvider(this.downloads);
  final String downloads;

  @override
  Future<String?> getDownloadsPath() async => downloads;
}

int? posixMode(String path) {
  if (!Platform.isLinux && !Platform.isMacOS) return null;
  return FileStat.statSync(path).mode & 0x1ff;
}

void main() {
  test('a Linux download copy is exact owner-only and replacement stays owner-only', () async {
    if (!Platform.isLinux) return;
    final dir = await Directory.systemTemp.createTemp('wellness-download-');
    addTearDown(() => dir.delete(recursive: true));
    final original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = FakePathProvider(dir.path);
    addTearDown(() => PathProviderPlatform.instance = original);

    const name = 'dutiva-wellness-export-test.json';
    final first = await shareExport('{"secret":true}', name, null);
    expect(first, '${dir.path}/$name');
    expect(await File(first!).readAsString(), '{"secret":true}');
    if (posixMode(first) case final mode?) expect(mode, 0x180);

    await Process.run('chmod', ['644', first]);
    final second = await shareExport('{"secret":false}', name, null);
    expect(second, first);
    expect(await File(second!).readAsString(), '{"secret":false}');
    if (posixMode(second) case final mode?) expect(mode, 0x180);
  });
}
