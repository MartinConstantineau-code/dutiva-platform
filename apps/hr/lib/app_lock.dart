// The app lock: when the member turns it on, the app asks for Face ID, a
// fingerprint or the device's own passcode on launch and whenever it comes
// back from the background, before anything shows. The device decides who
// may unlock it; the app never sees a fingerprint or a passcode. Offered
// only where the device supports it (not on Linux, for one). In the browser
// (ADR-0008) the same check is a passkey on the device's own authenticator
// (web_lock.dart).
//
// It wraps the root navigator (MaterialApp.builder), so a sheet, a dialog
// or a screen pushed over the app is covered too, and the app under it
// stays as it was: stilled, out of reach of touch, keyboard and screen
// reader, never rebuilt. A device that can no longer unlock has a way out:
// signing out, which erases this device's copy.
//
// Wellness's lock (apps/wellness/lib/app_lock.dart), drawn in HR's look;
// Invest keeps its own copy (apps/invest/lib). The device side
// (web_lock*.dart, web/passkey_lock.js) is the same in every app.

import 'dart:async';

import 'package:dutiva_design/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:local_auth/local_auth.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'web_lock.dart';

/// Asks the device to confirm it is the member; true when it does.
typedef Unlocker = Future<bool> Function(String reason);

/// Whether this device can lock the app.
typedef LockSupport = Future<bool> Function();

/// The device's own check.
Future<bool> deviceUnlock(String reason) async {
  if (inBrowser) return browserUnlock();
  try {
    return await LocalAuthentication().authenticate(
      localizedReason: reason,
      persistAcrossBackgrounding: true,
    );
  } on Object {
    // No sensor, no passcode set, or the platform has no plugin: staying
    // locked is the safe answer; the lock screen's "Sign out" is the way
    // out (it erases this device's copy).
    return false;
  }
}

/// Turning the lock on: the device confirms it is the member first (in
/// the browser, that makes the site's passkey), so a device that cannot
/// open the lock never locks the member out.
Future<bool> deviceEnroll(String reason) async {
  if (inBrowser) return browserEnroll();
  return deviceUnlock(reason);
}

Future<bool> deviceLockSupported() async {
  if (inBrowser) return browserLockSupported();
  try {
    return await LocalAuthentication().isDeviceSupported();
  } on Object {
    return false;
  }
}

/// Covers [child] (the root navigator) while the app is locked, and locks
/// it again whenever the app goes to the background.
class AppLock extends StatefulWidget {
  const AppLock({
    super.key,
    required this.enabled,
    required this.child,
    required this.title,
    required this.unlockLabel,
    required this.reason,
    this.unlock = deviceUnlock,
    this.ready = true,
    this.signOut,
  });

  /// The member turned the lock on (and is signed in).
  final bool enabled;

  /// Whether [enabled] is known yet (the vault opening): the lock decides
  /// on launch the first time it is.
  final bool ready;
  final Widget child;
  final String title;
  final String unlockLabel;

  /// What the system's prompt says ("Unlock Dutiva Wellness").
  final String reason;
  final Unlocker unlock;

  /// The way out on a device that can no longer unlock: asked first, then
  /// signs out (erasing this device's copy) and turns the lock off.
  final LockSignOut? signOut;

  /// Whether the app under [context] is locked: a screen that must not
  /// go on behind the lock (a call's microphone) depends on this and stops.
  static bool lockedOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Locked>()?.locked ?? false;

  @override
  State<AppLock> createState() => _AppLockState();
}

class _Locked extends InheritedWidget {
  const _Locked({required this.locked, required super.child});
  final bool locked;

  @override
  bool updateShouldNotify(_Locked old) => old.locked != locked;
}

/// The lock screen's "Sign out": its words, and what it does.
class LockSignOut {
  const LockSignOut({
    required this.label,
    required this.body,
    required this.cancelLabel,
    required this.run,
  });
  final String label;

  /// The confirmation's words (what this device forgets).
  final String body;
  final String cancelLabel;
  final Future<void> Function() run;
}

class _AppLockState extends State<AppLock> {
  bool _locked = false;
  bool _decided = false;
  bool _asking = false;
  bool _leaving = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        if (widget.ready && widget.enabled && !_locked) setState(() => _locked = true);
      },
      onResume: () {
        if (_locked) unawaited(_ask());
      },
    );
    _decide();
  }

  /// On launch, once the vault says whether the lock is on.
  void _decide() {
    if (_decided || !widget.ready) return;
    _decided = true;
    _locked = widget.enabled;
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  @override
  void didUpdateWidget(AppLock old) {
    super.didUpdateWidget(old);
    _decide();
    // Turning the lock on from You does not lock the member out at once.
    if (!widget.enabled && _locked) _locked = false;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    if (_asking || !mounted) return;
    _asking = true;
    final ok = await widget.unlock(widget.reason);
    _asking = false;
    if (ok && mounted) setState(() => _locked = false);
  }

  Future<void> _signOut(BuildContext context, LockSignOut out) async {
    if (_leaving) return;
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(out.label),
        content: Text(out.body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(out.cancelLabel)),
          TextButton(
            key: const ValueKey('app-lock-sign-out-yes'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(out.label),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _leaving = true);
    try {
      Feel.commit();
      await out.run();
      if (mounted) setState(() => _locked = false);
    } on Object catch (e) {
      // Still locked: nothing shows until it is unlocked or signed out.
      debugPrint('app lock: signing out failed: ${e.runtimeType}');
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = _locked;
    // The same tree locked or not, so the app under the lock is never
    // rebuilt: only stilled and shut off.
    return Stack(
      fit: StackFit.expand,
      children: [
        TickerMode(
          enabled: !locked,
          child: ExcludeFocus(
            excluding: locked,
            child: ExcludeSemantics(
              excluding: locked,
              child: IgnorePointer(
                ignoring: locked,
                child: _Locked(locked: locked, child: widget.child),
              ),
            ),
          ),
        ),
        if (locked)
          // Its own navigator (the sign-out question needs one) and its
          // own messenger (the app's notes stay under the lock).
          HeroControllerScope.none(
            child: ScaffoldMessenger(
              child: Navigator(
                key: const ValueKey('app-lock-navigator'),
                onDidRemovePage: (_) {},
                pages: [MaterialPage<void>(child: Builder(builder: _screen))],
              ),
            ),
          ),
      ],
    );
  }

  Widget _screen(BuildContext context) {
    final t = DutivaTokens.of(context);
    final out = widget.signOut;
    return PopScope(
      canPop: false,
      child: Scaffold(
        key: const ValueKey('app-locked'),
        backgroundColor: t.floor,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Space.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.lock, size: Space.xxl, color: t.navy),
                  const SizedBox(height: Space.lg),
                  Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(color: t.text1),
                  ),
                  const SizedBox(height: Space.xl),
                  FilledButton(
                    key: const ValueKey('app-lock-unlock'),
                    autofocus: true,
                    onPressed: _leaving ? null : _ask,
                    child: Text(widget.unlockLabel),
                  ),
                  if (out != null) ...[
                    const SizedBox(height: Space.sm),
                    TextButton(
                      key: const ValueKey('app-lock-sign-out'),
                      style: TextButton.styleFrom(foregroundColor: t.text2),
                      onPressed: _leaving ? null : () => _signOut(context, out),
                      child: _leaving
                          ? const SizedBox.square(
                              dimension: Space.lg,
                              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                            )
                          : Text(out.label),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
