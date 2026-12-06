// Native push registration's lifecycle. The plugin (`device_push.dart`)
// only asks the OS for an address; this small coordinator keeps the
// server's address in step with it: first enable, rotation after the app
// opens again, reminders turned off, sign-out and erasure.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core_port.dart';
import 'device_push.dart';

/// What the reminders card needs from native push registration; tests
/// substitute their own.
abstract interface class NativePushPort {
  bool get supported;
  Future<bool> denied();
  Future<bool> registered();
  Future<bool> subscribe();
  Future<void> unsubscribe();
  Future<void> syncRegistered();
  Future<void> forgetLocal();
}

/// Coordinates this device's native push token with the core and server.
class NativePushRegistration implements NativePushPort {
  NativePushRegistration({
    required this.core,
    this.offer = const DevicePush(),
    this.storageKey = tokenKey,
    SharedPreferencesAsync? store,
  }) : store = store ?? SharedPreferencesAsync();

  static const tokenKey = 'wellness.native_push_token.v1';

  final CorePort core;
  final DevicePush offer;
  final SharedPreferencesAsync store;

  /// This server's registration memory (a server of the member's own has
  /// its own, ADR-0012).
  final String storageKey;
  bool _syncing = false;
  bool _synced = false;

  @override
  bool get supported => offer.supported;

  @override
  Future<bool> denied() => offer.denied();

  @override
  Future<bool> registered() async =>
      supported && (await store.getString(storageKey))?.isNotEmpty == true;

  Future<String?> get _platform async => offer.platform;

  /// Enables reminders' native delivery: asks for notification permission
  /// now, keeps the token, and drops the token it replaces.
  @override
  Future<bool> subscribe() async {
    if (!supported) return false;
    final token = await offer.subscribe();
    final platform = await _platform;
    if (token == null || token.isEmpty || platform == null) return false;
    final old = await store.getString(storageKey);
    await core.saveDeviceToken(platform, token);
    if (old != null && old.isNotEmpty && old != token) await core.dropDeviceToken(old);
    await store.setString(storageKey, token);
    return true;
  }

  /// Ends the server-side registration. There is no portable way to revoke
  /// an APNs device token from the app, and deleting an FCM token is not
  /// needed here: removing the server row is what stops the wake.
  @override
  Future<void> unsubscribe() async {
    final tokens = <String>{};
    final saved = await store.getString(storageKey);
    if (saved == null || saved.isEmpty) return;
    tokens.add(saved);
    // A registration existed, so reading the current OS token can't wake a
    // registration the member never asked for; it catches one rotated since
    // the last refresh.
    if (supported) {
      final current = await offer.token();
      if (current != null && current.isNotEmpty) tokens.add(current);
    }
    for (final token in tokens) {
      await core.dropDeviceToken(token);
    }
    await store.remove(storageKey);
  }

  /// Re-saves a rotated token once after the first successful sync of this
  /// process, but only when reminders are already on and notifications are
  /// already allowed. It never prompts merely because the app opened.
  @override
  Future<void> syncRegistered() {
    if (!supported || _synced || _syncing) return Future.value();
    _syncing = true;
    return _syncRegistered()
        .catchError((Object e) {
          debugPrint('wellness: native push token not synced: ${e.runtimeType}');
        })
        .whenComplete(() => _syncing = false);
  }

  Future<void> _syncRegistered() async {
    final prefs = await core.reminderPrefs();
    if (!prefs.checkin && !prefs.habits) {
      _synced = true;
      return;
    }
    // Not being allowed is not terminal: the member can open the system's
    // settings and allow notifications without the app learning of it. A
    // later successful sync looks again; this check never prompts.
    if (!await offer.allowed()) return;
    final token = await offer.token();
    final platform = await _platform;
    if (token == null || token.isEmpty || platform == null) return;
    final old = await store.getString(storageKey);
    if (old == token) {
      _synced = true;
      return;
    }
    await core.saveDeviceToken(platform, token);
    if (old != null && old.isNotEmpty) await core.dropDeviceToken(old);
    await store.setString(storageKey, token);
    _synced = true;
  }

  /// Erasure already removes server-side rows; the local rotation memory is
  /// all this device still holds.
  @override
  Future<void> forgetLocal() => store.remove(storageKey);
}
