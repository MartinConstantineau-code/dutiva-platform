// Dutiva Library (ADR-0028): a private vault for a person's own files, on
// the shared look (ADR-0017) with its own mark, in both languages and both
// themes. A build without hosted configuration is the testing build: no
// sign-in, items encrypted on this device unless the person sets up their
// own storage server, and a notice that says so on every screen. A
// compile-time configured build offers Dutiva sync, still without making
// upload automatic. It starts empty; no app ships a demo in any build.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:flutter/foundation.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:dutiva_sync/dutiva_sync.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:dutiva_web/browser_bar.dart';
import 'package:dutiva_web/web_vault.dart'
    show
        VaultOpenElsewhere,
        VaultRecoveryButton,
        WebVaultOpenFailure,
        WebVaultUnsupportedFailure,
        VaultSaveWarning,
        takeOverVault;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'first_run.dart';
import 'portable.dart';
import 'first_run_screen.dart';
import 'shell.dart';
import 'ui.dart';
import 'workspace.dart';

/// The prefix of every choice kept on this device.
const prefsApp = 'library';
const themeKey = 'library.theme';
const languageKey = 'library.language';
const keyNoticeKey = 'library.key_notice';
const portableEndpointKey = 'library.portable_endpoint';

/// Keeps one choice; `null` removes it.
typedef PrefWriter = Future<void> Function(String key, String? value);

Future<void> _keepNothing(String key, String? value) async {}

/// The person's choices for this device: language, theme, access, and
/// whether they have read what the key means. Kept in the platform's
/// plain preferences: nothing personal, and they apply before the vault
/// opens.
class Prefs extends ChangeNotifier {
  Prefs({
    this.locale,
    this.themeMode = ThemeMode.system,
    this.access = const AccessSettings(),
    this.keyNoticeRead = false,
    this.write = _keepNothing,
  });

  /// From kept values; anything unknown follows the system.
  factory Prefs.fromStored({
    String? theme,
    String? language,
    String? keyNotice,
    AccessSettings access = const AccessSettings(),
    required PrefWriter write,
  }) => Prefs(
    access: access,
    themeMode: ThemeMode.values.where((m) => m.name == theme).firstOrNull ?? ThemeMode.system,
    locale: switch (language) {
      'fr' => supportedLocales.last,
      'en' => supportedLocales.first,
      _ => null,
    },
    keyNoticeRead: keyNotice == 'read',
    write: write,
  );

  final PrefWriter write;

  /// Null follows the system.
  Locale? locale;
  ThemeMode themeMode;
  AccessSettings access;

  /// The key's notice was read and agreed to (ADR-0028, decision 3): it
  /// comes before the first file is added.
  bool keyNoticeRead;

  Future<void> setAccess(AccessSetting setting, bool on) async {
    access = access.with_(setting, on);
    notifyListeners();
    await write(setting.key(prefsApp), on ? 'on' : null);
  }

  Future<void> setLocale(Locale? value) async {
    locale = value;
    notifyListeners();
    await write(languageKey, value?.languageCode);
  }

  Future<void> setThemeMode(ThemeMode value) async {
    themeMode = value;
    notifyListeners();
    await write(themeKey, value == ThemeMode.system ? null : value.name);
  }

  Future<void> readKeyNotice() async {
    keyNoticeRead = true;
    notifyListeners();
    await write(keyNoticeKey, 'read');
  }
}

class LibraryApp extends StatefulWidget {
  const LibraryApp({
    super.key,
    required this.boot,
    required this.prefs,
    this.reboot,
    this.writeLibraryKey,
    this.quarantineDeviceCopy,
    this.firstRunRestore,
    this.firstRunReady,
    this.portable,
    this.web = false,
    this.hosted = false,
    this.places,
  });

  /// The shelf, once the core is open.
  final Future<Workspace> boot;

  /// Opens the shelf again after a recovered key replaces the platform's.
  final Future<Workspace> Function()? reboot;

  /// Writes a recovered library key to the platform's key store.
  final Future<void> Function(Uint8List key)? writeLibraryKey;

