import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart' show RustLib;
import 'package:dutiva_design/hr.dart' show registerHrFontLicenses;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core_port.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Edge to edge, as native apps draw; each screen keeps clear of the bars.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  registerHrFontLicenses();
  await RustLib.init();
  runApp(HrApp(core: const BridgeCore(), prefs: Prefs()));
}
