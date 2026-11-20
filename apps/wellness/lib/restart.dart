// Opening the app again (ADR-0012): after the member switches servers, the
// core must open against the new one, with that server's own vault. On a
// device the app's whole tree is built afresh around a new boot; in the
// browser the page reloads, so the old vault's window lock and keeper go
// with it.

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import 'page_address.dart';

/// Re-opens the app: a fresh boot, as at launch.
class AppRestart extends InheritedWidget {
  const AppRestart({super.key, required this.restart, required super.child});

  /// Opens the app again.
  final VoidCallback restart;

  /// The app's restart, where the app provides one (tests may not).
  static VoidCallback? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppRestart>()?.restart;

  @override
  bool updateShouldNotify(AppRestart oldWidget) => restart != oldWidget.restart;
}

/// Holds the app and builds it again, from a new boot, on [AppRestart].
class RestartHost extends StatefulWidget {
  const RestartHost({super.key, required this.builder, this.beforeRestart});

  /// Closes what the running app holds (its vault) before it opens again.
  final Future<void> Function()? beforeRestart;

  /// Builds the app, starting its boot afresh each time it is called.
  final Widget Function() builder;

  @override
  State<RestartHost> createState() => _RestartHostState();
}

class _RestartHostState extends State<RestartHost> {
  Key _key = UniqueKey();
  late Widget _app = widget.builder();

  Future<void> _restart() async {
    try {
      await widget.beforeRestart?.call();
    } on Object {
      // Closing is best effort: the new boot goes ahead regardless.
    }
    if (kIsWeb) {
      reloadPage();
      return;
    }
    if (!mounted) return;
    setState(() {
      _key = UniqueKey();
      _app = widget.builder();
    });
  }

  @override
  Widget build(BuildContext context) => AppRestart(
    restart: _restart,
    child: KeyedSubtree(key: _key, child: _app),
  );
}