  /// Moves this device's unreadable encrypted shelf copy aside, without
  /// deleting it. Null in the browser and in tests outside native recovery.
  final Future<void> Function()? quarantineDeviceCopy;

  /// Native first-run restore, only while no vault file exists.
  final LibraryFirstRunRestore? firstRunRestore;

  /// Lets the gated boot begin after Start empty, portable pairing input or
  /// a completed restore.
  final void Function()? firstRunReady;

  /// Process-local portable pairing setup and its plain endpoint preference.
  final PortablePairing? portable;
  final Prefs prefs;

  /// In a browser: the key's notice adds the browser's limits.
  final bool web;

  /// Whether this build has Library's hosted backend configured. A build
  /// without it keeps ADR-0028's standing testing notice.
  final bool hosted;

  /// Where the person is, in the browser's address bar and tab title; a
  /// test may hand in its own.
  final Places? places;

  @override
  State<LibraryApp> createState() => _LibraryAppState();
}

class _LibraryAppState extends State<LibraryApp> {
  late final Places _places = widget.places ?? Places();
  late final _delegate = PlacesDelegate(places: _places, builder: _home);
  late final ValueNotifier<Future<Workspace>> _bootFuture = ValueNotifier(widget.boot);
  Prefs get prefs => widget.prefs;
  bool _firstRunDone = false;
  bool get web => widget.web;
  bool get hosted => widget.hosted;

  Future<void> _resetDeviceCopy() async {
    final quarantine = widget.quarantineDeviceCopy;
    final reboot = widget.reboot;
    if (quarantine == null || reboot == null) return;
    await quarantine();
    if (!mounted) return;
    _bootFuture.value = reboot();
  }

