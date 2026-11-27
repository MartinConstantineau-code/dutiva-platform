// Theme and language, chosen by the member or left to the system. Kept in
// the platform's plain preferences, not the encrypted vault: they hold
// nothing personal and must apply before the vault opens and after
// sign-out.

import 'package:dutiva_access/dutiva_access.dart';

import 'background_sync.dart';

import 'package:dutiva_notice/dutiva_notice.dart' show askToTell;

import 'app_lock.dart';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'june_debug_screen.dart';
import 'own_server.dart';
import 'strings.dart';
import 'voice.dart';

const themeKey = 'wellness.theme';
const languageKey = 'wellness.language';
const lockKey = 'wellness.lock';
const backgroundKey = 'wellness.background_sync';
const tellWaitingKey = 'wellness.agent_tell';
const letterKey = 'wellness.letter';
const voiceRepliesKey = 'wellness.voice_replies';
const lowStimulationKey = 'wellness.low_stimulation';
const reduceMotionKey = 'wellness.reduce_motion';
const largerTextKey = 'wellness.larger_text';
const readingTypeKey = 'wellness.reading_type';
const hideCountsKey = 'wellness.hide_counts';
const focusModeKey = 'wellness.focus_mode';

/// A sign-in code sent and not yet entered: `<ms since epoch>|<email>`.
/// Chrome on a phone may reload the tab while the member reads their mail;
/// this brings them back to the code instead of the start. Kept on this
/// device only, cleared once used or abandoned, and ignored past
/// [pendingCodeLife].
const pendingCodeKey = 'wellness.pending_code';

/// How long a sent code is worth coming back to.
const pendingCodeLife = Duration(minutes: 30);

/// The member's own server (ADR-0012): its address and public key. Kept
/// with the preferences, not in the vault: the app needs them to know
/// which vault to open.
const serverUrlKey = 'wellness.server_url';
const serverKeyKey = 'wellness.server_key';

typedef PrefWriter = Future<void> Function(String key, String? value);

class Prefs extends ChangeNotifier {
  Prefs({
    this.themeMode = ThemeMode.system,
    this.language,
    this.lock = false,
    this.background = false,
    this.tellWaiting = false,
    this.letter = false,
    this.voiceReplies = false,
    this.lowStimulation = false,
    this.reduceMotion = false,
    this.largerText = false,
    this.readingType = false,
    this.hideCounts = false,
    this.focusMode = false,
    this.ownServer,
    this.pendingCode,
    required this.write,
  });

  /// From stored values; anything unknown falls back to the system.
  factory Prefs.fromStored({
    String? theme,
    String? language,
    bool lock = false,
    bool background = false,
    bool tellWaiting = false,
    bool letter = false,
    bool voiceReplies = false,
    bool lowStimulation = false,
    bool reduceMotion = false,
    bool largerText = false,
    bool readingType = false,
    bool hideCounts = false,
    bool focusMode = false,
    String? serverUrl,
    String? serverKey,
    String? pendingCode,
    required PrefWriter write,
  }) => Prefs(
    pendingCode: pendingCode,
    lock: lock,
    background: background,
    tellWaiting: tellWaiting,
    letter: letter,
    voiceReplies: voiceReplies,
    lowStimulation: lowStimulation,
    reduceMotion: reduceMotion,
    largerText: largerText,
    readingType: readingType,
    hideCounts: hideCounts,
    focusMode: focusMode,
    ownServer: serverFor(
      savedUrl: serverUrl,
      savedKey: serverKey,
      defaultUrl: '',
      defaultKey: '',
    ).own,
    themeMode: ThemeMode.values.where((m) => m.name == theme).firstOrNull ?? ThemeMode.system,
    language: language == 'en' || language == 'fr' ? language : null,
    write: write,
  );

  /// Persists one setting; `null` removes it.
  final PrefWriter write;
  ThemeMode themeMode;

  /// `en`, `fr`, or null for the system language.
  String? language;

  /// The locale to force, or null to follow the system.
  Locale? get locale => switch (language) {
    'fr' => supportedLocales.last,
    'en' => supportedLocales.first,
    _ => null,
  };

  Future<void> setTheme(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    await write(themeKey, mode == ThemeMode.system ? null : mode.name);
  }

  /// The app asks the device to unlock it (Face ID, fingerprint, passcode).
  bool lock;

  /// The system syncs about once an hour while the app is closed (Android).
  bool background;

