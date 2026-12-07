// Blink on a phone or desktop. Desktop builds use the per-user shared
// folder directly; Android/iOS expose the same shared-store operations
// through small method-channel calls. When sharing is off, files stay in
// the app's own local model folder and are never entered in a manifest.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'embedding_models.dart';
import 'model_store.dart';

/// The Android/iOS shared store over the plugin's small file API. The
/// native side owns peer access and the manifest; Dart still verifies a
/// local fallback itself before loading it.
class NativeModelStore implements ModelStore {
  NativeModelStore();

  bool _sharing = true;

  Map<String, Object?> _pin(ModelPin pin) => {
    'name': pin.name,
    'revision': pin.revision,
    'file': pin.file,
    'size': pin.size,
    'sha256': pin.sha256,
  };

  Future<Object?> _call(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<Object>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  bool get sharing => _sharing;
  @override
  set sharing(bool on) {
    _sharing = on;
    unawaited(_channel.invokeMethod<Object>('setModelsSharing', {'on': on}));
  }

  @override
  Future<List<ModelEntry>> entries() async => const [];

  @override
  Future<File?> find(ModelPin pin) async {
    if (!sharing) return null;
    final path = (await _call('sharedModelFile', _pin(pin))) as String?;
    return path == null ? null : File(path);
  }

  @override
  Future<File?> offer(ModelPin pin, File file) async {
    if (!sharing) return null;
    final path = (await _call('sharedModelOffer', {..._pin(pin), 'path': file.path})) as String?;
    return path == null ? null : File(path);
  }

  @override
  Future<void> use(ModelPin pin) => _call('sharedModelUse', _pin(pin)).then((_) {});

  @override
  Future<Set<String>> apps(ModelPin pin) async {
    final apps = (await _call('sharedModelApps', _pin(pin))) as List?;
    return {for (final app in apps ?? const []) '$app'};
  }

  @override
  Future<ModelRemoval> unuse(ModelPin pin) async {
    final result = (await _call('sharedModelUnuse', _pin(pin))) as Map?;
    final apps = result?['apps'] as List? ?? const [];
    return ModelRemoval(kept: apps.isNotEmpty, apps: {for (final app in apps) '$app'});
  }

  @override
  ModelPin? pinFor(String sha256) => blinkPins().where((p) => p.sha256 == sha256).firstOrNull;
}

const _channel = MethodChannel('dutiva_device_ai');

/// The platform implementation. [localDir] is injectable in tests.
class IoEmbeddingModels implements EmbeddingModels {
  IoEmbeddingModels({required this.store, required this.localDir, HttpClient? client})
    : _client = client ?? HttpClient();

  factory IoEmbeddingModels.platform() {
    final store = Platform.isAndroid || Platform.isIOS ? NativeModelStore() : modelStore();
    return IoEmbeddingModels(store: store, localDir: _platformLocalDir(store));
  }

  final ModelStore store;
  final Future<Directory> localDir;
  final HttpClient _client;
  int _done = 0;
  String _now = 'absent';

  static Future<Directory> _platformLocalDir(ModelStore store) async {
    try {
      final path = await _channel.invokeMethod<String>('modelLocalDir');
      if (path != null && path.isNotEmpty) return Directory(path);
    } on MissingPluginException {
      // Desktop: keep an unmanifested private copy beside the public
      // store. It is still a pinned public model file, never user data.
    }
    if (store is IoModelStore) return Directory('${store.dir.path}/.private-${store.appId}');
    return Directory('${Directory.systemTemp.path}/dutiva-models');
  }

  static List<ModelPin> get _pins => blinkPins();

  Future<File> _local(ModelPin pin) async => File('${(await localDir).path}/${pin.sha256}');
  Future<File> _mark(ModelPin pin) async => File('${(await localDir).path}/${pin.sha256}.mark');
  Future<File> _part(ModelPin pin) async => File('${(await localDir).path}/${pin.sha256}.part');

  Future<bool> _localVerified(ModelPin pin) async {
    final file = await _local(pin);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file || stat.size != pin.size) return false;
    try {
      final mark = jsonDecode(await (await _mark(pin)).readAsString());
      if (mark is Map &&
          mark['size'] == stat.size &&
          mark['mtime'] == stat.modified.millisecondsSinceEpoch) {
        return true;
      }
    } on Object {
      // Hash it below.
    }
    if (await IoModelStore.hash(file) != pin.sha256) return false;
    await (await localDir).create(recursive: true);
    await (await _mark(pin)).writeAsString(
      jsonEncode({'size': stat.size, 'mtime': stat.modified.millisecondsSinceEpoch}),
    );
    return true;
  }

