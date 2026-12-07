// Memory retrieval's neural embedding model (Blink), distributed through
// the shared model store (ADR-0030). The package downloads nothing by
// itself: an app starts [EmbeddingModels.download] only after the person
// says yes. Files are public, pinned by revision and SHA-256, and never
// carry anything derived from a person.

import 'dart:typed_data';

import 'embedding_models_io.dart'
    if (dart.library.js_interop) 'embedding_models_web.dart'
    as platform;

/// Blink's small config, pinned beside the two downloaded files. It is
/// public model metadata, not a secret and not user data.
const blinkConfigJson =
    '{\r\n    "max_length": 8192,\r\n    "normalize": true,\r\n    "embedding_dtype": "int8"\r\n}\r\n';

/// Blink's two files, about 76 MB together.
const blinkEmbeddingBytesTotal = 75647888;

/// Where the embedding package stands.
class EmbeddingModelState {
  const EmbeddingModelState({required this.state, this.done = 0, this.total = 0, this.why});

  final String state;
  final int done;
  final int total;
  final String? why;

  bool get ready => state == 'ready';
  bool get moving => state == 'downloading' || state == 'checking';

  static const absent = EmbeddingModelState(state: 'absent');
  static const unsupported = EmbeddingModelState(state: 'unsupported');
}

/// The model package's bytes, handed once to the app's core. [config] is
/// UTF-8 JSON; the other two are the verified shared-store files.
class EmbeddingModelBytes {
  const EmbeddingModelBytes({required this.tokenizer, required this.weights, required this.config});

  final Uint8List tokenizer;
  final Uint8List weights;
  final Uint8List config;
}

/// The embedding model package on this device.
abstract interface class EmbeddingModels {
  Future<EmbeddingModelState> state();

  /// Downloads the pinned files, resuming partial files where the host
  /// permits it, checking both hashes before either may be used.
  Stream<EmbeddingModelState> download({bool wifiOnly = true});

  /// The verified bytes, or null until both files are ready.
  Future<EmbeddingModelBytes?> bytes();

  /// Removes this app's listing/copy. On a shared store the shared file
  /// itself remains while another installed Dutiva app lists it.
  Future<EmbeddingModelState> remove();
}

/// A platform where the package cannot yet use the shared store.
class UnsupportedEmbeddingModels implements EmbeddingModels {
  const UnsupportedEmbeddingModels();

  @override
  Future<EmbeddingModelState> state() async => EmbeddingModelState.unsupported;
  @override
  Stream<EmbeddingModelState> download({bool wifiOnly = true}) async* {
    yield EmbeddingModelState.unsupported;
  }

  @override
  Future<EmbeddingModelBytes?> bytes() async => null;
  @override
  Future<EmbeddingModelState> remove() async => EmbeddingModelState.unsupported;
}

/// The platform implementation.
EmbeddingModels embeddingModels() => platform.embeddingModels();