  /// Mira's Sunday letter, kept on this device as on the web (off until
  /// the member turns it on).
  bool letter;

  /// Mira reads each new reply aloud (this device).
  bool voiceReplies;

  /// The glow on the screens goes quiet (this device).
  bool lowStimulation;

  /// The app's own motion stills, even when the device allows it.
  bool reduceMotion;

  /// One text step larger, on top of the device's text size.
  bool largerText;

  /// Roomier lines and wider letter spacing for long passages.
  bool readingType;

  /// Numbers become words, or disappear — nothing is tallied.
  bool hideCounts;

  /// One thing at a time: today only, then the rest waits.
  bool focusMode;

  /// The six sensory and access settings, as every app reads them
  /// (dutiva_access).
  AccessSettings get access => AccessSettings({
    if (lowStimulation) AccessSetting.lowStimulation,
    if (reduceMotion) AccessSetting.reduceMotion,
    if (largerText) AccessSetting.largerText,
    if (readingType) AccessSetting.readingType,
    if (hideCounts) AccessSetting.hideCounts,
    if (focusMode) AccessSetting.focusMode,
  });

  /// The member's own server, when they chose one (ADR-0012); null for
  /// Dutiva's. The core opens against it at the next boot.
  OwnServer? ownServer;

  /// Keeps (or, with null, forgets) the member's own server. The app
  /// re-opens its core afterwards ([AppRestart]).
  Future<void> setOwnServer(OwnServer? server) async {
    ownServer = server;
    notifyListeners();
    await write(serverUrlKey, server?.url);
    await write(serverKeyKey, server?.key);
  }

  /// The kept [pendingCodeKey] value, as stored.
  String? pendingCode;

  /// The email a code was sent to, if that was within [pendingCodeLife].
  String? get pendingCodeEmail {
    final kept = pendingCode;
    final bar = kept?.indexOf('|') ?? -1;
    if (kept == null || bar < 1) return null;
    final at = int.tryParse(kept.substring(0, bar));
    if (at == null) return null;
    final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at));
    if (age.isNegative || age > pendingCodeLife) return null;
    return kept.substring(bar + 1);
  }

  /// Keeps (or, with null, forgets) the email a code was just sent to.
  Future<void> setPendingCode(String? email) async {
    pendingCode = email == null ? null : '${DateTime.now().millisecondsSinceEpoch}|$email';
    await write(pendingCodeKey, pendingCode);
  }

  Future<void> setLowStimulation(bool on) async {
    lowStimulation = on;
    notifyListeners();
    await write(lowStimulationKey, on ? 'on' : null);
  }

  Future<void> setReduceMotion(bool on) async {
    reduceMotion = on;
    notifyListeners();
    await write(reduceMotionKey, on ? 'on' : null);
  }

  Future<void> setLargerText(bool on) async {
    largerText = on;
    notifyListeners();
    await write(largerTextKey, on ? 'on' : null);
  }

  Future<void> setReadingType(bool on) async {
    readingType = on;
    notifyListeners();
    await write(readingTypeKey, on ? 'on' : null);
  }

  Future<void> setHideCounts(bool on) async {
    hideCounts = on;
    notifyListeners();
    await write(hideCountsKey, on ? 'on' : null);
  }

  Future<void> setFocusMode(bool on) async {
    focusMode = on;
    notifyListeners();
    await write(focusModeKey, on ? 'on' : null);
  }

  Future<void> setVoiceReplies(bool on) async {
    voiceReplies = on;
    notifyListeners();
    await write(voiceRepliesKey, on ? 'on' : null);
  }

  Future<void> setLetter(bool on) async {
    letter = on;
    notifyListeners();
    await write(letterKey, on ? 'on' : null);
  }

  Future<void> setBackground(bool on) async {
    background = on;
    notifyListeners();
    await setBackgroundSync(on);
    await write(backgroundKey, on ? 'on' : null);
  }

  /// A quiet notification when a background sync leaves one of Mira's
  /// suggestions (Android; off by default).
  bool tellWaiting;

  Future<void> setTellWaiting(bool on) async {
    // The system's own permission first (Android 13+); refused, it stays off.
    if (on && !await askToTell()) return;
    tellWaiting = on;
    notifyListeners();
    await write(tellWaitingKey, on ? 'on' : null);
  }

  Future<void> setLock(bool on) async {
    lock = on;
    notifyListeners();
    await write(lockKey, on ? 'on' : null);
  }

  Future<void> setLanguage(String? code) async {
    language = code;
    notifyListeners();
    await write(languageKey, code);
  }
}

