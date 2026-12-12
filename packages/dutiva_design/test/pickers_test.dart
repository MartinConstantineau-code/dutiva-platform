import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget host(TargetPlatform platform, Future<void> Function(BuildContext context) open) =>
    MaterialApp(
      theme: ThemeData(platform: platform),
      home: Scaffold(
        body: Builder(
          builder: (context) =>
              TextButton(onPressed: () => open(context), child: const Text('open')),
        ),
      ),
    );

void main() {
  testWidgets('Apple platforms receive wheel date and time pickers', (tester) async {
    await tester.pumpWidget(
      host(
        TargetPlatform.iOS,
        (context) => showAccessibleDatePicker(
          context: context,
          firstDate: DateTime(2020),
          lastDate: DateTime(2030),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoDatePicker), findsOneWidget);
    expect(find.byType(DatePickerDialog), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      host(
        TargetPlatform.macOS,
        (context) => showAccessibleTimePicker(
          context: context,
          initialTime: const TimeOfDay(hour: 9, minute: 30),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoDatePicker), findsOneWidget);
    expect(find.byType(TimePickerDialog), findsNothing);
  });

  testWidgets('Material-only date options keep the complete Material picker', (tester) async {
    await tester.pumpWidget(
      host(
        TargetPlatform.iOS,
        (context) => showAccessibleDatePicker(
          context: context,
          firstDate: DateTime(2020),
          lastDate: DateTime(2030),
          selectableDayPredicate: (day) => day.weekday < 6,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    expect(find.byType(CupertinoDatePicker), findsNothing);
  });

  testWidgets('other platforms keep Material pickers', (tester) async {
    await tester.pumpWidget(
      host(
        TargetPlatform.android,
        (context) => showAccessibleTimePicker(
          context: context,
          initialTime: const TimeOfDay(hour: 9, minute: 30),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    expect(find.byType(CupertinoDatePicker), findsNothing);
  });
}
