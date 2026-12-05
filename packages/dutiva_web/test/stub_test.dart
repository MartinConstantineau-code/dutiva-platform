// On a device (and in tests) the browser's parts stand down: nothing to
// install, no bar to paint, and no browser vault to open.

import 'package:dutiva_web/browser_bar.dart';
import 'package:dutiva_web/install_offer.dart';
import 'package:dutiva_web/web_vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('a device app is already installed and offers nothing', () async {
    final offer = InstallOffer();
    expect(offer.installed, isTrue);
    expect(offer.available, isFalse);
    expect(await offer.prompt(), isFalse);
  });

  test('a device has no browser bar to paint', () {
    paintBrowserBar(ThemeMode.dark, light: const Color(0xFFF7EEDA), dark: const Color(0xFF0F1B14));
  });

  test('the browser vault opens only in a browser', () {
    expect(
      () => openProductWebVault<Object>(
        name: 'invest',
        dbPath: '/invest.db',
        open: (_, _) => throw StateError(''),
        restore: (_, _) => throw StateError(''),
        snapshot: (_) => throw StateError(''),
        changes: (_) => throw StateError(''),
      ),
      throwsUnsupportedError,
    );
  });
}
