// Native push registration's lifecycle: first enable, rotation after a
// later open, both-off removal, and no prompt merely because the app opened.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_wellness/device_push.dart';
import 'package:dutiva_wellness/native_push.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fake_core.dart';

class _Device implements DevicePush {
  bool allowedNow = true;
  bool deny = false;
  String current = 'token-a';
  int prompts = 0;

  @override
  bool get configured => true;
  @override
  bool get supported => true;
  @override
  String? get platform => 'fcm';

  @override
  Future<bool> denied() async => deny;
  @override
  Future<bool> allowed() async => allowedNow;

  @override
  Future<String?> subscribe() async {
    prompts++;
    return allowedNow && !deny ? current : null;
  }

  @override
  Future<String?> token() async => current;
}

NativePushRegistration _registration(FakeCore core, _Device device, Map<String, Object> stored) {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData(stored);
  addTearDown(() => SharedPreferencesAsyncPlatform.instance = null);
  return NativePushRegistration(core: core, offer: device, store: SharedPreferencesAsync());
}

void main() {
  test('first enable saves the token and replaces the one it knew before', () async {
    final core = FakeCore()..deviceTokens['token-old'] = 'fcm';
    final device = _Device();
    final push = _registration(core, device, {NativePushRegistration.tokenKey: 'token-old'});
    expect(await push.subscribe(), isTrue);
    expect(device.prompts, 1);
    expect(core.deviceTokens, {'token-a': 'fcm'});
  });

  test('turning reminders off drops the saved and current token', () async {
    final core = FakeCore()..deviceTokens['token-old'] = 'fcm';
    final device = _Device()..current = 'token-a';
    core.deviceTokens['token-a'] = 'fcm';
    final push = _registration(core, device, {NativePushRegistration.tokenKey: 'token-old'});
    await push.unsubscribe();
    expect(core.deviceTokens, isEmpty);
  });

  test('a later open re-saves a rotated token without prompting', () async {
    final core = FakeCore()
      ..reminders = const ReminderPrefs(checkin: true, habits: false, timeLocal: '19:30', days: 127)
      ..deviceTokens['token-old'] = 'fcm';
    final device = _Device()..current = 'token-new';
    final push = _registration(core, device, {NativePushRegistration.tokenKey: 'token-old'});
    await push.syncRegistered();
    expect(device.prompts, 0);
    expect(core.deviceTokens, {'token-new': 'fcm'});
  });

  test('a later open never prompts or registers while reminders are off', () async {
    final core = FakeCore();
    final device = _Device();
    final push = _registration(core, device, const {});
    await push.syncRegistered();
    expect(device.prompts, 0);
    expect(core.deviceTokens, isEmpty);
  });
  test("a server of the member's own has its own registration memory", () async {
    final core = FakeCore();
    final device = _Device();
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
      '${NativePushRegistration.tokenKey}.other': 'token-other',
    });
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = null);
    final store = SharedPreferencesAsync();
    final push = NativePushRegistration(
      core: core,
      offer: device,
      storageKey: '${NativePushRegistration.tokenKey}.thisserver',
      store: store,
    );
    expect(await push.registered(), isFalse);
    await push.subscribe();
    expect(await store.getString('${NativePushRegistration.tokenKey}.other'), 'token-other');
  });
  test('permission refused outside the app does not end rotation refresh', () async {
    final core = FakeCore()
      ..reminders = const ReminderPrefs(
        checkin: true,
        habits: false,
        timeLocal: '19:30',
        days: 127,
      );
    final device = _Device()..allowedNow = false;
    final push = _registration(core, device, const {});
    await push.syncRegistered();
    expect(core.deviceTokens, isEmpty);
    device.allowedNow = true;
    await push.syncRegistered();
    expect(core.deviceTokens, {'token-a': 'fcm'});
    expect(device.prompts, 0);
  });
}
