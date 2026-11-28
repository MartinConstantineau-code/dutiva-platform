// A quiet notification when an assistant's look in the background left a
// suggestion the person hasn't been told of (ADR-0034). Off by default and
// turned on per app. The notification never says what the suggestion is:
// only that one waits, in the app's own words. Each suggestion is told of
// once.

import 'package:dutiva_bridge/dutiva_bridge.dart' show AgentProposal;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Android and iOS can both tell after a closed look.
bool get waitingNoticeSupported =>
    !kIsWeb && const [TargetPlatform.android, TargetPlatform.iOS].contains(defaultTargetPlatform);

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
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
        defaultPresentSound: false,
        defaultPresentBadge: false,
      ),
    ),
  );
  return p;
}

/// Asks the system to allow the app's notifications (Android 13+), when
/// the person turns telling on. True when allowed.
Future<bool> askToTell() async {
  if (!waitingNoticeSupported) return false;
  try {
    final plugin = await _ready();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final ios = plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      return await ios?.requestPermissions(alert: true) ?? false;
    }
    final android = plugin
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
  // A look with the word off doesn't tell, so it must not count as told:
  // the same suggestion can still be fresh when the person turns it on.
  if (!on) return;
  if (fresh.isEmpty) {
    await s.setStringList(key, [for (final p in waiting) p.id]);
    return;
  }
  await (await _ready()).show(
    // Notification ids are per Android app, and each product keeps one
    // quiet word: a fixed id replaces the last one. Dart's own hashCode is
    // not stable across processes, so it could duplicate the word.
    id: 1,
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
      iOS: DarwinNotificationDetails(
        presentSound: false,
        presentBadge: false,
        interruptionLevel: InterruptionLevel.passive,
        threadIdentifier: '$app.waiting',
      ),
    ),
  );
  // Only after the word is shown: a failed show tries again on the next run.
  await s.setStringList(key, [for (final p in waiting) p.id]);
}
