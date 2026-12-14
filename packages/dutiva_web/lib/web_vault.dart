// The real core in the browser (ADR-0008, decision 5): its vault kept
// between visits. On a device the core opens a file and the keychain holds
// its key; this is the web's counterpart, and only the web build uses it.
export 'src/vault_recovery.dart';
export 'src/vault_save_warning.dart';
export 'src/web_vault_common.dart';
export 'src/web_vault_stub.dart' if (dart.library.js_interop) 'src/web_vault_web.dart';
