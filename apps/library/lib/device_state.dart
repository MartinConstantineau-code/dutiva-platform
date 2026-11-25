// What the app reports of the device for recompaction (ADR-0029, step 4):
// whether it is charging and on an unmetered network. How long it has been
// idle is the app's own count (`Workspace.touch`). The core decides what to
// do with them (`shelf_recompact_due`); this only reads them.
//
// In a browser: the Battery Status and Network Information APIs, where it
// has them (`device_state_web.dart`). Library has no device build yet;
// until it has, a device answers no (`battery_plus` can't join the
// workspace: its Linux part needs an older `dbus` than Wellness's
// `wakelock_plus`), so a device never recompacts.

import 'device_state_stub.dart' if (dart.library.js_interop) 'device_state_web.dart' as platform;

abstract interface class DeviceState {
  /// On power: charging, or plugged in and full.
  Future<bool> charging();

  /// Not on a metered network (mobile data, or the person asked to save
  /// data).
  Future<bool> unmetered();
}

/// A device that never says yes: tests, and anywhere the platform can't
/// tell.
class UnknownDevice implements DeviceState {
  const UnknownDevice();

  @override
  Future<bool> charging() async => false;

  @override
  Future<bool> unmetered() async => false;
}

/// This platform's answers; anything it can't answer counts as no.
DeviceState platformDevice() => platform.platformDevice();
