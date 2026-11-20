import 'package:dutiva_design/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

int rgb(Color c) => c.toARGB32() & 0xFFFFFF;

/// Python's round(): ties to even (written apart from the generated one).
int roundHalfEven(double x) {
  final f = x.floorToDouble(), r = x - f;
  return (r > .5 || (r == .5 && f % 2 != 0) ? f + 1 : f).toInt();
}

int dim(int day) {
  const dusk = 0xA09088;
  var out = 0;
  for (final s in [16, 8, 0]) {
    out |= roundHalfEven(((day >> s) & 0xFF) * ((dusk >> s) & 0xFF) / 255) << s;
  }
  return out;
}

void main() {
  const day = MiraPalette.day, evening = MiraPalette.evening;

  test('every colour role of Mira and her office, in file order', () {
    expect(MiraInk.values, hasLength(279));
    expect(MiraInk.values.first, MiraInk.skinLine);
    expect(MiraInk.values.last, MiraInk.glint);
    expect(day.isEvening, isFalse);
    expect(evening.isEvening, isTrue);
  });

  test('her skin, hair and clothes are the same in both themes', () {
    for (final ink in MiraInk.values.where((i) => i.index < MiraInk.woodLight.index)) {
      expect(evening[ink], day[ink], reason: ink.name);
    }
    expect(rgb(day[MiraInk.skinLine]), 0xB8735A);
    expect(rgb(day[MiraInk.cardiganLine]), 0x55806A);
  });

  test('the evening room is every surface times dusk', () {
    expect(rgb(MiraPalette.dusk), 0xA09088);
    final room = MiraInk.values.where(MiraPalette.isRoom).toList();
    expect(room, hasLength(157));
    expect(room.first, MiraInk.woodLight);
    expect(room.last, MiraInk.plantBudLine);
    for (final ink in room) {
      expect(rgb(evening[ink]), dim(rgb(day[ink])), reason: ink.name);
    }
    // Values from the port spec's table.
    expect(rgb(evening[MiraInk.woodLight]), 0x7D5739);
    expect(rgb(evening[MiraInk.wallTop]), 0x9C887A);
    expect(rgb(evening[MiraInk.chairLine]), 0x1D3035);
    expect(rgb(evening[MiraInk.floorFootShadow]), 0x432A1A);
  });

  test('the light has its own evening values: dusk sky, lamps lit', () {
    final light = MiraInk.values.where((i) => i.index >= MiraInk.windowGlow.index).toList();
    expect(light, hasLength(15));
    expect(light.any(MiraPalette.isRoom), isFalse);
    expect(rgb(day[MiraInk.windowSkyTop]), 0xC4DFEA);
    expect(rgb(evening[MiraInk.windowSkyTop]), 0x2E3A64);
    expect(rgb(evening[MiraInk.lampGlow]), 0xFFD08A);
    expect(rgb(evening[MiraInk.glint]), 0xE9DCC9);
  });

  test('shade() is room.py\'s: scale or lighten, half to even, dimmed after', () {
    // #cf8160 * .68: 140.76, 87.72, 65.28
    expect(rgb(day.shade(MiraInk.accentTerracotta, .68)), 0x8D5841);
    // #7fa9a3 * 1.55: 197.4, 216.3, 213.6
    expect(rgb(day.shade(MiraInk.booksTeal, 1.55)), 0xC5D8D6);
    // #9dbfa8 * 1.5: 206, 223, 211.5 (an exact half, to even: 212)
    expect(rgb(day.shade(MiraInk.accentSage, 1.5)), 0xCEDFD4);
    // The evening dims the shaded day colour; it does not lighten a dimmed one.
    expect(rgb(evening.shade(MiraInk.booksTeal, 1.55)), dim(0xC5D8D6));
    expect(evening.shade(MiraInk.skinLine, .5), day.shade(MiraInk.skinLine, .5));
  });

  test('the grain', () {
    expect(rgb(MiraPalette.grainInk), 0xB39E8B);
    expect(MiraPalette.grainAlpha, .55);
    expect(MiraPalette.grainOpacity, .38);
    expect(MiraPalette.grainTile, 256);
  });

  test('themes switch without blending two rooms', () {
    expect(day.lerp(evening, .4), same(day));
    expect(day.lerp(evening, .6), same(evening));
    expect(day.copyWith(), same(day));
  });

  for (final (brightness, tokens, palette) in [
    (Brightness.light, WellnessTokens.light, MiraPalette.day),
    (Brightness.dark, WellnessTokens.dark, MiraPalette.evening),
  ]) {
    testWidgets(
      'the ${brightness.name} Wellness theme carries the ${palette.isEvening ? 'evening' : 'day'} room',
      (tester) async {
        late BuildContext context;
        await tester.pumpWidget(
          MaterialApp(
            theme: wellnessTheme(tokens, brightness),
            home: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        );
        expect(MiraPalette.of(context), same(palette));
        expect(WellnessTokens.of(context), tokens);
      },
    );
  }

  testWidgets('without a Wellness theme, the day room', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(MiraPalette.of(context), same(MiraPalette.day));
  });
}