/// Makes [Prefs] reachable from any screen.
class PrefsScope extends InheritedNotifier<Prefs> {
  const PrefsScope({super.key, required Prefs prefs, required super.child})
    : super(notifier: prefs);

  static Prefs of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PrefsScope>()!.notifier!;

  /// The preferences, where the app provides them.
  static Prefs? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PrefsScope>()?.notifier;
}

/// The sign-in screen's settings button: theme and language before anyone
/// is signed in. Signed in, You holds them.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.t(WellnessCommon.preferences),
      icon: const Icon(LucideIcons.settings2),
      onPressed: () => showSettings(context),
    );
  }
}

Future<void> showSettings(BuildContext context) {
  final prefs = PrefsScope.of(context);
  final panel = _SettingsPanel(prefs: prefs);
  if (MediaQuery.sizeOf(context).width >= wellnessWideBreakpoint) {
    return showDialog(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => Dialog(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: panel),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    // Above the tab bar, as a sheet covers the screen on the platform.
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SingleChildScrollView(child: panel),
  );
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          WellnessSpace.xl,
          WellnessSpace.sm,
          WellnessSpace.xl,
          WellnessSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.t(WellnessCommon.preferences),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: WellnessSpace.lg),
            PreferenceControls(prefs: prefs),
            if (kDebugMode) ...[
              const SizedBox(height: WellnessSpace.lg),
              OutlinedButton.icon(
                icon: const Icon(Icons.graphic_eq),
                label: const Text('June voice (debug)'),
                onPressed: () => Navigator.of(
                  context,
                  rootNavigator: true,
                ).push(MaterialPageRoute<void>(builder: (_) => const JuneDebugScreen())),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Theme and language, as native segmented controls.
class PreferenceControls extends StatelessWidget {
  const PreferenceControls({super.key, required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final t = WellnessTokens.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(WellnessCommon.theme), style: TextStyle(color: t.text2)),
            const SizedBox(height: WellnessSpace.sm),
            AdaptiveChoice<ThemeMode>(
              options: {
                ThemeMode.system: context.t(WellnessCommon.themeSystem),
                ThemeMode.light: context.t(WellnessCommon.themeLight),
                ThemeMode.dark: context.t(WellnessCommon.themeDark),
              },
              selected: prefs.themeMode,
              onChanged: prefs.setTheme,
            ),
            const SizedBox(height: WellnessSpace.lg),
            Text(context.t(WellnessCommon.language), style: TextStyle(color: t.text2)),
            const SizedBox(height: WellnessSpace.sm),
            AdaptiveChoice<String>(
              options: {
                '': context.t(WellnessCommon.themeSystem),
                'en': context.t(S.english),
                'fr': context.t(S.french),
              },
              selected: prefs.language ?? '',
              onChanged: (v) => prefs.setLanguage(v.isEmpty ? null : v),
            ),
          ],
        );
      },
    );
  }
}

/// The core's version, or '' where no native library is loaded (tests).
String coreVersionOrEmpty() {
  try {
    return coreVersion();
  } on Object {
    return '';
  }
}

/// The app lock's switch: shown only where the device can lock the app.
class LockSwitch extends StatefulWidget {
  const LockSwitch({super.key, required this.prefs, this.supported = deviceLockSupported});
  final Prefs prefs;
  final LockSupport supported;

  @override
  State<LockSwitch> createState() => _LockSwitchState();
}

class _LockSwitchState extends State<LockSwitch> {
  late final Future<bool> _supported = widget.supported();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _supported,
    builder: (context, snap) => snap.data != true
        ? const SizedBox.shrink()
        : ListenableBuilder(
            listenable: widget.prefs,
            builder: (context, _) => SwitchListTile.adaptive(
              key: const ValueKey('lock-switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(S.lockSwitch)),
              subtitle: Text(context.t(S.lockHint)),
              value: widget.prefs.lock,
              onChanged: (on) async {
                // Turning it on asks once, so a device that cannot open
                // the lock never locks the member out.
                if (on && !await deviceEnroll(context.t(S.unlockReason))) return;
                await widget.prefs.setLock(on);
              },
            ),
          ),
  );
}

