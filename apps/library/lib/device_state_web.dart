// The browser's answers: the Battery Status API (`navigator.getBattery`,
// Chromium only) and the Network Information API (`navigator.connection`).
// A browser without the battery API says no, so it never recompacts. A
// connection is metered when it says it is cellular, or the person asked
// to save data; a browser that doesn't say what kind it is (a laptop's
// Chrome gives no type) counts as unmetered.

import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'device_state.dart';

DeviceState platformDevice() => _BrowserDevice();

extension type _Navigator(web.Navigator _) implements JSObject {
  external JSFunction? get getBattery;
  external _Connection? get connection;
}

extension type _Battery(JSObject _) implements JSObject {
  external bool get charging;
}

extension type _Connection(JSObject _) implements JSObject {
  external String? get type;
  external bool? get saveData;
}

class _BrowserDevice implements DeviceState {
  _Navigator get _nav => _Navigator(web.window.navigator);

  @override
  Future<bool> charging() async {
    try {
      if (_nav.getBattery == null) return false;
      final promise = _nav.getBattery!.callAsFunction(web.window.navigator) as JSPromise<JSObject>;
      final battery = _Battery(await promise.toDart);
      return battery.charging;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> unmetered() async {
    try {
      final c = _nav.connection;
      if (c == null) return true;
      if (c.saveData ?? false) return false;
      return switch (c.type) {
        'cellular' || 'none' => false,
        _ => true,
      };
    } on Object {
      return false;
    }
  }
}
