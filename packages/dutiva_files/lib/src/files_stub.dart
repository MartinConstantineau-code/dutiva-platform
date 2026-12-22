import 'dart:typed_data';

/// A file or directory could not be made owner-only. The write fails closed:
/// sensitive bytes are never written after this failure.
class OwnerOnlyFileFailure implements Exception {
  const OwnerOnlyFileFailure();

  @override
  String toString() => 'owner-only file unavailable';
}

Never _unavailable() => throw UnsupportedError('files are unavailable in this browser');

Future<void> makeFileOwnerOnly(String path) async => _unavailable();

Future<bool> createOwnerOnlyDirectoryExclusive(String path) async => _unavailable();

Future<void> createOwnerOnlyDirectory(String path) async => _unavailable();

Future<void> makeDirectoryOwnerOnly(String path) async => _unavailable();

Future<String> writeOwnerOnlyBytes(
  String path,
  Uint8List bytes, {
  bool flush = false,
  bool replace = false,
}) async => _unavailable();

Future<String> writeOwnerOnlyString(
  String path,
  String contents, {
  bool flush = false,
  bool replace = false,
}) async => _unavailable();

Future<String> writeOwnerOnlyStream(
  String path,
  Stream<Uint8List> chunks, {
  bool replace = false,
}) => _unavailable();
