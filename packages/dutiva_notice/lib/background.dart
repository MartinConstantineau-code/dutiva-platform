// The look while the app is closed (ADR-0034), for an app that doesn't
// carry its own (Invest and Wellness do): about once an hour on Android,
// through WorkManager, the app's encrypted copy is opened with the key it
// already made (never a new one: no key, nothing to do), synced where the
// app has a server, looked at by its assistant (nothing below "Do the
// legwork for me" or while paused), and, when the person asked, a quiet
// notification says that a suggestion waits. Both switches are off by
// default and kept in the plain preferences under the app's name.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'dutiva_notice.dart';

/// Android schedules it with WorkManager, iOS with BGTaskScheduler.
bool get backgroundLookSupported =>
    !kIsWeb && const [TargetPlatform.android, TargetPlatform.iOS].contains(defaultTargetPlatform);

/// The key the app made, as 32 bytes; null when it never made one.
Future<Uint8List?> storedKey(String name) async {
  final hex = await const FlutterSecureStorage().read(key: name);
  if (hex == null || hex.length != 64) return null;
  return Uint8List.fromList(
    List.generate(32, (i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16)),
  );
}

/// Serves the system's runs in the app's dispatcher (its
/// `@pragma('vm:entry-point')` function): [work] is one look.
void serveBackgroundLook(Future<bool> Function() work) =>
    Workmanager().executeTask((_, _) => work());

/// One look: [open] the app's copy (null: nothing to do), sync it where
/// [syncs], let the assistant look, then tell, if asked, under [title]
/// (the app's name, in the person's language). Offline or signed out, the next run or the app tries
/// again.
Future<bool> backgroundLook({
  required String app,
  required Future<DutivaCore?> Function() open,
  required bool syncs,
  required Msg title,
  String Function(String lang, int fresh)? body,
}) => backgroundProductLook<DutivaCore>(
  app: app,
  init: RustLib.init,
  open: open,
  sync: (core) => core.sync_(),
  agentRun: (core) => core.agentRun(),
  agentProposals: (core) => core.agentProposals(),
  syncs: syncs,
  title: title,
  body: body,
);

/// One look over a product's own generated core surface (ADR-0031). The
/// product passes its initializer and the calls its surface owns; the
/// notification wording and quiet-telling rules stay shared here.
Future<bool> backgroundProductLook<T>({
  required String app,
  required Future<void> Function() init,
  required Future<T?> Function() open,
  required Future<void> Function(T core) agentRun,
  required Future<List<AgentProposal>> Function(T core) agentProposals,
  required bool syncs,
  required Msg title,
  Future<void> Function(T core)? sync,
  String Function(String lang, int fresh)? body,
}) async {
  try {
    await init();
    final core = await open();
    if (core == null) return true;
    if (syncs) {
      try {
        await sync!(core);
      } on Failure catch (f) {
        if (f.kind != FailureKind.offline && f.kind != FailureKind.signedOut) rethrow;
      }
    }
    await agentRun(core);
    final store = SharedPreferencesAsync();
    final lang =
        await store.getString('$app.language') ?? PlatformDispatcher.instance.locale.languageCode;
    String say(Msg m, [int n = 1]) => m.forLanguage(lang).replaceAll('{n}', '$n');
    await tellWhatWaits(
      on: await store.getString('$app.agent_tell') == 'on',
      app: app,
      waiting: await agentProposals(core),
      title: title.forLanguage(lang),
      body: (n) => body != null
          ? body(lang, n)
          : n == 1
          ? say(BackgroundText.waitingOne)
          : say(BackgroundText.waitingMany, n),
      store: store,
    );
    return true;
  } on Object {
    return false;
  }
}

/// The system's constraints for a look: a syncing one needs a network;
/// a device-only one still looks offline.
Constraints? backgroundLookConstraints({required bool syncs}) =>
    syncs ? Constraints(networkType: NetworkType.connected) : null;

/// Starts the system's schedule at launch. When the build can't look (a
/// testing build without its server), any stale schedule a previous build
/// kept is cancelled instead.
Future<void> initBackgroundLook(
  Function dispatcher, {
  bool looks = true,
  String? app,
  String? task,
}) async {
  if (!backgroundLookSupported) return;
  try {
    if (!looks) {
      if (task != null) await Workmanager().cancelByUniqueName(task);
      if (app != null) {
        final store = SharedPreferencesAsync();
        await store.setString('$app.background_sync', '');
        await store.setString('$app.agent_tell', '');
      }
      return;
    }
    await Workmanager().initialize(dispatcher);
  } on Object catch (e) {
    debugPrint('background look unavailable: ${e.runtimeType}');
  }
}

/// The two switches' state, kept under the app's name.
class BackgroundLook extends ChangeNotifier {
  BackgroundLook(this.app, {this.store, this.syncs = true, String? task})
    : task = task ?? '$app.look';
  final String app;

