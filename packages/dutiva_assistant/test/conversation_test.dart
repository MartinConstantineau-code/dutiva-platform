// The conversation behaviours every assistant shares (the Advisor audit,
// 2026-11-30).

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget app(Widget home) => MaterialApp(
  theme: dutivaTheme(DutivaTokens.light, Brightness.light),
  home: Scaffold(body: home),
);

void main() {
  testWidgets('on a computer Enter sends and Shift+Enter adds a line', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final c = TextEditingController();
    var sent = 0;
    await tester.pumpWidget(
      app(
        SendOnEnter(
          controller: c,
          onSend: () => sent++,
          child: TextField(controller: c, maxLines: 5, textInputAction: TextInputAction.newline),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Notice for 6 years?');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(sent, 1);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('on a phone Enter is the box\'s own', (tester) async {
    final c = TextEditingController();
    var sent = 0;
    await tester.pumpWidget(
      app(
        SendOnEnter(
          controller: c,
          onSend: () => sent++,
          child: TextField(controller: c, maxLines: 5),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 0);
  });

  testWidgets('an answer takes most of a phone and a comfortable line on a computer', (
    tester,
  ) async {
    expect(answerMaxWidth(390), closeTo(331.5, 0.1));
    expect(answerMaxWidth(1200), 680);
    expect(answerMaxWidth(200), 280);
  });

  testWidgets('Copy copies plain words and says so', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    await tester.pumpWidget(app(const CopyReply('**Six weeks**, under ESA s. 57.')));
    await tester.tap(find.byKey(const ValueKey('reply-copy')));
    await tester.pump();
    expect(copied, 'Six weeks, under ESA s. 57.');
    expect(find.text(ConversationText.copied.en), findsOneWidget);
  });

  testWidgets('a reply cut short offers the rest', (tester) async {
    var asked = 0;
    await tester.pumpWidget(app(CutShortNotice(onContinue: () => asked++)));
    expect(find.text(ConversationText.cutShort.en), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reply-continue')));
    expect(asked, 1);
  });

  test('a reply that stops mid-sentence reads as cut short, a finished one does not', () {
    expect(endsMidSentence('The official websites (Ontario.ca, CNESST,'), isTrue);
    expect(endsMidSentence('Here are the steps:'), isTrue);
    expect(endsMidSentence('Talk to them and'), isTrue);
    expect(endsMidSentence('Six weeks, under ESA s. 57.'), isFalse);
    expect(endsMidSentence('- Ask for the province\n- **Keep a record**'), isFalse);
    expect(endsMidSentence('## Next steps'), isFalse);
  });

  testWidgets('a conversation opens at its end', (tester) async {
    final follow = ConversationFollow();
    addTearDown(follow.dispose);
    await tester.pumpWidget(
      app(
        ListView(
          controller: follow.scroll,
          children: [for (var i = 0; i < 60; i++) Text('Line $i')],
        ),
      ),
    );
    follow.toEnd();
    await tester.pumpAndSettle();
    expect(follow.scroll.position.pixels, follow.scroll.position.maxScrollExtent);
    expect(follow.scroll.position.pixels, greaterThan(0));
  });

  testWidgets('the tools under an answer ask for the rest only on the newest that stopped', (
    tester,
  ) async {
    var asked = 0;
    Widget tools({required bool newest, required String text, bool? cut}) => app(
      Scaffold(
        body: ReplyTools(
          text: text,
          newest: newest,
          cutShort: cut,
          onContinue: () => asked++,
          beside: const [Text('beside')],
        ),
      ),
    );
    await tester.pumpWidget(tools(newest: true, text: 'Here are the steps:'));
    expect(find.byKey(const ValueKey('reply-copy')), findsOneWidget);
    expect(find.text('beside'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reply-continue')));
    expect(asked, 1);
    // An earlier answer, a finished one, or the core saying it finished.
    await tester.pumpWidget(tools(newest: false, text: 'Here are the steps:'));
    expect(find.byKey(const ValueKey('reply-continue')), findsNothing);
    await tester.pumpWidget(tools(newest: true, text: 'Six weeks.'));
    expect(find.byKey(const ValueKey('reply-continue')), findsNothing);
    await tester.pumpWidget(tools(newest: true, text: 'Here are the steps:', cut: false));
    expect(find.byKey(const ValueKey('reply-continue')), findsNothing);
  });
}
