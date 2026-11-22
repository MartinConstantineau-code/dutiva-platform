/// Mira's mind on the member's phone (ADR-0016): Gemma 4 E2B, downloaded
/// once (a pinned Hugging Face revision, checked by SHA-256), run by
/// LiteRT-LM on the phone, answering the core's local-model calls on
/// `127.0.0.1` behind a token; in a browser, the same model's web build in
/// a worker on WebGPU, answered for at the same address by the web app's
/// service worker. The rules stay the core's (ADR-0012: its
/// prompt, the crisis rule, the history); this package only downloads,
/// starts and stops the model.
library;

import 'dart:async';

import 'package:flutter/services.dart';

import 'src/web_mind.dart';

/// The phone's model: where its download stands.
class PhoneMindState {
  const PhoneMindState({
    required this.state,
    this.done = 0,
    this.total = 0,
    this.why,
    this.model = PhoneMind.model,
  });

  /// Not Android, or no plugin.
  static const unsupported = PhoneMindState(state: 'unsupported');

  /// `unsupported` (this phone can't run it: [why] is `memory`, `abi`
  /// or `room`), `absent`, `downloading`, `waiting` (paused by the system:
  /// no Wi-Fi or no network), `checking`, `failed`, `ready`.
  final String state;

  /// Bytes downloaded so far, and the whole file.
  final int done;
  final int total;

  /// Why: the phone's shortfall, or the failure's code.
  final String? why;

  /// The model's name on the phone's server.
  final String model;

  bool get ready => state == 'ready';

  static PhoneMindState from(Object? raw) {
    if (raw is! Map) return unsupported;
    final m = Map<String, Object?>.from(raw);
    return PhoneMindState(
      state: (m['state'] as String?) ?? 'unsupported',
      done: (m['done'] as num?)?.toInt() ?? 0,
      total: (m['total'] as num?)?.toInt() ?? 0,
      why: m['why'] as String?,
      model: (m['model'] as String?) ?? PhoneMind.model,
    );
  }
}

/// The model in a browser (the web app's `mind/`): Gemma 4's web build in
/// a worker, on WebGPU. The core asks it at [PhoneMind.webAddress], where
/// the app's service worker answers for it.
abstract interface class WebMind {
  Future<PhoneMindState> state();
  Future<PhoneMindState> download();
  Future<PhoneMindState> remove();
  Stream<PhoneMindState> get updates;

  /// Whether the service worker answers for it on this page yet (not on
  /// the very first visit, before it controls the page).
  bool get answers;
}

/// Where the phone's model listens, for the core's local-model settings.
typedef PhoneMindServer = ({String url, String token, String model});

/// The phone's model, over the platform channel.
class PhoneMind {
  PhoneMind._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'mindState') _updates.add(PhoneMindState.from(call.arguments));
    });
  }

  static final instance = PhoneMind._();

  /// The model's name the core asks the phone's server for.
  static const model = 'gemma-4-e2b';

  /// The download's size, for the offer (2,588,147,712 bytes).
  static const size = 2588147712;

  /// Where the core asks the browser's model: the phone's own address,
  /// which the web app's service worker answers for (nothing listens
  /// there). No token: only this site's own pages reach it.
  static const webAddress = 'http://127.0.0.1:47321';

  static const _channel = MethodChannel('ca.dutiva/mind');
  final _updates = StreamController<PhoneMindState>.broadcast();

  /// The download's progress and its check, as they move.
  Stream<PhoneMindState> get updates => webMind?.updates ?? _updates.stream;

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<PhoneMindState> state() async =>
      await webMind?.state() ?? PhoneMindState.from(await _call<Object>('state'));

  /// Starts the download; on Wi-Fi only unless [wifiOnly] is false.
  Future<PhoneMindState> download({bool wifiOnly = true}) async =>
      // A browser can't tell Wi-Fi from mobile data: the screen says so.
      await webMind?.download() ??
      PhoneMindState.from(await _call<Object>('download', {'wifiOnly': wifiOnly}));

  /// Stops the server and deletes the model (or the download under way).
  Future<PhoneMindState> remove() async =>
      await webMind?.remove() ?? PhoneMindState.from(await _call<Object>('remove'));

  /// Starts the phone's model server; null until the model is ready.
  Future<PhoneMindServer?> start() async {
    if (webMind case final web?) {
      if (!(await web.state()).ready || !web.answers) return null;
      return (url: webAddress, token: '', model: model);
    }
    final raw = await _call<Object>('start');
    if (raw is! Map) return null;
    final url = raw['url'];
    final token = raw['token'];
    final name = raw['model'];
    if (url is! String || token is! String || name is! String) return null;
    return (url: url, token: token, model: name);
  }
}
