// Blink in the browser, through the page's device_ai.js shared-store
// bridge. The browser can't tell Wi-Fi from mobile data, so [wifiOnly]
// is advisory only here; the download itself is still started only by
// the person's button.

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'embedding_models.dart';

@JS('dutivaDeviceAi')
external _Ai? get _ai;

extension type _Ai(JSObject _) implements JSObject {
  external JSPromise<JSAny?> blinkState();
  external JSPromise<JSAny?> downloadBlink();
  external JSPromise<JSAny?> blinkBytes();
  external JSPromise<JSAny?> removeBlink();
  external void onBlinkUpdate(JSFunction f);
}

extension type _BlinkBytes(JSObject _) implements JSObject {
  external JSArrayBuffer get tokenizer;
  external JSArrayBuffer get weights;
}

EmbeddingModelState _state(JSAny? value) {
  final m = value.dartify();
  if (m is! Map) return EmbeddingModelState.unsupported;
  return EmbeddingModelState(
    state: '${m['state']}',
    done: (m['done'] as num?)?.toInt() ?? 0,
    total: (m['total'] as num?)?.toInt() ?? blinkEmbeddingBytesTotal,
    why: m['why'] as String?,
  );
}

class WebEmbeddingModels implements EmbeddingModels {
  const WebEmbeddingModels();

  @override
  Future<EmbeddingModelState> state() async {
    final ai = _ai;
    if (ai == null) return EmbeddingModelState.unsupported;
    try {
      return _state(await ai.blinkState().toDart);
    } on Object {
      return EmbeddingModelState.unsupported;
    }
  }

  @override
  Stream<EmbeddingModelState> download({bool wifiOnly = true}) {
    final ai = _ai;
    if (ai == null) return Stream.value(EmbeddingModelState.unsupported);
    final out = StreamController<EmbeddingModelState>();
    out.add(const EmbeddingModelState(state: 'downloading', total: blinkEmbeddingBytesTotal));
    ai.onBlinkUpdate(
      ((JSAny? s) {
        if (!out.isClosed) out.add(_state(s));
      }).toJS,
    );
    ai.downloadBlink().toDart.then(
      (s) {
        if (!out.isClosed) {
          out.add(_state(s));
          unawaited(out.close());
        }
      },
      onError: (Object _) {
        if (!out.isClosed) {
          out.add(
            const EmbeddingModelState(
              state: 'failed',
              total: blinkEmbeddingBytesTotal,
              why: 'download',
            ),
          );
          unawaited(out.close());
        }
      },
    );
    return out.stream;
  }

  @override
  Future<EmbeddingModelBytes?> bytes() async {
    final ai = _ai;
    if (ai == null) return null;
    final value = await ai.blinkBytes().toDart;
    if (value == null) return null;
    final bytes = value as _BlinkBytes;
    return EmbeddingModelBytes(
      tokenizer: bytes.tokenizer.toDart.asUint8List(),
      weights: bytes.weights.toDart.asUint8List(),
      config: Uint8List.fromList(utf8.encode(blinkConfigJson)),
    );
  }

  @override
  Future<EmbeddingModelState> remove() async {
    final ai = _ai;
    if (ai == null) return EmbeddingModelState.unsupported;
    return _state(await ai.removeBlink().toDart);
  }
}

EmbeddingModels embeddingModels() => const WebEmbeddingModels();
