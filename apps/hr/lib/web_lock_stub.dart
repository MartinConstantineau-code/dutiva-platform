// A device has no browser lock: app_lock.dart asks local_auth instead.

/// Not in a browser.
const bool inBrowser = false;

/// Never called on a device.
Future<bool> browserEnroll() async => false;

/// Never called on a device.
Future<bool> browserUnlock() async => false;

/// Never called on a device.
Future<bool> browserLockSupported() async => false;
