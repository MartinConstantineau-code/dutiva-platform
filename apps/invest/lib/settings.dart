// Appearance and language, chosen by the member or left to the system.
// Kept in the platform's plain preferences, not the encrypted book: they
// hold nothing personal and must apply before the book opens and after
// sign-out.

import 'app_lock.dart';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_design/frame.dart' show confirmComputerLock, onComputer;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'passkey_vault.dart';
import 'strings.dart';

const themeKey = 'invest.theme';
const languageKey = 'invest.language';
const lockKey = 'invest.lock';
const checkupsCompactKey = 'invest.checkups-compact';
const holdingsDensityKey = 'invest.holdings-density';
const holdingPerformanceKey = 'invest.holding-performance';
const holdingAllocationKey = 'invest.holding-allocation';
const holdingGuidanceKey = 'invest.holding-guidance';

/// How much a holding's overview card says before its details are opened.
enum HoldingDensity {
  focus,
  comfortable,
  detailed;

  static HoldingDensity parse(String? stored) =>
      HoldingDensity.values.where((density) => density.name == stored).firstOrNull ??
      HoldingDensity.comfortable;
}

typedef PrefWriter = Future<void> Function(String key, String? value);

class Prefs extends ChangeNotifier {
  Prefs({
    this.themeMode = ThemeMode.system,
    this.language,
    this.lock = false,
    this.checkupsCompact = false,
    this.holdingsDensity = HoldingDensity.comfortable,
    this.holdingPerformance = true,
    this.holdingAllocation = true,
    this.holdingGuidance = true,
    this.access = const AccessSettings(),
    required this.write,
  });

  /// From stored values; anything unknown falls back to the system.
  factory Prefs.fromStored({
    String? theme,
    String? language,
    bool lock = false,
    bool checkupsCompact = false,
    String? holdingsDensity,
    bool holdingPerformance = true,
    bool holdingAllocation = true,
    bool holdingGuidance = true,
    AccessSettings access = const AccessSettings(),
    required PrefWriter write,
  }) => Prefs(
    lock: lock,
    checkupsCompact: checkupsCompact,
    holdingsDensity: HoldingDensity.parse(holdingsDensity),
    holdingPerformance: holdingPerformance,
    holdingAllocation: holdingAllocation,
    holdingGuidance: holdingGuidance,
    access: access,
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

  Future<void> setLock(bool on) async {
    lock = on;
    notifyListeners();
    await write(lockKey, on ? 'on' : null);
  }

  /// Check-ups rows prefer the dense scan view.
  bool checkupsCompact;

  Future<void> setCheckupsCompact(bool on) async {
    checkupsCompact = on;
    notifyListeners();
    await write(checkupsCompactKey, on ? 'on' : null);
  }

  /// How much each holding's overview card says.
  HoldingDensity holdingsDensity;

  Future<void> setHoldingsDensity(HoldingDensity density) async {
    holdingsDensity = density;
    notifyListeners();
    await write(holdingsDensityKey, density == HoldingDensity.comfortable ? null : density.name);
  }

  /// Overview cards include the gain or loss group.
  bool holdingPerformance;

  Future<void> setHoldingPerformance(bool on) async {
    holdingPerformance = on;
    notifyListeners();
    await write(holdingPerformanceKey, on ? null : 'off');
  }

  /// Overview cards include the portfolio weight group.
  bool holdingAllocation;

  Future<void> setHoldingAllocation(bool on) async {
    holdingAllocation = on;
    notifyListeners();
    await write(holdingAllocationKey, on ? null : 'off');
  }

  /// Overview cards include the server's stance and reasoning link.
  bool holdingGuidance;

  Future<void> setHoldingGuidance(bool on) async {
    holdingGuidance = on;
    notifyListeners();
    await write(holdingGuidanceKey, on ? null : 'off');
  }

  /// The six sensory and attention settings shared by every Dutiva app.
  AccessSettings access;

  Future<void> setAccess(AccessSetting setting, bool on) async {
    access = access.with_(setting, on);
    notifyListeners();
    await write(setting.key('invest'), on ? 'on' : null);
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
}

/// The sign-in screen's settings button: appearance and language before
/// anyone is signed in. Signed in, the You tab holds them.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.t(S.settings),
      icon: const Icon(LucideIcons.settings),
      onPressed: () => showSettings(context),
    );
  }
}

Future<void> showSettings(BuildContext context) {
  final prefs = PrefsScope.of(context);
  final panel = _SettingsPanel(prefs: prefs);
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(child: panel),
        ),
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
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(S.settings), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Space.lg),
            PreferenceControls(prefs: prefs),
            const SizedBox(height: Space.xl),
            AccessControls(prefs: prefs),
          ],
        ),
      ),
    );
  }
}

/// The six sensory and attention choices, in the app and before sign-in.
class AccessControls extends StatelessWidget {
  const AccessControls({super.key, required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.t(AccessText.title), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: Space.sm),
        AccessPanel(
          settings: prefs.access,
          onChanged: prefs.setAccess,
          hints: {
            AccessSetting.lowStimulation: S.accessLowStimulationHint,
            AccessSetting.reduceMotion: S.accessReduceMotionHint,
            AccessSetting.hideCounts: S.accessHideCountsHint,
            AccessSetting.focusMode: S.accessFocusModeHint,
          },
        ),
      ],
    ),
  );
}

