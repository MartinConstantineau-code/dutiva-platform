import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('performance')
external _Performance get _performance;

extension type _Performance(JSObject _) implements JSObject {
  external double now();
}

/// Notes when the vault was ready, as `dutivaVaultReadyMs` on the page.
void markVaultReady() =>
    globalContext.setProperty('dutivaVaultReadyMs'.toJS, _performance.now().toJS);
