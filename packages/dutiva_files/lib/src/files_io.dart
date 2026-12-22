// Owner-only files on desktop platforms with shared filesystems.
//
// Plaintext exports and sealed Library bytes are never for another account on
// the machine. Mobile sandboxes and Windows profile ACLs already scope the
// files; desktop Linux and macOS need explicit POSIX modes.

import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// A file or directory could not be made owner-only. The write fails closed:
/// sensitive bytes are never written after this failure.
class OwnerOnlyFileFailure implements Exception {
  const OwnerOnlyFileFailure();

  @override
  String toString() => 'owner-only file unavailable';
}

bool get _posixDesktop => Platform.isLinux || Platform.isMacOS;

int _modeCall(int Function(ffi.Pointer<Utf8>, int) call, String path, int mode) {
  final native = path.toNativeUtf8();
  try {
    return call(native, mode);
  } finally {
    calloc.free(native);
  }
}

void _chmod(String path, int mode) {
  if (_modeCall(_chmodPosix, path, mode) != 0) throw const OwnerOnlyFileFailure();
}

/// Tightens an existing file to owner read/write (`0600`) on desktop Linux
/// and macOS. Other platforms rely on the sandbox or profile ACL.
Future<void> makeFileOwnerOnly(String path) async {
  if (!_posixDesktop) return;
  final stat = await FileStat.stat(path);
  if ((stat.mode & 0x1ff) == 0x180) return;
  _chmod(path, 0x180);
  final tightened = await FileStat.stat(path);
  if ((tightened.mode & 0x1ff) != 0x180) throw const OwnerOnlyFileFailure();
}

/// Creates [path] as an owner-only directory only when no filesystem object
/// already holds that exact name. Returns false when a directory was already
/// there; a non-directory occupant or creation failure fails closed. The
/// creation itself is the atomic race boundary.
Future<bool> createOwnerOnlyDirectoryExclusive(String path) async {
  if (_posixDesktop) {
    if (_modeCall(_mkdirPosix, path, 0x1c0) == 0) {
      await makeDirectoryOwnerOnly(path);
      return true;
    }
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.directory) return false;
    throw const OwnerOnlyFileFailure();
  }
  try {
    await Directory(path).create();
    return true;
  } on FileSystemException {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.directory) return false;
    throw const OwnerOnlyFileFailure();
  }
}

/// Creates a directory owner-only where the platform supports it, or verifies
/// and tightens one already there. A final-component link or non-directory
/// fails closed: it must never redirect plaintext into another directory.
Future<void> createOwnerOnlyDirectory(String path) async {
  final type = await FileSystemEntity.type(path, followLinks: false);
  if (type != FileSystemEntityType.notFound && type != FileSystemEntityType.directory) {
    throw const OwnerOnlyFileFailure();
  }
  if (type == FileSystemEntityType.notFound) {
    if (_posixDesktop) {
      if (_modeCall(_mkdirPosix, path, 0x1c0) != 0 &&
          await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.directory) {
        throw const OwnerOnlyFileFailure();
      }
    } else {
      await Directory(path).create();
    }
  }
  await makeDirectoryOwnerOnly(path);
}

/// Tightens an existing directory to owner access (`0700`) on desktop Linux
/// and macOS. Other platforms rely on the sandbox or profile ACL.
Future<void> makeDirectoryOwnerOnly(String path) async {
  if (!_posixDesktop) return;
  final stat = await FileStat.stat(path);
  if ((stat.mode & 0x1ff) == 0x1c0) return;
  _chmod(path, 0x1c0);
  final tightened = await FileStat.stat(path);
  if ((tightened.mode & 0x1ff) != 0x1c0) throw const OwnerOnlyFileFailure();
}

typedef _NativeOpen = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Int32, ffi.VarArgs<(ffi.Int32,)>);
typedef _DartOpen = int Function(ffi.Pointer<Utf8>, int, int);
typedef _NativeClose = ffi.Int32 Function(ffi.Int32);
typedef _DartClose = int Function(int);
typedef _NativeModeCall32 = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Uint32);
typedef _NativeModeCall16 = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Uint16);
typedef _DartModeCall = int Function(ffi.Pointer<Utf8>, int);

final ffi.DynamicLibrary _libc = ffi.DynamicLibrary.open(
  Platform.isMacOS ? '/usr/lib/libc.dylib' : 'libc.so.6',
);
final _open = _libc.lookup('open').cast<ffi.NativeFunction<_NativeOpen>>().asFunction<_DartOpen>();
final _close = _libc
    .lookup('close')
    .cast<ffi.NativeFunction<_NativeClose>>()
    .asFunction<_DartClose>();