  Future<void> _recoverKey(BuildContext context) async {
    final write = widget.writeLibraryKey;
    final reboot = widget.reboot;
    if (write == null || reboot == null) return;
    final key = await showAdaptiveDialog<Uint8List>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => const _RecoverKeyDialog(),
    );
    if (key == null) return;
    try {
      await write(key);
      if (!mounted) return;
      _bootFuture.value = reboot();
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(context.t(failureWords(e)))));
      }
    }
  }

  @override
  void dispose() {
    _bootFuture.dispose();
    _delegate.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness b) {
    final base = accessTheme(
      dutivaTheme(b == Brightness.dark ? DutivaTokens.dark : DutivaTokens.light, b),
      prefs.access,
    );
    if (!prefs.access.lowStimulation) return base;
    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      shadowColor: Colors.transparent,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) {
      // The browser's bar and the page under the app follow a theme
      // chosen in Settings, as the app does.
      paintBrowserBar(
        prefs.themeMode,
        light: DutivaTokens.light.floor,
        dark: DutivaTokens.dark.floor,
      );
      return MaterialApp.router(
        onGenerateTitle: (c) {
          _places.fallbackTitle = c.t(LibraryCommon.appName);
          return _places.title;
        },
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: prefs.themeMode,
        locale: prefs.locale,
        supportedLocales: supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        localeResolutionCallback: (locale, supported) =>
            locale?.languageCode == 'fr' ? supported.last : supported.first,
        builder: (context, child) => FocusRingLayer(
          child: MediaQuery(
            data: applyAccess(MediaQuery.of(context), prefs.access),
            child: AccessScope(
              settings: prefs.access,
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: systemBarsFor(Theme.of(context).brightness),
                child: HighContrastTheme(
                  child: VaultSaveWarning(
                    child: TestingNotice(hosted: hosted, child: child!),
                  ),
                ),
              ),
            ),
          ),
        ),
        routerDelegate: _delegate,
        routeInformationParser: const PlacesParser(),
      );
    },
  );

  Widget _home(BuildContext context) {
    final firstRun = widget.firstRunRestore;
    if (firstRun != null && !_firstRunDone) {
      return FirstRunScreen(
        restore: firstRun,
        portable: widget.portable,
        finish: () {
          widget.firstRunReady?.call();
          if (mounted) setState(() => _firstRunDone = true);
        },
      );
    }
    return ValueListenableBuilder<Future<Workspace>>(
      valueListenable: _bootFuture,
      builder: (context, boot, _) => FutureBuilder<Workspace>(
        future: boot,
        builder: (context, snap) {
          if (snap.hasError) {
            return switch (snap.error) {
              VaultOpenElsewhere() => const _Message(
                LibraryCommon.openElsewhere,
                action: LibraryCommon.useHere,
                onAction: _useHere,
              ),
              Failure(kind: FailureKind.invalidShelf, code: 'wrong_key') => _Message(
                LibraryCommon.wrongKey,
                action: widget.writeLibraryKey == null ? null : LibraryCommon.useRecovery,
                onAction: widget.writeLibraryKey == null ? null : () => _recoverKey(context),
              ),
              WebVaultUnsupportedFailure() => const _Message(FrameText.browserCopyUnsupported),
              WebVaultOpenFailure(:final vaultName) => _Message(
                FrameText.browserCopyNotOpened,
                recovery: VaultRecoveryButton(vaultName: vaultName),
              ),
              NativeKeyStoreFailure() => const _Message(FrameText.keyStoreNotUsed),
              Failure(kind: FailureKind.storeLocked)
                  when widget.quarantineDeviceCopy != null && widget.reboot != null =>
                _Message(
                  FrameText.deviceCopyNotOpened,
                  recovery: DeviceVaultRecoveryButton(reset: _resetDeviceCopy),
                ),
              _ => const _Message(LibraryCommon.storeError),
            };
          }
          final w = snap.data;
          if (w == null) {
            return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
          }
          // Any input resets how long the app has been idle (recompaction
          // waits for idle).
          return SyncTriggers(
            sync: w.sync,
            child: Listener(
              onPointerDown: (_) => w.touch(),
              onPointerSignal: (_) => w.touch(),
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (_, _) {
                  w.touch();
                  return KeyEventResult.ignored;
                },
                child: Shell(
                  places: _places,
                  prefs: prefs,
                  workspace: w,
                  portable: widget.portable,
                  web: web,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The recovery-code field used when the platform key no longer opens the
/// library. Validation is the core's; the dialog returns bytes only for the
/// platform key store.
class _RecoverKeyDialog extends StatefulWidget {
  const _RecoverKeyDialog();

  @override
  State<_RecoverKeyDialog> createState() => _RecoverKeyDialogState();
}

class _RecoverKeyDialogState extends State<_RecoverKeyDialog> {
  final _code = TextEditingController();
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _use() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final key = await LibraryCore.shelfRecoveryKeyBytes(code: _code.text);
      if (mounted) Navigator.pop(context, key);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _error = failureWords(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(context.t(LibraryCommon.useRecovery)),
    content: TextField(
      key: const ValueKey('boot-recovery-code'),
      controller: _code,
      autofocus: true,
      minLines: 2,
      maxLines: 4,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: context.t(LibraryCommon.recoveryCode),
        errorText: _error == null ? null : context.t(_error!),
      ),
      onSubmitted: (_) => _use(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t(LibraryCommon.cancel)),
      ),
      FilledButton(
        key: const ValueKey('boot-use-recovery'),
        onPressed: _busy ? null : _use,
        child: Text(context.t(LibraryCommon.recover)),
      ),
    ],
  );
}

void _useHere() => takeOverVault('library');

class _Message extends StatelessWidget {
  const _Message(this.text, {this.action, this.onAction, this.recovery});
  final Msg text;
  final Msg? action;
  final VoidCallback? onAction;
  final Widget? recovery;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LibraryMark(size: 48),
              const SizedBox(height: Space.lg),
              Quiet(context.t(text), center: true),
              if (action case final a?) ...[
                const SizedBox(height: Space.lg),
                FilledButton(
                  key: const ValueKey('use-here'),
                  onPressed: onAction,
                  child: Text(context.t(a)),
                ),
              ],
              if (recovery case final r?) ...[const SizedBox(height: Space.lg), r],
            ],
          ),
        ),
      ),
    ),
  );
}
