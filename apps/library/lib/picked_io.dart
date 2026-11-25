import 'package:file_selector/file_selector.dart';

import 'picked.dart';

Future<PickedReader> pickedReader(XFile file) async => XFileReader(file);
