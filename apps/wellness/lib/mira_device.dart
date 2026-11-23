// Mira on a model on this device (ADR-0018 amended, 2026-11-22): a
// hand-off, never a server. The core builds the turn (her rules, the
// memories the member lets her read, the conversation, after the crisis
// check) and files the member's words; `dutiva_device_ai` runs the
// engine, whose words show as they come; the core files the whole reply.
// A crisis turn never reaches the model: the core files the fixed reply,
// and the screen shows it with the 9-8-8 card, as for any mind.
//
// The same events as the core's own turns (`MiraEvent`), so Mira's screen
// is the same whichever mind answers.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart';

import 'core_port.dart';

MiraEvent _event(MiraEventKind kind, {String text = '', String? id, bool safety = false}) =>
    MiraEvent(
      kind: kind,
      text: text,
      messageId: id,
      tools: const [],
      proposals: const [],
      safety: safety,
    );

List<DeviceLine> _lines(List<ChatLine> lines) => [
  for (final l in lines) (role: l.role, content: l.content),
];

/// One turn with the model on this device. Cancelling the stream (Stop)
/// keeps what had arrived as her reply, as with the member's own model; a
/// model that can't answer gives the member's words back (an error
/// `device_unavailable`).
Stream<MiraEvent> deviceMiraSend(
  CorePort core,
  DeviceAi device,
  String threadId,
  String message,
  String lang,
) {
  late final StreamController<MiraEvent> out;
  StreamSubscription<String>? engine;
  final words = StringBuffer();
  String? asked;
  var filed = false;

  Future<void> fail(Object e) async {
    if (filed) return;
    filed = true;
    final id = asked;
    if (id != null) {
      try {
        await core.assistantTakeBack(threadId, id);
      } on Failure {
        // The words were already gone.
      }
    }
    if (!out.isClosed) {
      out.addError(
        e is Failure ? e : const Failure(kind: FailureKind.rejected, code: 'device_unavailable'),
      );
      await out.close();
    }
  }

  Future<void> finish({required bool stopped}) async {
    if (filed) return;
    filed = true;
    final id = asked!;
    if (words.toString().trim().isEmpty) {
      await core.assistantTakeBack(threadId, id);
      if (!stopped && !out.isClosed) {
        out.addError(const Failure(kind: FailureKind.rejected, code: 'device_unavailable'));
        await out.close();
      }
      return;
    }
    final reply = await core.assistantAnswer(threadId, id, words.toString());
    if (stopped || out.isClosed) return;
    out
      ..add(_event(MiraEventKind.replace, text: reply.text))
      ..add(_event(MiraEventKind.done, id: reply.messageId));
    await out.close();
  }

  out = StreamController<MiraEvent>(
    onListen: () async {
      try {
        final turn = await core.assistantTurn(threadId, message, lang);
        asked = turn.messageId;
        out.add(_event(MiraEventKind.member, id: turn.messageId));
        if (turn.kind == 'crisis') {
          filed = true;
          out
            ..add(_event(MiraEventKind.delta, text: turn.safetyReply ?? '', safety: true))
            ..add(_event(MiraEventKind.done, id: turn.replyId));
          await out.close();
          return;
        }
        engine = device
            .reply(_lines(turn.lines), lang: lang)
            .listen(
              (piece) {
                words.write(piece);
                if (!out.isClosed) out.add(_event(MiraEventKind.delta, text: piece));
              },
              onError: (Object e) => unawaited(fail(e)),
              onDone: () => unawaited(finish(stopped: false).catchError(fail)),
              cancelOnError: true,
            );
      } on Object catch (e) {
        await fail(e);
      }
    },
    // A finished turn's end needs nothing (and must not wait: the done
    // event waits on this). Stop mid-reply files what had arrived.
    onCancel: () => filed
        ? null
        : () async {
            await engine?.cancel();
            if (asked != null) await finish(stopped: true).catchError((_) {});
          }(),
  );
  return out.stream;
}

/// A one-off ask (her greeting, the Sunday letter) of the model on this
/// device: what it wrote, kept by the core, or null when there was nothing
/// to ask or it couldn't answer.
Future<String?> deviceMiraAsk(
  CorePort core,
  DeviceAi device,
  String kind,
  String lang,
  String today,
) async {
  final lines = await core.assistantAsk(kind, lang, today);
  if (lines.isEmpty) return null;
  final words = StringBuffer();
  try {
    await for (final piece in device.reply(_lines(lines), lang: lang)) {
      words.write(piece);
    }
  } on Object {
    return null;
  }
  return core.assistantAsked(kind, lang, today, words.toString());
}
