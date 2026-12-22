import 'package:flutter/widgets.dart';

/// Boots a product once and, after confirmed native-vault quarantine, boots it
/// again inside the same process. The callback handed to the app is complete
/// recovery: it fails before rebooting when quarantine fails.
class DeviceVaultRecoveryScope<T> extends StatefulWidget {
  const DeviceVaultRecoveryScope({
    super.key,
    required this.boot,
    required this.quarantine,
    required this.builder,
  });

  /// Starts the product boot. Called again only after quarantine succeeds.
  final Future<T> Function() boot;

  /// Moves the unreadable native vault out of its live path.
  final Future<void> Function() quarantine;

  /// Builds the product with its current boot and complete recovery callback.
  final Widget Function(Future<T> boot, Future<void> Function() resetDeviceCopy) builder;

  @override
  State<DeviceVaultRecoveryScope<T>> createState() => _DeviceVaultRecoveryScopeState<T>();
}

class _DeviceVaultRecoveryScopeState<T> extends State<DeviceVaultRecoveryScope<T>> {
  late Future<T> _boot;

  @override
  void initState() {
    super.initState();
    _boot = widget.boot();
  }

  Future<void> _reset() async {
    await widget.quarantine();
    if (!mounted) return;
    setState(() {
      _boot = widget.boot();
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(_boot, _reset);
}
