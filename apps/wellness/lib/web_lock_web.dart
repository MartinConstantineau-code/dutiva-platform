// The app lock in the browser: the page's `dutivaLock` (web/passkey_lock.js),
// a passkey with user verification on this device's own authenticator.

import 'dart:js_interop';

@JS('dutivaLock')
external _Lock? get _lock;

extension type _Lock(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> supported();
  external JSPromise<JSBoolean> enroll();
  external JSPromise<JSBoolean> unlock();
}

/// In a browser.
const bool inBrowser = true;

/// Asks the device, through a passkey, to confirm it is the member.
Future<bool> browserUnlock() async {
  final lock = _lock;
  if (lock == null) return false;
  return (await lock.unlock().toDart).toDart;
}

/// Turns the lock on: makes this site's passkey once the device confirms
/// it is the member. Unlocking never makes one.
Future<bool> browserEnroll() async {
  final lock = _lock;
  if (lock == null) return false;
  return (await lock.enroll().toDart).toDart;
}

/// This browser can verify the member with the device itself.
Future<bool> browserLockSupported() async {
  final lock = _lock;
  if (lock == null) return false;
  return (await lock.supported().toDart).toDart;
}
