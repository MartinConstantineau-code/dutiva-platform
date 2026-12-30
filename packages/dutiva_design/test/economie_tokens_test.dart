import 'package:dutiva_design/economie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tokens_test.dart' show contrast;

void main() {
  test('every calm Économie accent keeps the contrast floor in both themes', () {
    for (final palette in EconomiePaletteChoice.values) {
      for (final brightness in Brightness.values) {
        final tokens = economiePaletteTokens(palette, brightness);
        for (final ground in [tokens.floor, tokens.panel, tokens.raised, tokens.void_]) {
          expect(
            contrast(tokens.signal, ground),
            greaterThanOrEqualTo(3),
            reason: '$palette/$brightness accent control on ground',
          );
        }
        expect(
          contrast(tokens.onFill, tokens.signal),
          greaterThanOrEqualTo(4.5),
          reason: '$palette/$brightness onFill on accent',
        );
      }
    }
  });

  test('palette changes alter only the accent and its soft wash', () {
    for (final brightness in Brightness.values) {
      final base = economiePaletteTokens(EconomiePaletteChoice.forest, brightness);
      final navy = economiePaletteTokens(EconomiePaletteChoice.navy, brightness);
      expect(navy.floor, base.floor);
      expect(navy.text1, base.text1);
      expect(navy.pos, base.pos);
      expect(navy.signal, isNot(base.signal));
      expect(navy.signalSoft, isNot(base.signalSoft));
    }
  });
}
