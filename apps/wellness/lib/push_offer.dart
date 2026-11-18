// Reminders' delivery: the browser's push subscription (ADR-0008). A device
// has no push yet (ADR-0001: APNs and FCM come with portal-notify), so the
// stub says it can't.
export 'push_offer_stub.dart' if (dart.library.js_interop) 'push_offer_web.dart';
