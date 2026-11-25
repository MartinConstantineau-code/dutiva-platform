import 'dart:js_interop';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:web/web.dart' as web;

import 'picked.dart';

/// The picked file's Blob, fetched once from its `blob:` address; a file
/// with no such address (made from bytes) is read as `XFile` reads it.
Future<PickedReader> pickedReader(XFile file) async {
  if (!file.path.startsWith('blob:')) return XFileReader(file);
  final response = await web.window.fetch(file.path.toJS).toDart;
  return _BlobReader(await response.blob().toDart);
}

class _BlobReader implements PickedReader {
  _BlobReader(this.blob);
  final web.Blob blob;

  @override
  Future<Uint8List> read(int start, int end) async {
    final buffer = await blob.slice(start, end).arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  }
}
