// The app lock: when the member turns it on, the app asks for Face ID, a
// fingerprint or the device's own passcode on launch and whenever it comes
// back from the background, before anything shows. The device decides who
// may unlock it; the app never sees a fingerprint or a passcode. Offered
// only where the device supports it (not on Linux, for one). In the browser
// (ADR-0008) the same check is a passkey on the device's own authenticator
// (web_lock.dart).
//
// The same file sits in each app (apps/invest/lib, apps/wellness/lib);
// change both together.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:local_auth/local_auth.dart';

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
    // locked is the safe answer; the member can turn the lock off on a
    // device that cannot open it only by signing out (which erases this
    // device's copy).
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

/// Covers [child] while the app is locked, and locks it again whenever the
/// app goes to the background.
class AppLock extends StatefulWidget {
  const AppLock({
    super.key,
    required this.enabled,
    required this.child,
    required this.title,
    required this.unlockLabel,
    required this.reason,
    this.unlock = deviceUnlock,
    this.initiallyUnlocked = false,
  });

  /// The member turned the lock on.
  final bool enabled;
  final Widget child;
  final String title;
  final String unlockLabel;

  /// What the system's prompt says ("Unlock Dutiva Wellness").
  final String reason;
  final Unlocker unlock;

  /// The vault already asked for a passkey before the app opened.
  final bool initiallyUnlocked;

  @override
  State<AppLock> createState() => _AppLockState();
}

class _AppLockState extends State<AppLock> {
  late bool _locked = widget.enabled && !widget.initiallyUnlocked;
  bool _asking = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        if (widget.enabled) setState(() => _locked = true);
      },
      onResume: () {
        if (_locked) unawaited(_ask());
      },
    );
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  @override
  void didUpdateWidget(AppLock old) {
    super.didUpdateWidget(old);
    // Turning the lock on from You does not lock the member out at once.
    if (!widget.enabled && _locked) setState(() => _locked = false);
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

  @override
  Widget build(BuildContext context) {
    if (!_locked) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      key: const ValueKey('app-locked'),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 40, color: scheme.primary),
            const SizedBox(height: 16),
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 24),
            FilledButton(onPressed: _ask, child: Text(widget.unlockLabel)),
          ],
        ),
      ),
    );
  }
}
