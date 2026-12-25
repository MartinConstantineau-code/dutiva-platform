// Browser cancellation for the shared-core own transport: no-op elsewhere.

import 'dart:async';
import 'dart:math';

import 'own_transport_cancel_stub.dart'
    if (dart.library.js_interop) 'own_transport_cancel_web.dart'
    as implementation;

final _cancelRandom = Random();
var _cancelSequence = 0;

/// A browser-local unique cancellation token. It is not a credential: its
/// only purpose is to name one active worker-transport request.
String nextOwnTransportCancelToken() {
  _cancelSequence += 1;
  final time = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final random = _cancelRandom.nextInt(0xffffffff).toRadixString(36);
  return 't$time-$_cancelSequence-$random';
}

/// Returns `source` with browser worker-transport cancellation tied to stream
/// cancellation. Rust cannot observe a closed web message port, so the web
/// implementation broadcasts this call's unique token to the transport worker.
Stream<T> withOwnTransportCancellation<T>(Stream<T> source, String cancelToken) {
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
      if (!finished) implementation.cancelOwnTransport(cancelToken);
      final cancelling = subscription?.cancel();
      if (cancelling != null) unawaited(cancelling);
    },
  );
  return out.stream;
}
