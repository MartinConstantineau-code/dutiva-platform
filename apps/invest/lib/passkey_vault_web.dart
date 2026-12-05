import 'dart:js_interop';

@JS('dutivaInvestVault')
external _PasskeyVault? get _vault;

extension type _PasskeyVault(JSObject _) implements JSObject {
  external void configure(bool enabled);
  external bool supported();
  external JSPromise<JSBoolean> sealed();
  external JSPromise<JSBoolean> enroll();
  external JSPromise<JSBoolean> unlock(bool opening);
  external JSPromise<JSBoolean> disable();
}

void configurePasskeyVault() => _vault?.configure(true);

bool browserVaultPasskeysSupported() => _vault?.supported() ?? false;

Future<bool> browserVaultIsSealed() async {
  try {
    return (await _vault?.sealed().toDart)?.toDart ?? false;
  } on Object {
    // The regular vault opener will report storage errors.
    return false;
  }
}

Future<bool> enrollVaultPasskey() async => (await _vault?.enroll().toDart)?.toDart ?? false;

Future<bool> unlockWithVaultPasskey({bool opening = false}) async =>
    (await _vault?.unlock(opening).toDart)?.toDart ?? false;

Future<bool> disableVaultPasskey() async => (await _vault?.disable().toDart)?.toDart ?? false;
