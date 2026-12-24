// Owner-only files on desktop platforms with shared filesystems.
//
// Plaintext exports and sealed Library bytes are never for another account on
// the machine. Mobile sandboxes and Windows profile ACLs already scope the
// files; desktop Linux and macOS need explicit POSIX modes. Browser callers
// keep bytes in memory/OPFS instead and never reach the file implementation.

export 'src/files_stub.dart' if (dart.library.io) 'src/files_io.dart';