/// Appearance and language, as native segmented controls.
class PreferenceControls extends StatelessWidget {
  const PreferenceControls({super.key, required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(S.appearance), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.sm),
            AdaptiveChoice<ThemeMode>(
              options: {
                ThemeMode.system: context.t(S.followSystem),
                ThemeMode.light: context.t(S.light),
                ThemeMode.dark: context.t(S.dark),
              },
              selected: prefs.themeMode,
              onChanged: prefs.setTheme,
            ),
            const SizedBox(height: Space.lg),
            Text(context.t(S.language), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.sm),
            AdaptiveChoice<String>(
              options: {
                '': context.t(S.followSystem),
                'en': context.t(S.english),
                'fr': context.t(S.french),
              },
              selected: prefs.language ?? '',
              onChanged: (v) => prefs.setLanguage(v.isEmpty ? null : v),
            ),
            const SizedBox(height: Space.xl),
            HoldingDisplayControls(prefs: prefs),
          ],
        );
      },
    );
  }
}

/// The density and visible groups for holding overview cards.
class HoldingDisplayControls extends StatelessWidget {
  const HoldingDisplayControls({super.key, required this.prefs, this.showTitle = true});
  final Prefs prefs;
  final bool showTitle;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) {
      final t = DutivaTokens.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showTitle) ...[
            Text(context.t(S.displayPreferences), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.sm),
          ],
          AdaptiveChoice<HoldingDensity>(
            options: {
              HoldingDensity.focus: context.t(S.densityFocus),
              HoldingDensity.comfortable: context.t(S.densityComfortable),
              HoldingDensity.detailed: context.t(S.densityDetailed),
            },
            selected: prefs.holdingsDensity,
            onChanged: prefs.setHoldingsDensity,
          ),
          const SizedBox(height: Space.xs),
          _HoldingGroupToggle(
            key: const ValueKey('holding-performance-toggle'),
            label: context.t(S.showHoldingPerformance),
            value: prefs.holdingPerformance,
            onChanged: prefs.setHoldingPerformance,
          ),
          _HoldingGroupToggle(
            key: const ValueKey('holding-allocation-toggle'),
            label: context.t(S.showHoldingAllocation),
            value: prefs.holdingAllocation,
            onChanged: prefs.setHoldingAllocation,
          ),
          _HoldingGroupToggle(
            key: const ValueKey('holding-guidance-toggle'),
            label: context.t(S.showHoldingGuidance),
            value: prefs.holdingGuidance,
            onChanged: prefs.setHoldingGuidance,
          ),
        ],
      );
    },
  );
}

class _HoldingGroupToggle extends StatelessWidget {
  const _HoldingGroupToggle({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => CheckboxListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    dense: true,
    title: Text(label),
    value: value,
    onChanged: (on) => onChanged(on ?? value),
  );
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
  late final Future<bool> _supported = _lockSupported();
  late Future<bool> _sealed = browserVaultIsSealed();
  bool _changing = false;

  Future<bool> _lockSupported() async => passkeyVaultPreview
      ? browserVaultPasskeysSupported()
      : await _sealed || await widget.supported();

  Future<bool> _confirm(BuildContext context) => confirmComputerLock(
    context,
    title: context.t(LockText.beforeTitle),
    body: context.t(passkeyVaultPreview ? S.vaultPasskeyConfirm : LockText.beforeBody),
    not: context.t(LockText.beforeNot),
    go: context.t(LockText.beforeGo),
  );

  Future<void> _change(bool on) async {
    if (_changing) return;
    setState(() => _changing = true);
    try {
      if (on) {
        if (!await _confirm(context) || !mounted) return;
        final enrolled = passkeyVaultPreview
            ? await enrollVaultPasskey()
            : await deviceEnroll(context.t(S.unlockReason));
        if (!enrolled) return;
      } else if ((passkeyVaultPreview || await browserVaultIsSealed()) &&
          !await disableVaultPasskey()) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(context.t(S.vaultPasskeyStillOn))));
        }
        return;
      }
      await widget.prefs.setLock(on);
    } finally {
      if (mounted) {
        setState(() {
          _changing = false;
          _sealed = browserVaultIsSealed();
        });
      }
    }
  }

  Widget _hint(BuildContext context) {
    if (!passkeyVaultPreview) {
      return Text(context.t(onComputer ? LockText.hintComputer : S.lockHint));
    }
    return FutureBuilder<bool>(
      future: _sealed,
      builder: (context, snapshot) =>
          Text(context.t(snapshot.data == true ? S.vaultPasskeySealed : S.vaultPasskeyPending)),
    );
  }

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
              title: Text(context.t(onComputer ? LockText.switchComputer : S.lockSwitch)),
              subtitle: _hint(context),
              value: widget.prefs.lock,
              onChanged: _changing ? null : _change,
            ),
          ),
  );
}
