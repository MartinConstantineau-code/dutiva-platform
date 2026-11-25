// Reading a picked file a range at a time. On the web, `XFile.openRead`
// fetches the whole file again for every range (cross_file 0.3.5), which
// turns a film's import into hundreds of full reads; here the browser's
// Blob is fetched once and sliced.

import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import 'picked_io.dart' if (dart.library.js_interop) 'picked_web.dart' as platform;

/// Ranges of one picked file.
abstract interface class PickedReader {
  /// The bytes from [start] up to [end].
  Future<Uint8List> read(int start, int end);
}

/// A reader for [file].
Future<PickedReader> pickedReader(XFile file) => platform.pickedReader(file);

/// `XFile.openRead`, a range at a time: a device's file, or a file made
/// from bytes (the tests').
class XFileReader implements PickedReader {
  XFileReader(this.file);
  final XFile file;

  @override
  Future<Uint8List> read(int start, int end) async {
    final b = BytesBuilder(copy: false);
    await for (final part in file.openRead(start, end)) {
      b.add(part);
    }
    return b.takeBytes();
  }
}