final _chmodPosix = Platform.isMacOS
    ? _libc
          .lookup('chmod')
          .cast<ffi.NativeFunction<_NativeModeCall16>>()
          .asFunction<_DartModeCall>()
    : _libc
          .lookup('chmod')
          .cast<ffi.NativeFunction<_NativeModeCall32>>()
          .asFunction<_DartModeCall>();
final _mkdirPosix = Platform.isMacOS
    ? _libc
          .lookup('mkdir')
          .cast<ffi.NativeFunction<_NativeModeCall16>>()
          .asFunction<_DartModeCall>()
    : _libc
          .lookup('mkdir')
          .cast<ffi.NativeFunction<_NativeModeCall32>>()
          .asFunction<_DartModeCall>();

/// Creates [path] owner-only in the same filesystem operation on POSIX.
/// Dart's file API has no creation mode, and tightening after creation would
/// leave another local account a race to keep the empty file open until the
/// sensitive bytes arrive.
void _createOwnerOnly(String path) {
  if (!_posixDesktop) {
    File(path).createSync(exclusive: true);
    return;
  }
  final flags = Platform.isMacOS
      ? 0x0001 |
            0x0200 |
            0x0800 // O_WRONLY | O_CREAT | O_EXCL
      : 0x0001 | 0x0040 | 0x0080;
  final native = path.toNativeUtf8();
  int fd;
  try {
    fd = _open(native, flags, 0x180);
  } finally {
    calloc.free(native);
  }
  if (fd < 0) throw const OwnerOnlyFileFailure();
  if (_close(fd) != 0) throw const OwnerOnlyFileFailure();
}

Future<String> _writeOwnerOnly(
  String path,
  bool replace,
  Future<File> Function(File file) write,
) async {
  final target = File(path);
  if (!replace &&
      await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.notFound) {
    throw FileSystemException('file already exists', path);
  }
  final nonce = Random.secure().nextInt(0xffffffff).toRadixString(16);
  final part = File('$path.dutiva-$pid-$nonce.part');
  var created = false;
  try {
    _createOwnerOnly(part.path);
    created = true;
    // POSIX creation can be stricter than `0600` under an unusual umask, so
    // repair it before writing. Creation never grants more than `0600`; on
    // other platforms the sandbox or profile ACL is the boundary.
    await makeFileOwnerOnly(part.path);
    await write(part);
    if (Platform.isWindows &&
        replace &&
        await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.notFound) {
      await target.delete();
    }
    if (!replace &&
        await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.notFound) {
      throw FileSystemException('file already exists', path);
    }
    await part.rename(path);
    return path;
  } on Object {
    if (created) {
      try {
        if (await FileSystemEntity.type(part.path, followLinks: false) !=
            FileSystemEntityType.notFound) {
          await part.delete();
        }
      } on Object {
        // The original failure is the useful one.
      }
    }
    rethrow;
  }
}

/// Writes [bytes] through an owner-only sibling temporary file at [path].
/// With [replace], POSIX rename atomically supersedes an existing final name;
/// otherwise an existing name fails instead of being overwritten.
Future<String> writeOwnerOnlyBytes(
  String path,
  Uint8List bytes, {
  bool flush = false,
  bool replace = false,
}) => _writeOwnerOnly(path, replace, (file) => file.writeAsBytes(bytes, flush: flush));

/// Writes [contents] to a new owner-only file at [path], with the same
/// replacement and failure rules as [writeOwnerOnlyBytes].
Future<String> writeOwnerOnlyString(
  String path,
  String contents, {
  bool flush = false,
  bool replace = false,
}) => _writeOwnerOnly(path, replace, (file) => file.writeAsString(contents, flush: flush));

/// Streams [chunks] to an owner-only file at [path], with the same atomic
/// publication and failure rules as [writeOwnerOnlyBytes]. A failed stream
/// leaves no final file and no temporary sibling.
Future<String> writeOwnerOnlyStream(
  String path,
  Stream<Uint8List> chunks, {
  bool replace = false,
}) => _writeOwnerOnly(path, replace, (file) async {
  final sink = file.openWrite();
  try {
    await sink.addStream(chunks);
  } on Object {
    await sink.close();
    rethrow;
  }
  await sink.close();
  return file;
});
