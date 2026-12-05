import 'package:flutter/foundation.dart';

export 'passkey_vault_stub.dart' if (dart.library.js_interop) 'passkey_vault_web.dart';

/// Use a separate preview origin with test data for ADR-0032.
const passkeyVaultPreview =
    kIsWeb &&
    bool.fromEnvironment('DUTIVA_VAULT_PASSKEY_PREVIEW') &&
    !bool.fromEnvironment('DUTIVA_PREVIEW');
