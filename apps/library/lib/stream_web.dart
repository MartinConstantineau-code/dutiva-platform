import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'stream.dart';

@JS('MediaSource')
external JSAny? get _mediaSourceClass;

/// Whether this browser streams [mime] through Media Source Extensions.
bool canStream(String mime) => _mediaSourceClass != null && web.MediaSource.isTypeSupported(mime);

Streamer? openStream(StreamPlan plan) =>
    canStream(plan.mime) ? (_MseStreamer(plan)..start()) : null;

/// How far ahead of the playhead to keep, and how much behind to let go.
const _ahead = 30.0;
const _behind = 60.0;

class _MseStreamer implements Streamer {
  _MseStreamer(this.plan);

  final StreamPlan plan;
  final _source = web.MediaSource();
  late final String _url = web.URL.createObjectURL(_source);
  web.SourceBuffer? _buffer;
  Duration Function()? _position;
  var _next = 0;
  var _gen = 0;
  var _disposed = false;
  var _ended = false;

  @override
  Uri get uri => Uri.parse(_url);

  @override
  void watch(Duration Function() position) => _position = position;

  void start() {
    void opened(web.Event _) {
      if (_buffer != null || _disposed) return;
      final b = _source.addSourceBuffer(plan.mime);
      _buffer = b;
      _source.duration = plan.durationMs / 1000;
      unawaited(_feed());
    }

    _source.addEventListener('sourceopen', opened.toJS);
  }

  Future<void> _settled() async {
    final b = _buffer!;
    if (!b.updating) return;
    final done = Completer<bool>();
    void end(web.Event _) {
      if (!done.isCompleted) done.complete(true);
    }

    void failed(web.Event _) {
      if (!done.isCompleted) done.complete(false);
    }

    final ok = end.toJS;
    final bad = failed.toJS;
    b.addEventListener('updateend', ok);
    b.addEventListener('error', bad);
    // An abort is the seek below interrupting its own append, not a
    // media failure; treating it as one would cost every seek a second.
    b.addEventListener('abort', ok);
    if (!b.updating && !done.isCompleted) done.complete(true);
    final settled = await done.future;
    b.removeEventListener('updateend', ok);
    b.removeEventListener('error', bad);
    b.removeEventListener('abort', ok);
    if (!settled) throw StateError('media append failed');
  }

  Future<void> _append(Uint8List bytes) async {
    await _settled();
    _buffer!.appendBuffer(bytes.toJS);
    await _settled();
  }

  /// The buffered stretch around [t], or null.
  (double, double)? _around(double t) {
    final r = _buffer!.buffered;
    for (var i = 0; i < r.length; i++) {
      final a = r.start(i);
      final b = r.end(i);
      if (t >= a - 0.3 && t <= b + 0.05) return (a, b);
    }
    return null;
  }

  int _segmentFor(double t) {
    final ms = (t * 1000).round();
    var i = 0;
    while (i + 1 < plan.startsMs.length && plan.startsMs[i + 1] <= ms) {
      i++;
    }
    return i;
  }

  Future<void> _feed() async {
    var initSent = false;
    while (!_disposed) {
      try {
        if (!initSent) {
          await _append(plan.init);
          initSent = true;
        }
        while (!_disposed) {
          final t = (_position?.call() ?? Duration.zero).inMicroseconds / 1e6;
          final here = _around(t);
          if (here == null) {
            // Nothing buffered where the player is: a seek, or the start.
            final want = _segmentFor(t);
            if (want != _next) {
              _gen++;
              if (_buffer!.updating) _buffer!.abort();
              _next = want;
              _ended = false;
            }
          }
          final ahead = here == null ? 0.0 : here.$2 - t;
          if (_next >= plan.startsMs.length || ahead > _ahead) {
            if (_next >= plan.startsMs.length && !_ended && !_buffer!.updating) {
              _ended = true;
              if (_source.readyState == 'open') _source.endOfStream();
            }
            await Future<void>.delayed(const Duration(milliseconds: 200));
            continue;
          }
          final gen = _gen;
          final n = _next;
          final bytes = await plan.fragment(n);
          if (_disposed || gen != _gen) continue;
          await _append(bytes);
          if (gen == _gen) _next = n + 1;
          // Let go of what is long behind.
          final r = _buffer!.buffered;
          if (r.length > 0 && r.start(0) < t - _behind) {
            await _settled();
            _buffer!.remove(r.start(0), t - _behind / 2);
            await _settled();
          }
        }
      } on Object {
        // A server going away, a seek racing an append, or a browser's
        // media error must not end the feed silently: wait and try the
        // same place again while the player is open.
        if (_disposed) return;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    web.URL.revokeObjectURL(_url);
  }
}
