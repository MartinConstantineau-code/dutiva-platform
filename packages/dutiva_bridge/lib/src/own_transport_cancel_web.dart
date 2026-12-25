// The browser cannot report a closed message port back to the core's worker.
// The transport's nested worker therefore listens on this same-origin channel;
// cancelling one streamed turn broadcasts only that call's token and aborts
// the matching fetch without carrying any payload or credential.

import 'dart:js_interop';

@JS('BroadcastChannel')
extension type _BroadcastChannel._(JSObject _) implements JSObject {
  external factory _BroadcastChannel(String name);
  external void postMessage(JSString message);
  external void close();
}

/// Cancels the active worker-transport request with this exact token.
void cancelOwnTransport(String token) {
  final channel = _BroadcastChannel('dutiva-own-transport-cancel');
  channel.postMessage('cancel:$token'.toJS);
}
