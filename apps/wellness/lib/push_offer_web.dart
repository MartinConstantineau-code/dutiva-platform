// The browser's push subscription (web/push.js), with the product's public
// VAPID key from the build (`--dart-define=VAPID_PUBLIC=...`, the web's
// VITE_VAPID_PUBLIC). Without a key, reminders aren't offered.

import 'dart:js_interop';

const _vapid = String.fromEnvironment('VAPID_PUBLIC');

@JS('dutivaPush')
external _Push? get _push;

extension type _Push(JSObject _) implements JSObject {
  external bool supported();
  external String permission();
  external JSPromise<JSArray<JSString>> subscribe(String vapid);
  external JSPromise<JSString> unsubscribe();
  external JSPromise<JSBoolean> subscribed();
}

/// Where reminders arrive: this browser's push subscription.
class PushOffer {
  const PushOffer();

  /// The build carries the product's push key (without one, reminders
  /// aren't offered at all: the server has nothing to send with).
  bool get configured => _vapid.isNotEmpty;

  /// This browser can receive reminders.
  bool get supported => _vapid.isNotEmpty && (_push?.supported() ?? false);

  /// The browser refused notifications for this site.
  bool get denied => _push?.permission() == 'denied';

  /// Subscribes; the endpoint and its two keys, or null when refused.
  Future<(String, String, String)?> subscribe() async {
    final push = _push;
    if (push == null || _vapid.isEmpty) return null;
    final got = (await push.subscribe(_vapid).toDart).toDart.map((s) => s.toDart).toList();
    return got.length == 3 ? (got[0], got[1], got[2]) : null;
  }

  /// This browser holds a subscription already.
  Future<bool> subscribed() async {
    final push = _push;
    if (push == null) return false;
    return (await push.subscribed().toDart).toDart;
  }

  /// Ends the subscription; its endpoint, or null when there was none.
  Future<String?> unsubscribe() async {
    final push = _push;
    if (push == null) return null;
    final endpoint = (await push.unsubscribe().toDart).toDart;
    return endpoint.isEmpty ? null : endpoint;
  }
}
