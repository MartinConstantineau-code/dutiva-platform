import 'dart:async';
import 'dart:math';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/hr.dart' show registerHrFontLicenses;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core_port.dart';
import 'signing.dart';
import 'web_core.dart';
import 'workspace.dart';

/// HR's own Supabase project, from the build, never from source:
/// `flutter run --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…`.
/// Never another product's (ADR-0002).
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// Its own key, under its own name: the products share no keychain entry.
const _keyName = 'dutiva.hr.db_key.v1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Edge to edge, as native apps draw; each screen keeps clear of the bars.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  registerHrFontLicenses();
  // A signing link (`/sign/<token>`, `/fr/sign/<token>`) opens the public
  // signing page, in the link's language.
  final link = kIsWeb ? signingLink(Uri.base) : null;
  runApp(
    HrApp(
      boot: _boot(),
      prefs: Prefs(locale: (link?.french ?? false) ? const Locale('fr') : null),
      signToken: link?.token,
    ),
  );
}

/// Opens the encrypted copy of the workspace. The 32-byte key is made once
/// per install and lives only in the platform's secure store; losing it
/// means a fresh sync, never lost organization data.
Future<Workspace> _boot() async {
  await RustLib.init();
  if (_supabaseUrl.isEmpty || _anonKey.isEmpty) throw const NotConfigured();
  final DutivaCore core;
  if (kIsWeb) {
    // The browser keeps the copy and its key its own way (ADR-0008).
    core = await openWebCore(supabaseUrl: _supabaseUrl, anonKey: _anonKey);
  } else {
    const storage = FlutterSecureStorage();
    var hex = await storage.read(key: _keyName);
    if (hex == null || hex.length != 64) {
      final rng = Random.secure();
      hex = List.generate(32, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await storage.write(key: _keyName, value: hex);
    }
    final key = Uint8List.fromList(
      List.generate(32, (i) => int.parse(hex!.substring(i * 2, i * 2 + 2), radix: 16)),
    );
    final dir = await getApplicationSupportDirectory();
    core = await DutivaCore.openHr(
      dbPath: '${dir.path}/hr.db',
      key: key,
      supabaseUrl: _supabaseUrl,
      anonKey: _anonKey,
    );
  }
  final workspace = Workspace(BridgeCore(core));
  await workspace.load();
  return workspace;
}
