import 'package:dutiva_design/hr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // HR shares every colour (ADR-0017, Amended) and adds only Lora for its
  // titles (ADR-0019).
  for (final brightness in Brightness.values) {
    testWidgets('the ${brightness.name} HR theme is the shared theme, titles in Lora', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          theme: hrTheme(brightness),
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final dark = brightness == Brightness.dark;
      final t = dark ? DutivaTokens.dark : DutivaTokens.light;
      expect(DutivaTokens.of(context), t);
      final theme = Theme.of(context);
      expect(theme.textTheme.titleLarge!.fontFamily, hrDisplayFamily);
      expect(theme.textTheme.headlineSmall!.fontFamily, hrDisplayFamily);
      expect(theme.textTheme.bodyMedium!.fontFamily, isNot(hrDisplayFamily));
      // The one shared green drives primary actions; the top bar is the page.
      expect(theme.colorScheme.primary, t.signal);
      expect(theme.scaffoldBackgroundColor, t.floor);
    });
  }
}
