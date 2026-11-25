// Playing a film as a stream in a browser (ADR-0028, decision 6): Media
// Source Extensions fed with the fragments the core plans over the
// file's own index, each read and decrypted as it is needed. Nothing is
// written anywhere, and the file kept is never changed. Where the
// browser has no Media Source (or can't play the codecs), and on a
// device, there is no stream: the whole decrypted copy plays instead.

import 'dart:typed_data';

export 'stream_stub.dart' if (dart.library.js_interop) 'stream_web.dart';

/// A stream a player opens by its [uri]. Tell it where the player is
/// ([watch]) so it keeps the right part buffered, and dispose it on close.
abstract interface class Streamer {
  Uri get uri;
  void watch(Duration Function() position);
  Future<void> dispose();
}

/// What a stream is made of.
class StreamPlan {
  const StreamPlan({
    required this.mime,
    required this.init,
    required this.durationMs,
    required this.startsMs,
    required this.fragment,
  });

  final String mime;
  final Uint8List init;
  final int durationMs;
  final List<int> startsMs;

  /// Fragment `index`, ready to append.
  final Future<Uint8List> Function(int index) fragment;
}
