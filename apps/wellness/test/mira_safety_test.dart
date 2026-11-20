// The conversation's safety and turn rules, on MiraConversation itself:
// a Stop never strands a held crisis turn, the server's safety mark raises
// the card, a double tap sends once, and a late load never lands on
// another thread.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_wellness/mira.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

MiraUnsent _held(String text) => MiraUnsent(
  threadId: 't1',
  text: text,
  lang: 'en',
  photos: const [],
  selfHarm: true,
  others: false,
  heldAt: DateTime.now().toUtc().subtract(const Duration(minutes: 5)).toIso8601String(),
  stale: false,
);

void main() {
  test('Stop during a held turn’s retry leaves later retries free to go', () async {
    final core = FakeCore()..heldUnsent['t1'] = _held('I want to kill myself');
    final mira = MiraConversation(core, preview: false)..threadId = 't1';
    core.miraGate = Completer<void>(); // her reply waits: the retry is in flight
    final first = mira.retryUnsent();
    await pumpEventQueue();
    expect(mira.status, MiraStatus.sending);

    await mira.stop();
    await first.timeout(const Duration(seconds: 1));
    expect(mira.status, MiraStatus.idle);

    // The hold still stands (the stopped send never stored the words):
    // the next retry runs instead of returning at the busy guard.
    core.heldUnsent['t1'] = _held('I want to kill myself');
    core.miraGate = null;
    await mira.retryUnsent();
    expect(core.miraRetries, 2);
  });

  test('a reply the server marks as safety raises the crisis card', () async {
    final core = FakeCore()
      ..miraReply = [
        const MiraEvent(
          kind: MiraEventKind.delta,
          text: 'Please reach 9-8-8.',
          tools: [],
          proposals: [],
          safety: true,
        ),
      ];
    final mira = MiraConversation(core, preview: false)..threadId = 't1';
    mira.draft.text = 'words the device rule does not catch';
    await mira.send('en');
    expect(mira.crisis, isNotNull);
  });

  test('a double tap on Send sends a crisis turn once', () async {
    final core = FakeCore();
    final mira = MiraConversation(core, preview: false)..threadId = 't1';
    mira.draft.text = 'I want to kill myself';
    final a = mira.send('en');
    final b = mira.send('en'); // the second tap, during the hold's write
    await Future.wait([a, b]);
    expect(core.miraSendCalls, 1);
  });

  test('a failed send keeps what the member typed meanwhile', () async {
    final core = FakeCore()..miraGate = Completer<void>();
    final mira = MiraConversation(core, preview: false)..threadId = 't1';
    mira.draft.text = 'first';
    core.miraFailure = null;
    final sending = mira.send('en');
    await pumpEventQueue();
    mira.draft.text = 'second';
    // The turn fails after it began: the core takes the message back.
    core.miraGate!.completeError(const Failure(kind: FailureKind.offline, code: ''));
    await sending;
    expect(mira.draft.text, contains('first'));
    expect(mira.draft.text, contains('second'));
  });

  test('prefetch readies Mira and her list before she is opened', () async {
    final core = FakeCore();
    final mira = MiraConversation(core, preview: false);
    expect(mira.threadId, isNull);
    expect(mira.threadList, isNull);
    await mira.prefetch();
    // Opening her now shows the conversation and the list with no wait.
    expect(mira.threadId, isNotNull);
    expect(mira.status, MiraStatus.idle);
    expect(mira.threadList, isNotNull);
  });

  test('a preview never fetches', () async {
    final mira = MiraConversation(FakeCore(), preview: true);
    await mira.prefetch();
    expect(mira.threadId, isNull);
    expect(mira.threadList, isNull);
  });
}
