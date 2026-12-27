import 'first_run.dart';

Future<bool> firstRunRestoreOffered() async => false;

LibraryFirstRunRestore firstRunRestore(Future<void> Function() initRust) =>
    throw UnsupportedError('first-run restore is native-only');
