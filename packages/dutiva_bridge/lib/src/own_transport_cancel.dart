// Browser cancellation for the shared-core own transport: no-op elsewhere.

import 'dart:async';

import 'own_transport_cancel_stub.dart'
    if (dart.library.js_interop) 'own_transport_cancel_web.dart'
    as implementation;

/// Returns `source` with browser own-model network cancellation tied to stream
/// cancellation. Rust cannot observe a closed web message port, so the web
/// implementation broadcasts only this operation kind to the transport worker.
Stream<T> withOwnTransportCancellation<T>(Stream<T> source, String kind) {
  late final StreamController<T> out;
  StreamSubscription<T>? subscription;
  var finished = false;
  out = StreamController<T>(
    onListen: () {
      subscription = source.listen(
        out.add,
        onError: out.addError,
        onDone: () {
          finished = true;
          out.close();
        },
      );
    },
    onPause: () => subscription?.pause(),
    onResume: () => subscription?.resume(),
    onCancel: () {
      if (!finished) implementation.cancelOwnTransport(kind);
      final cancelling = subscription?.cancel();
      if (cancelling != null) unawaited(cancelling);
    },
  );
  return out.stream;
}
