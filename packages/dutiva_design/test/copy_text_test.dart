import 'package:dutiva_design/copy_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('copyable read-only text is static inside a selection surface', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CopyableText('copyable probe'))),
    );
    final finder = find.text('copyable probe');
    expect(finder, findsOneWidget);
    expect(tester.widget(finder), isA<Text>());
    expect(find.ancestor(of: finder, matching: find.byType(SelectionArea)), findsOneWidget);
  });

  testWidgets('copyable text uses the surrounding selection surface without nesting', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SelectionArea(child: CopyableText('copyable probe'))),
      ),
    );
    final finder = find.text('copyable probe');
    expect(finder, findsOneWidget);
    expect(tester.widget(finder), isA<Text>());
    expect(find.ancestor(of: finder, matching: find.byType(SelectionArea)), findsOneWidget);
  });

  testWidgets('the text key stays on the rendered static text', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CopyableText('copyable probe', textKey: ValueKey('copyable-key'))),
      ),
    );
    final finder = find.byKey(const ValueKey('copyable-key'));
    expect(finder, findsOneWidget);
    expect(tester.widget(finder), isA<Text>());
  });
}