  Future<File?> _fileFor(ModelPin pin) async {
    final shared = await store.find(pin);
    if (shared != null) {
      await store.use(pin);
      return shared;
    }
    return await _localVerified(pin) ? _local(pin) : null;
  }

  @override
  Future<EmbeddingModelState> state() async {
    if (_now == 'downloading' || _now == 'checking') {
      return EmbeddingModelState(state: _now, done: _done, total: blinkEmbeddingBytesTotal);
    }
    for (final pin in _pins) {
      if (await _fileFor(pin) == null) {
        return EmbeddingModelState(state: 'absent', done: 0, total: blinkEmbeddingBytesTotal);
      }
    }
    return EmbeddingModelState(
      state: 'ready',
      done: blinkEmbeddingBytesTotal,
      total: blinkEmbeddingBytesTotal,
    );
  }

  @override
  Stream<EmbeddingModelState> download({bool wifiOnly = true}) async* {
    if (await state() case final s when s.ready) {
      yield s;
      return;
    }
    _now = 'downloading';
    _done = 0;
    try {
      if (wifiOnly) {
        final unmetered = await _channel
            .invokeMethod<bool>('onUnmeteredNetwork')
            .catchError((_) => null);
        // Android answers. A desktop or a platform without the method
        // can't tell Wi-Fi from another unmetered connection, so the
        // person's explicit yes is enough there.
        if (unmetered == false) throw StateError('wifi');
      }
      await (await localDir).create(recursive: true);
      for (final pin in _pins) {
        if (await _fileFor(pin) != null) {
          _done += pin.size;
          yield EmbeddingModelState(
            state: 'downloading',
            done: _done,
            total: blinkEmbeddingBytesTotal,
          );
          continue;
        }
        final part = await _part(pin);
        var start = await part.exists() ? await part.length() : 0;
        if (start > pin.size) {
          await part.delete();
          start = 0;
        }
        final request = await _client.getUrl(pin.source);
        if (start > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-');
        final response = await request.close();
        if (response.statusCode == HttpStatus.ok && start > 0) {
          await part.delete();
          start = 0;
        } else if (response.statusCode != HttpStatus.ok &&
            response.statusCode != HttpStatus.partialContent) {
          throw StateError('download_${response.statusCode}');
        }
        final out = await part.open(mode: start > 0 ? FileMode.append : FileMode.write);
        try {
          await for (final chunk in response) {
            await out.writeFrom(chunk);
            _done += chunk.length;
            yield EmbeddingModelState(
              state: 'downloading',
              done: _done,
              total: blinkEmbeddingBytesTotal,
            );
          }
        } finally {
          await out.close();
        }
        if (await part.length() != pin.size) throw StateError('download_short');
        _now = 'checking';
        yield EmbeddingModelState(state: 'checking', done: _done, total: blinkEmbeddingBytesTotal);
        if (await IoModelStore.hash(part) != pin.sha256) {
          await part.delete();
          throw StateError('checksum');
        }
        final offered = await store.offer(pin, part);
        if (offered == null) {
          final local = await _local(pin);
          if (await local.exists()) await local.delete();
          await part.rename(local.path);
          await _localVerified(pin);
        }
      }
      _now = 'ready';
      yield EmbeddingModelState(
        state: 'ready',
        done: blinkEmbeddingBytesTotal,
        total: blinkEmbeddingBytesTotal,
      );
    } on Object catch (e) {
      _now = 'failed';
      yield EmbeddingModelState(
        state: 'failed',
        done: 0,
        total: blinkEmbeddingBytesTotal,
        why: e is StateError ? e.message : 'download',
      );
    }
  }

  @override
  Future<EmbeddingModelBytes?> bytes() async {
    final tokenizer = await _fileFor(blinkTokenizerPin());
    final weights = await _fileFor(blinkWeightsPin());
    if (tokenizer == null || weights == null) return null;
    return EmbeddingModelBytes(
      tokenizer: await tokenizer.readAsBytes(),
      weights: await weights.readAsBytes(),
      config: Uint8List.fromList(utf8.encode(blinkConfigJson)),
    );
  }

  @override
  Future<EmbeddingModelState> remove() async {
    for (final pin in _pins) {
      await store.unuse(pin);
      for (final file in [await _local(pin), await _mark(pin), await _part(pin)]) {
        if (await file.exists()) await file.delete();
      }
    }
    _now = 'absent';
    _done = 0;
    return EmbeddingModelState(state: 'absent', done: 0, total: blinkEmbeddingBytesTotal);
  }
}

EmbeddingModels embeddingModels() =>
    // iOS's App Group store is not built yet; unsupported is honest, and
    // keeps a temporary sandbox copy from pretending to be ADR-0030.
    Platform.isIOS ? const UnsupportedEmbeddingModels() : IoEmbeddingModels.platform();
