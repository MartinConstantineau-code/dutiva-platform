// A quiet notification when an assistant's look in the background left a
// suggestion the person hasn't been told of (ADR-0034). Off by default,
// turned on per app; Android only for now, as the background sync is. The
// notification never says what the suggestion is: only that one waits,
// in the app's own words. Each suggestion is told of once.
//
// Not yet run on a device: treat it as unverified until it is.

import 'package:dutiva_bridge/dutiva_bridge.dart' show AgentProposal;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only Android tells for now, as only Android syncs in the background.
bool get waitingNoticeSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// The ids of [waiting] not told of yet, given the ones [told] before.
List<String> freshlyWaiting(List<AgentProposal> waiting, List<String> told) => [
  for (final p in waiting)
    if (!told.contains(p.id)) p.id,
];

FlutterLocalNotificationsPlugin? _plugin;

Future<FlutterLocalNotificationsPlugin> _ready() async {
  final p = _plugin ??= FlutterLocalNotificationsPlugin();
  await p.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
  );
  return p;
}

/// Asks the system to allow the app's notifications (Android 13+), when
/// the person turns telling on. True when allowed.
Future<bool> askToTell() async {
  if (!waitingNoticeSupported) return false;
  try {
    final android = (await _ready())
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  } on Object {
    // No plugin here (a test, a build without it): nothing to allow.
    return false;
  }
}

/// After a background look: when [on], tells once about what waits that
/// wasn't told of before, as [title] and [body] (given how many are new).
/// What is no longer waiting is forgotten, so the list stays small.
Future<void> tellWhatWaits({
  required bool on,
  required String app,
  required List<AgentProposal> waiting,
  required String title,
  required String Function(int fresh) body,
  SharedPreferencesAsync? store,
}) async {
  if (!waitingNoticeSupported) return;
  final s = store ?? SharedPreferencesAsync();
  final key = '$app.agent_told';
  final told = await s.getStringList(key) ?? const <String>[];
  final fresh = freshlyWaiting(waiting, told);
  await s.setStringList(key, [for (final p in waiting) p.id]);
  if (!on || fresh.isEmpty) return;
  await (await _ready()).show(
    id: app.hashCode & 0x7fffffff,
    title: title,
    body: body(fresh.length),
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        '$app.waiting',
        title,
        importance: Importance.low,
        priority: Priority.low,
        // Nothing of what waits on a locked screen.
        visibility: NotificationVisibility.private,
      ),
    ),
  );
}
