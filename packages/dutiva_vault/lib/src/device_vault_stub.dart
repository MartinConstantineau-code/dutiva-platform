Never _unavailable() =>
    throw UnsupportedError('device vault files are unavailable in this browser');

Future<String> deviceVaultPath(String fileName) => _unavailable();

Future<void> quarantineNativeVault(String path) => _unavailable();
