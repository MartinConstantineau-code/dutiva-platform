// Sync recovery triggers shared by the offline-first apps. Domain order,
// conflict handling and server admission remain in each product core; this
// widget only decides when the thin client asks for another sync.

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';

/// Runs [sync] when the app returns to the foreground, when connectivity
/// reports any network again, and every [every] while this part of the app
/// remains open. [onPause] and [onResume] let an app keep its own lifecycle
/// housekeeping beside the sync trigger.
class SyncTriggers extends StatefulWidget {
  const SyncTriggers({
    super.key,
    required this.sync,
    required this.child,
    this.every = defaultEvery,
    this.connectivity,
    this.onPause,
    this.onResume,
  });

  /// How often an open app syncs on its own.
  static const defaultEvery = Duration(minutes: 15);

  /// The app's coalesced sync. It must keep its own durable-work and error
  /// rules; this trigger does not inspect or change them.
  final Future<void> Function() sync;

  /// How often [sync] is asked while open.
  final Duration every;

  /// The connectivity events to use, injectable for a test. Null uses the
  /// platform's stream.
  final Stream<List<ConnectivityResult>>? connectivity;

  /// Lifecycle housekeeping the app already owns.
  final void Function()? onPause;
  final void Function()? onResume;

  /// The app underneath the triggers.
  final Widget child;

  @override
  State<SyncTriggers> createState() => _SyncTriggersState();
}

class _SyncTriggersState extends State<SyncTriggers> {
  late final AppLifecycleListener _lifecycle;
  late Timer _every;
  StreamSubscription<List<ConnectivityResult>>? _connectivity;

  Stream<List<ConnectivityResult>> get _events =>
      widget.connectivity ?? Connectivity().onConnectivityChanged;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: () => widget.onPause?.call(),
      onResume: () {
        widget.onResume?.call();
        _ask();
      },
    );
    _every = Timer.periodic(widget.every, (_) => _ask());
    _listen();
  }

  void _listen() {
    _connectivity = _events.listen(
      (results) {
        if (results.any((result) => result != ConnectivityResult.none)) _ask();
      },
      // A platform without a connectivity implementation still gets the
      // foreground and periodic triggers; the error is not app state.
      onError: (Object error) => debugPrint('sync connectivity failed: ${error.runtimeType}'),
    );
  }

  void _ask() {
    unawaited(widget.sync());
  }

  @override
  void didUpdateWidget(SyncTriggers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.every != widget.every) {
      _every.cancel();
      _every = Timer.periodic(widget.every, (_) => _ask());
    }
    if (oldWidget.connectivity != widget.connectivity) {
      unawaited(_connectivity?.cancel());
      _listen();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _every.cancel();
    unawaited(_connectivity?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
