void configurePasskeyVault() {}

bool browserVaultPasskeysSupported() => false;

Future<bool> browserVaultIsSealed() async => false;

Future<bool> enrollVaultPasskey() async => false;

Future<bool> unlockWithVaultPasskey({bool opening = false}) async => false;

Future<bool> disableVaultPasskey() async => false;
