// Native encrypted-vault recovery. Recovery never silently deletes the
// unreadable copy: it is moved aside, a fresh boot opens a new copy, and the
// member is told what cannot be carried into it.

export 'src/device_vault_stub.dart' if (dart.library.io) 'src/device_vault_io.dart';
export 'src/device_vault_recovery.dart';
export 'src/device_vault_scope.dart';
export 'src/native_key_stub.dart' if (dart.library.io) 'src/native_key_io.dart';
