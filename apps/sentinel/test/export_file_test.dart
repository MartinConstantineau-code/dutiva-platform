import 'dart:io';

import 'package:dutiva_sentinel/settings.dart' show saveExport;
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

int posixMode(String path) => FileStat.statSync(path).mode & 0x1ff;

class SaveSelector extends FileSelectorPlatform {
  SaveSelector(this.path);
  final String path;

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async => FileSaveLocation(path);
}

void main() {
  test('a native export is exact owner-only and replacement stays owner-only', () async {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    final dir = await Directory.systemTemp.createTemp('sentinel-export-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/export.json';
    final before = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = SaveSelector(path);
    addTearDown(() => FileSelectorPlatform.instance = before);

    expect(await saveExport('export.json', '{"secret":true}'), isTrue);
    expect(await File(path).readAsString(), '{"secret":true}');
    expect(posixMode(path), 0x180);

    await Process.run('chmod', ['644', path]);
    expect(await saveExport('export.json', '{"secret":false}'), isTrue);
    expect(await File(path).readAsString(), '{"secret":false}');
    expect(posixMode(path), 0x180);
  });
}
