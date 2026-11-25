// Neither a device nor a browser: nothing to keep files in.

import 'files.dart';

ShelfFiles shelfFiles() => throw UnsupportedError('no file storage on this platform');

PlainOut plainOut() => throw UnsupportedError('no file storage on this platform');

Future<bool?> storageKept() async => null;