  /// Whether the look syncs first. Only a syncing look needs the network;
  /// Library's own files can be looked at offline.
  final bool syncs;

  /// The system's name for the hourly run (Invest's and Wellness's keep
  /// the name they had).
  final String task;

  /// For a test; the platform's own otherwise.
  final SharedPreferencesAsync? store;
  SharedPreferencesAsync get _s => store ?? SharedPreferencesAsync();

  bool on = false;
  bool tell = false;

  String get _onKey => '$app.background_sync';
  String get _tellKey => '$app.agent_tell';

  Future<BackgroundLook> load() async {
    try {
      on = await _s.getString(_onKey) == 'on';
      tell = await _s.getString(_tellKey) == 'on';
    } on Object {
      // Off, as by default.
    }
    notifyListeners();
    return this;
  }

  /// Turns the hourly look on or off; off, telling stops with it.
  Future<void> setOn(bool value) async {
    if (backgroundLookSupported) {
      try {
        if (value) {
          await Workmanager().registerPeriodicTask(
            task,
            task,
            frequency: const Duration(hours: 1),
            // iOS ignores `frequency`: its earliest-begin hint comes from
            // the initial delay, and the system still chooses when to run it.
            initialDelay: defaultTargetPlatform == TargetPlatform.iOS
                ? const Duration(hours: 1)
                : null,
            constraints: backgroundLookConstraints(syncs: syncs),
            existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
          );
        } else {
          await Workmanager().cancelByUniqueName(task);
        }
      } on Object {
        return;
      }
    }
    on = value;
    notifyListeners();
    await _s.setString(_onKey, value ? 'on' : '');
  }

  /// Telling, after the system allows it (Android 13+); refused, it stays off.
  Future<void> setTell(bool value) async {
    if (value && !await askToTell()) return;
    tell = value;
    notifyListeners();
    await _s.setString(_tellKey, value ? 'on' : '');
  }
}

/// The two switches, under an assistant's settings: the look while closed
/// and, with it on, the quiet word. Shown only where the system schedules
/// it. [syncs]: the app has a server the look syncs with first. When the
/// build has no server for it, [available] is false and [unavailable] says
/// why beside a disabled switch.
class BackgroundLookSwitches extends StatefulWidget {
  const BackgroundLookSwitches({
    super.key,
    required this.app,
    required this.assistant,
    this.syncs = true,
    this.available = true,
    this.unavailable,
    this.look,
    this.task,
  });
  final String app;

  /// The system's name for the hourly run, where the app already had one.
  final String? task;

  /// `{assistant}` in the words.
  final Msg assistant;
  final bool syncs;

  /// Whether this build can really look while closed.
  final bool available;

  /// Why it can't, when [available] is false.
  final Msg? unavailable;

  /// For a test; read from the preferences otherwise.
  final BackgroundLook? look;

  @override
  State<BackgroundLookSwitches> createState() => _BackgroundLookSwitchesState();
}

class _BackgroundLookSwitchesState extends State<BackgroundLookSwitches> {
  late final BackgroundLook _look =
      widget.look ?? BackgroundLook(widget.app, syncs: widget.syncs, task: widget.task);

  @override
  void initState() {
    super.initState();
    if (widget.look == null) _look.load();
  }

  @override
  Widget build(BuildContext context) {
    if (!backgroundLookSupported) return const SizedBox.shrink();
    String fill(Msg m) => context.tf(m, {'assistant': context.t(widget.assistant)});
    if (!widget.available) {
      return SwitchListTile.adaptive(
        key: const ValueKey('background-look'),
        title: Text(context.t(widget.syncs ? BackgroundText.sync : BackgroundText.lookOnly)),
        subtitle: Text(
          widget.unavailable == null
              ? fill(widget.syncs ? BackgroundText.syncHint : BackgroundText.lookHint)
              : context.t(widget.unavailable!),
        ),
        value: false,
        onChanged: null,
      );
    }
    return ListenableBuilder(
      listenable: _look,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile.adaptive(
            key: const ValueKey('background-look'),
            title: Text(context.t(widget.syncs ? BackgroundText.sync : BackgroundText.lookOnly)),
            subtitle: Text(fill(widget.syncs ? BackgroundText.syncHint : BackgroundText.lookHint)),
            value: _look.on,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              _look.setOn(v);
            },
          ),
          SwitchListTile.adaptive(
            key: const ValueKey('tell-waiting'),
            title: Text(context.t(BackgroundText.tell)),
            subtitle: Text(fill(BackgroundText.tellHint)),
            value: _look.tell && _look.on,
            onChanged: _look.on
                ? (v) {
                    HapticFeedback.selectionClick();
                    _look.setTell(v);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
