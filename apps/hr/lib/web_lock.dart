// The app lock's browser side (ADR-0008): a passkey on the device's own
// authenticator. On a device, the stub: local_auth does the asking.
//
// The same files sit in each app (apps/invest/lib, apps/wellness/lib,
// apps/hr/lib),
// with app_lock.dart; change them together.
export 'web_lock_stub.dart' if (dart.library.js_interop) 'web_lock_web.dart';