/// Mira's Sunday letter, on or off (this device).
class LetterSwitch extends StatelessWidget {
  const LetterSwitch({super.key, required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) => SwitchListTile.adaptive(
      key: const ValueKey('letter-switch'),
      contentPadding: EdgeInsets.zero,
      title: Text(context.t(WellnessToday.letterSwitch)),
      subtitle: Text(context.t(WellnessToday.letterSwitchHint)),
      value: prefs.letter,
      onChanged: (on) {
        Feel.selection();
        prefs.setLetter(on);
      },
    ),
  );
}

/// Sync while the app is closed: shown only where the system schedules it.
class BackgroundSyncSwitch extends StatelessWidget {
  const BackgroundSyncSwitch({super.key, required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) => !backgroundSyncSupported
      ? const SizedBox.shrink()
      : ListenableBuilder(
          listenable: prefs,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile.adaptive(
                key: const ValueKey('background-sync'),
                contentPadding: EdgeInsets.zero,
                title: Text(context.t(S.backgroundSync)),
                subtitle: Text(context.t(S.backgroundSyncHint)),
                value: prefs.background,
                onChanged: prefs.setBackground,
              ),
              SwitchListTile.adaptive(
                key: const ValueKey('tell-waiting'),
                contentPadding: EdgeInsets.zero,
                title: Text(context.t(S.tellWaiting)),
                subtitle: Text(context.t(S.tellWaitingHint)),
                value: prefs.tellWaiting && prefs.background,
                onChanged: prefs.background ? prefs.setTellWaiting : null,
              ),
            ],
          ),
        );
}

/// Voice replies, on or off: shown only where the device has her voice.
class VoiceRepliesSwitch extends StatelessWidget {
  const VoiceRepliesSwitch({super.key, required this.prefs, required this.speech});
  final Prefs prefs;
  final Speech speech;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([prefs, speech]),
    builder: (context, _) => !speech.canRead(context.isFrench ? 'fr' : 'en')
        ? const SizedBox.shrink()
        : SwitchListTile.adaptive(
            key: const ValueKey('voice-replies'),
            contentPadding: EdgeInsets.zero,
            title: Text(context.t(WellnessVoice.mode)),
            subtitle: Text(context.t(WellnessVoice.modeHint)),
            value: prefs.voiceReplies,
            onChanged: (on) {
              Feel.selection();
              prefs.setVoiceReplies(on);
            },
          ),
  );
}

/// Sensory & access (S5): six switches that quiet, still, enlarge, ease,
/// uncount and narrow the app. Each is a real preference, applied the
/// moment it moves and kept across restarts; none of them ever hides
/// safety information — the 9-8-8 notice, the support card and the
/// disclaimer stay wherever they are.
class SensoryAccessSection extends StatelessWidget {
  const SensoryAccessSection({super.key, required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(WellnessAccess.title), style: TextStyle(color: t.text2)),
          const SizedBox(height: WellnessSpace.xs),
          Text(
            context.t(WellnessAccess.intro),
            style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.5),
          ),
          const SizedBox(height: WellnessSpace.sm),
          for (final (key, title, hint, value, set) in [
            (
              'low-stimulation',
              WellnessAccess.lowStimulation,
              WellnessAccess.lowStimulationHint,
              prefs.lowStimulation,
              prefs.setLowStimulation,
            ),
            (
              'reduce-motion',
              WellnessAccess.reduceMotion,
              WellnessAccess.reduceMotionHint,
              prefs.reduceMotion,
              prefs.setReduceMotion,
            ),
            (
              'larger-text',
              WellnessAccess.largerText,
              WellnessAccess.largerTextHint,
              prefs.largerText,
              prefs.setLargerText,
            ),
            (
              'reading-type',
              WellnessAccess.readingType,
              WellnessAccess.readingTypeHint,
              prefs.readingType,
              prefs.setReadingType,
            ),
            (
              'hide-counts',
              WellnessAccess.hideCounts,
              WellnessAccess.hideCountsHint,
              prefs.hideCounts,
              prefs.setHideCounts,
            ),
            (
              'focus-mode',
              WellnessAccess.focusMode,
              WellnessAccess.focusModeHint,
              prefs.focusMode,
              prefs.setFocusMode,
            ),
          ])
            SwitchListTile.adaptive(
              key: ValueKey(key),
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(title)),
              subtitle: Text(context.t(hint)),
              value: value,
              onChanged: (on) {
                Feel.selection();
                set(on);
              },
            ),
        ],
      ),
    );
  }
}
