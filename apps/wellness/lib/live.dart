// Live updates for a screen: while the server's live channel is up, the
// screen fetches again when it says something changed; while it is not
// (refused, offline, lost), the screen polls every 45 s and tries the
// channel again. The rules (topics, ids, the heartbeat) live in the core.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';

import 'core_port.dart';

class LiveRefresh {
  LiveRefresh({
    required this.core,
    required this.topic,
    this.id,
    required this.onChange,
    this.visible,
    this.every = const Duration(seconds: 45),
  }) {
    _watch();
    _poll = Timer.periodic(every, (_) {
      if (_live || !(visible?.call() ?? true)) return;
      onChange();
      _watch();
    });
  }

  final CorePort core;

  /// `space`, `note_thread` or `member`.
  final String topic;
  final String? id;
  final void Function() onChange;

  /// False while the screen is hidden (another tab): no polling then.
  final bool Function()? visible;
  final Duration every;

  late final Timer _poll;
  StreamSubscription<LiveEvent>? _sub;
  bool _live = false;
  bool _closed = false;

  /// The channel is up: the screen need not poll.
  bool get live => _live;

  void _watch() {
    if (_sub != null || _closed) return;
    try {
      _sub = core
          .liveWatch(topic, id: id)
          .listen(
            (e) {
              switch (e) {
                case LiveEvent.live:
                  _live = true;
                case LiveEvent.changed:
                  _live = true;
                  onChange();
                case LiveEvent.ended:
                  _end();
              }
            },
            onError: (Object _) => _end(),
            onDone: _end,
          );
    } on Object {
      _end();
    }
  }

  void _end() {
    _live = false;
    final sub = _sub;
    _sub = null;
    sub?.cancel();
  }

  void dispose() {
    _closed = true;
    _poll.cancel();
    _end();
  }
}
