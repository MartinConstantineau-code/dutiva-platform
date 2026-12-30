// Dutiva Économie's entry point: path addresses in the browser, device
// preferences before the first frame, then the adaptive app.

import 'dart:async';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/frame.dart' show keepSemanticsOn;
import 'package:dutiva_design/places.dart' show useAppPathUrls;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  useAppPathUrls();
  keepSemanticsOn();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));

  final store = SharedPreferencesAsync();
  String? theme;
  String? language;
  String? palette;
  String? setupDone;
  final kept = <String, String?>{};
  try {
    theme = await store.getString(themeKey);
    language = await store.getString(languageKey);
    palette = await store.getString(paletteKey);
    setupDone = await store.getString(setupDoneKey);
    for (final setting in AccessSetting.values) {
      kept[setting.key(prefsApp)] = await store.getString(setting.key(prefsApp));
    }
  } on Object catch (error) {
    debugPrint('economie: preferences unavailable: ${error.runtimeType}');
  }
  final prefs = Prefs.fromStored(
    theme: theme,
    language: language,
    palette: palette,
    setupDone: setupDone == 'done',
    access: AccessSettings.fromStored((key) => kept[key], prefsApp),
    write: (key, value) => value == null ? store.remove(key) : store.setString(key, value),
  );

  runApp(EconomieApp(boot: openWorkspace(), prefs: prefs));
}
