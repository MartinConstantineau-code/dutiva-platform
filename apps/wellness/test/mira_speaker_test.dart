// MiraSpeaker on its own: what each figure's tap reads from the line being
// said (the widget tests draw still figures, which never sample a voice),
// and the signals it carries between the voice and the core's lines.

import 'dart:async';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_mira/dutiva_mira.dart';
import 'package:dutiva_voice/dutiva_voice.dart' show DeviceFacts, Voice;
import 'package:dutiva_wellness/june_voice.dart';
import 'package:dutiva_wellness/mira.dart';
import 'package:dutiva_wellness/mira_speaker.dart';
import 'package:dutiva_wellness/voice.dart';
import 'package:dutiva_wellness/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';
import 'fake_speech.dart';

Future<void> _turn() => Future<void>.delayed(Duration.zero);

/// Waits until [done] holds, polling on real time. The speaker pulls the
/// server stream on a 50 ms timer, and a fixed wait assumes the tick lands
/// inside it — under parallel load it sometimes does not, so the wait is
/// the condition, not the clock. Bounds at a second: a genuine failure
/// still fails the test instead of hanging it.
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late FakeCore core;
  late FakeVoice voice;
  var wall = 0.0;
  double clock() => wall += .016;

  setUp(() {
    core = FakeCore();
    voice = FakeVoice()..hold = true;
    wall = 0;
  });

  test(
    'each figure reads her mouth from the line, and each hears its start and end once',
    () async {
      final speaker = MiraSpeaker(core, lang: 'en', voice: voice, clock: clock);
      addTearDown(speaker.dispose);
      final a = speaker.tap(), b = speaker.tap();
      var started = 0;
      final ends = <bool>[];
      speaker.say('Noted. Walks help you.', onStart: () => started++, onEnd: ends.add);

      // Asked for, not yet heard: her mouth waits, closed.
      var f = a.sample();
      expect((f.active, f.loading, f.started, f.open), (true, true, false, 0));
      expect(speaker.caption, isEmpty);

      await _turn(); // the voice starts
      expect(started, 1);
      expect(core.lines.single.events, ['start']);
      expect(speaker.caption, 'Noted. Walks help you.');
      f = a.sample();
      expect((f.active, f.loading, f.started), (true, false, true));
      expect(f.open, greaterThan(0));
      // Every figure hears the start, each once.
      expect(b.sample().started, isTrue);
      expect(a.sample().started, isFalse);

      voice.word(voice.saying!.indexOf('Walks'));
      expect(core.lines.single.events.last, 'word ${'Noted. '.length}');
      a.sample();
      expect(speaker.chars, 'Noted. Walks'.length);

      voice.finish();
      expect(ends, [true]);
      expect(speaker.speaking, isFalse);
      expect(speaker.chars, speaker.caption.length);
      f = b.sample();
      expect((f.ended, f.ok, f.active, f.open), (true, true, false, 0));
      expect(b.sample().ended, isFalse);
      // Her mouth was read from the line itself, frame by frame.
      expect(core.lines.single.frames, greaterThan(3));
    },
  );

  test('a stopped line ends unfinished, once, and her mouth closes', () async {
    final speaker = MiraSpeaker(core, lang: 'fr', voice: voice, clock: clock);
    addTearDown(speaker.dispose);
    final tap = speaker.tap();
    final ends = <bool>[];
    speaker.say('Bonjour.', onEnd: ends.add);
    speaker.say('Encore.', onEnd: ends.add);
    await _turn();
    expect(tap.sample().started, isTrue);
    speaker.stop();
    expect(ends, [false, false]);
    expect(voice.stops, 1);
    expect(core.lines.map((l) => l.events.last), ['stop', 'stop']);
    final f = tap.sample();
    expect((f.ended, f.ok, f.active, f.open), (true, false, false, 0));
    // The voice's own late end changes nothing.
    voice.finish();
    expect(ends, [false, false]);
  });

  test('the pace one line teaches is the next line’s, per speaker’s pace', () async {
    final pace = VoicePace();
    final speaker = MiraSpeaker(core, lang: 'en', voice: voice, pace: pace, clock: clock);
    addTearDown(speaker.dispose);
    speaker.say('One.', onEnd: (_) {});
    await _turn();
    voice.finish();
    speaker.say('Two.', onEnd: (_) {});
    expect(core.lines.map((l) => l.pace), [1.0, 1.25]);
    expect(pace.k, 1.25);
  });

  test('with no voice, a line runs silently from its first frame to its end', () async {
    final speaker = MiraSpeaker(core, lang: 'en', clock: clock);
    addTearDown(speaker.dispose);
    expect(speaker.silent, isTrue);
    final tap = speaker.tap();
    var started = 0;
    final ends = <bool>[];
    speaker.say('Take your time.', onStart: () => started++, onEnd: ends.add);
    expect(core.lines.single.silent, isTrue);
    expect(started, 1);
    var f = tap.sample();
    expect(f.started, isTrue);
    for (var i = 0; i < 10 && ends.isEmpty; i++) {
      f = tap.sample();
    }
    expect(ends, [true]);
    expect(started, 1);
    expect(speaker.caption, 'Take your time.');
    expect(speaker.chars, speaker.caption.length);
    expect(tap.sample().active, isFalse);
  });

  test('her lips may stop first; the line ends with the voice, which stop silences', () async {
    final speaker = MiraSpeaker(core, lang: 'en', voice: voice, clock: clock);
    addTearDown(speaker.dispose);
    final tap = speaker.tap();
    final ends = <bool>[];
    speaker.say('I hear you.', onEnd: ends.add);
    await _turn();
    tap.sample();
    // The core gives up on the voice: her lips stop, the caption shows the
    // whole line, but the line waits for the voice.
    core.lines.single.giveUp();
    expect(tap.sample().ended, isTrue);
    expect(speaker.chars, speaker.caption.length);
    expect(ends, isEmpty);
    expect(speaker.speaking, isTrue);
    voice.finish();
    expect(ends, [true]);
    expect(speaker.speaking, isFalse);

    // Stopped once the lips are over, the voice is stopped too.
    speaker.say(
      'Take your time.',
      trustedTextId: '11111111-2222-4333-8444-555555555555',
      onEnd: ends.add,
    );
    await _turn();
    core.lines.last.giveUp();
    tap.sample();
    speaker.stop();
    expect(ends, [true, false]);
    expect(voice.stops, 1);
    expect(voice.saying, isNull);
    // With nothing handed to the voice, stop leaves it alone.
    speaker.stop();
    expect(voice.stops, 1);
  });

  testWidgets('a voice that never ends after her lips is stopped after the grace', (
    WidgetTester tester,
  ) async {
    final speaker = MiraSpeaker(core, lang: 'en', voice: voice, clock: clock);
    final ends = <bool>[];
    speaker.say('I hear you.', onEnd: ends.add);
    await tester.pump();
    core.lines.single.giveUp();
    await tester.pump(const Duration(milliseconds: 100));
    expect(ends, isEmpty);
    await tester.pump(voiceGrace);
    expect(ends, [false]);
    expect(voice.stops, 1);
    speaker.dispose();
  });

  test('disposed while her voice still sounds, the voice is stopped', () async {
    final speaker = MiraSpeaker(core, lang: 'en', voice: voice, clock: clock);
    speaker.say('Noted.', onEnd: (_) {});
    await _turn();
    speaker.dispose();
    expect(voice.stops, 1);
  });

  test('a figure that stops listening hears nothing more', () async {
    final speaker = MiraSpeaker(core, lang: 'en', voice: voice, clock: clock);
    addTearDown(speaker.dispose);
    final tap = speaker.tap();
    speaker.untap(tap);
    speaker.say('Noted.', onEnd: (_) {});
    await _turn();
    // Its own sample still reads the mouth, but no event reached it.
    final VoiceFrame f = tap.sample();
    expect(f.started, isFalse);
  });

  group('exact speech (ADR-0004)', () {
    const safety = 'If you are thinking of hurting yourself, call or text 9-8-8.';
    late FakePlayer player;

    setUp(() => player = FakePlayer()..hold = true);

    /// The core's plan for these facts.
    SpeakPlan plan({String pack = '', String server = '', bool platform = false}) =>
        core.voiceSpeakPlan(
          SpeakFacts(
            lang: 'en',
            packVoice: pack,
            serverVoice: server,
            platformVoice: platform,
            localVoice: '',
            localFacts: null,
          ),
        );

    /// A device that passes the core's local check.
    const okDevice = LocalFacts(
      freeMemMb: 4000,
      abi64: true,
      powerSaver: false,
      thermal: 0,
      warmupSpeed: 3,
      cpuDotprodFp16: true,
    );

    MiraSpeaker june({VoicePack? pack, Voice? withVoice}) {
      final p = pack ?? fakePack(lines: [('Hello there.', 'en', false), (safety, 'en', true)]);
      final s = MiraSpeaker(
        core,
        lang: 'en',
        plan: plan(pack: p.voice, server: 'june@1', platform: withVoice != null),
        voice: withVoice,
        player: player,
        pack: p,
        clock: clock,
      );
      addTearDown(s.dispose);
      return s;
    }

    test('a recorded line plays its PCM, her lips on the player’s heard time', () async {
      final speaker = june();
      expect(speaker.silent, isFalse);
      final tap = speaker.tap();
      final ends = <bool>[];
      var started = 0;
      speaker.say('Hello  there.', onStart: () => started++, onEnd: ends.add);
      expect(speaker.sources, [SpeakSource.recorded]);
      await _turn();
      await _turn();
      expect(core.recordedSaid, ['Hello there.']);
      expect(core.serverSaid, isEmpty);
      final out = player.lines.single;
      expect(out.parts, [(32000, 16000)]);
      expect(out.completed, isTrue);
      // Asked for, not yet heard: loading, and nothing on her lips yet.
      expect(tap.sample().loading, isTrue);
      expect(core.lines.single.parts, isEmpty);
      expect(started, 0);

      out.heardTo(.5);
      expect(started, 1);
      expect(core.lines.single.events, ['part 0.0', 'complete']);
      var f = tap.sample();
      expect((f.started, f.exact, f.loading), (true, true, false));
      expect(speaker.caption, 'Hello  there.');
      expect(speaker.chars, greaterThan(0));
      expect(speaker.chars, lessThan('Hello  there.'.length));

      out.finish();
      expect(ends, [true]);
      expect(speaker.chars, speaker.caption.length);
      f = tap.sample();
      expect((f.ended, f.ok), (true, true));
    });

    test('June on the server: her parts go to the player as they come', () async {
      final parts = FakeParts();
      core.serverAnswer = (text, voice) => parts;
      final speaker = june();
      final ends = <bool>[];
      speaker.say(
        'Walks help you.',
        trustedTextId: '11111111-2222-4333-8444-555555555555',
        onEnd: ends.add,
      );
      expect(speaker.sources, [SpeakSource.server]);
      await _turn();
      expect(core.serverSaid, ['Walks help you.']);
      final out = player.lines.single;
      expect(out.parts, isEmpty);
      parts
        ..push(fakePart('Walks help you.', ms: 500))
        ..push(fakePart('Walks help you.', ms: 250));
      // The stream is pulled on the speaker's tick.
      await _until(() => out.parts.length == 2);
      expect(out.parts, hasLength(2));
      expect(out.completed, isFalse);
      out.heardTo(.1);
      parts.end();
      await _until(() => out.completed);
      expect(out.completed, isTrue);
      // Each part starts where the one before it ends.
      expect(core.lines.single.events, ['part 0.0', 'part 0.5', 'complete']);
      out.finish();
      expect(ends, [true]);
    });

    test('stop cancels a server stream that is still arriving', () async {
      final parts = FakeParts();
      core.serverAnswer = (text, voice) => parts;
      final speaker = june();
      final ends = <bool>[];
      speaker.say(
        'Walks help you.',
        trustedTextId: '11111111-2222-4333-8444-555555555555',
        onEnd: ends.add,
      );
      await _turn();
      await _turn();
      expect(core.serverSaid, ['Walks help you.']);
      speaker.stop();
      expect(parts.cancels, 1);
      expect(parts.over, isTrue);
      expect(ends, [false]);
    });

    testWidgets('a line with no sound before the deadline finishes in captions', (tester) async {
      player.mute = true;
      final speaker = june();
      final ends = <bool>[];
      var started = 0;
      speaker.say('Hello there.', onStart: () => started++, onEnd: ends.add);
      await tester.pump();
      await tester.pump(soundDeadline - const Duration(milliseconds: 100));
      expect(speaker.sources, [SpeakSource.recorded]);
      expect(started, 0);
      await tester.pump(const Duration(milliseconds: 200));
      // Its sound is given up, never handed to another voice.
      expect(speaker.sources, [SpeakSource.captions]);
      expect(player.lines.single.cancelled, isTrue);
      expect(core.lines.map((l) => (l.exact, l.silent)), [(true, false), (false, true)]);
      for (var i = 0; i < 40 && ends.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(started, 1);
      // Its captions ran through, but its voice failed: it ends unfinished,
      // so the call notes that her voice could not play.
      expect(ends, [false]);
      expect(speaker.caption, 'Hello there.');
      expect(speaker.chars, speaker.caption.length);
    });

    testWidgets('a part late, or the server’s error, finishes the line in captions', (
      tester,
    ) async {
      final voice = FakeVoice();
      final parts = FakeParts();
      core.serverAnswer = (text, voice) => parts;
      final speaker = june(withVoice: voice);
      // A June call: the platform voice is for a safety reply alone.
      expect(speaker.plan.sources, [
        SpeakSource.recorded,
        SpeakSource.server,
        SpeakSource.captions,
      ]);
      final ends = <bool>[];
      speaker.say(
        'Walks help you.',
        trustedTextId: '11111111-2222-4333-8444-555555555555',
        onEnd: ends.add,
      );
      await tester.pump();
      parts.push(fakePart('Walks help you.', ms: 300));
      await tester.pump(const Duration(milliseconds: 60));
      final out = player.lines.single;
      out.heardTo(.3); // all of it heard; the next part has not come
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(partGrace - const Duration(milliseconds: 200));
      expect(speaker.sources, [SpeakSource.server]);
      await tester.pump(const Duration(milliseconds: 300));
      expect(speaker.sources, [SpeakSource.captions]);
      expect(out.cancelled, isTrue);
      expect(parts.cancels, 1);
      for (var i = 0; i < 40 && ends.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ends, [false]);

      // The server stops with an error: the same.
      final bad = FakeParts()..fail(const Failure(kind: FailureKind.server, code: 'voice_timeout'));
      core.serverAnswer = (text, voice) => bad;
      speaker.say('Take your time.', onEnd: ends.add);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(speaker.sources, [SpeakSource.captions, SpeakSource.captions]);
      for (var i = 0; i < 40 && ends.length < 2; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ends, [false, false]);
      // Never in another voice.
      expect(voice.said, isEmpty);
    });

    test('a safety reply is never sent to the server, whatever the call’s voice', () async {
      // The pack is in another voice than the server's: its ordinary lines
      // would not play, but its safety reply does.
      final pack = fakePack(voice: 'june@2', lines: [(safety, 'en', true)]);
      final speaker = june(pack: pack);
      expect(speaker.plan.sources, [SpeakSource.server, SpeakSource.captions]);
      speaker.say(
        'Walks help you.',
        trustedTextId: '11111111-2222-4333-8444-555555555555',
        onEnd: (_) {},
      );
      speaker.say(
        'If you are thinking of hurting yourself,  call or text 9-8-8.',
        safety: true,
        onEnd: (_) {},
      );
      expect(speaker.sources, [SpeakSource.server, SpeakSource.recorded]);
      await _turn();
      player.lines.first.finish();
      await _turn();
      await _turn();
      expect(core.serverSaid, ['Walks help you.']);
      expect(core.recordedSaid, [safety]);
      expect(player.lines, hasLength(2));

      // Unmarked, the same words are an ordinary line: June's. Only the
      // server's mark makes a reply a safety reply.
      speaker.say(safety, trustedTextId: '11111111-2222-4333-8444-555555555555', onEnd: (_) {});
      expect(speaker.sources.last, SpeakSource.server);
    });

    test(
      'a safety reply with no recording, in June’s call: the platform voice, never June',
      () async {
        final voice = FakeVoice();
        final speaker = june(
          pack: fakePack(lines: [('Hello there.', 'en', false)]),
          withVoice: voice,
        );
        final ends = <bool>[];
        // Two sentences of one safety reply, neither in the pack.
        speaker.say('You matter.', safety: true, onEnd: ends.add);
        speaker.say('Call or text 9-8-8 now.', safety: true, onEnd: ends.add);
        expect(speaker.sources, [SpeakSource.platform, SpeakSource.platform]);
        for (var i = 0; i < 6; i++) {
          await _turn();
        }
        expect(core.serverSaid, isEmpty);
        expect(core.recordedSaid, isEmpty);
        expect(player.lines, isEmpty);
        expect(voice.said, ['You matter.', 'Call or text 9 8 8 now.']);
        expect(ends, [true, true]);

        // With no platform voice either: captions, never June.
        final quiet = june(pack: fakePack(lines: const []));
        quiet.say('You matter.', safety: true, onEnd: (_) {});
        expect(quiet.sources, [SpeakSource.captions]);
        expect(core.serverSaid, isEmpty);
      },
    );

    group('June on the device', () {
      SpeakPlan localPlan({String pack = '', bool platform = false, String lang = 'en'}) =>
          core.voiceSpeakPlan(
            SpeakFacts(
              lang: lang,
              packVoice: pack,
              serverVoice: 'june@1',
              platformVoice: platform,
              localVoice: 'june-pocket@1',
              localFacts: okDevice,
            ),
          );

      MiraSpeaker speaker({
        required FakeLocalVoice local,
        SpeakPlan? plan,
        String lang = 'en',
        Voice? voice,
        VoicePack? pack,
      }) {
        final s = MiraSpeaker(
          core,
          lang: lang,
          plan: plan ?? localPlan(),
          voice: voice,
          player: player,
          local: local,
          pack: pack ?? fakePack(lines: const []),
          clock: clock,
        );
        addTearDown(s.dispose);
        return s;
      }

      test('her part goes through the player and her lips, never the server', () async {
        final local = FakeLocalVoice();
        final s = speaker(local: local);
        expect(s.plan.sources, [SpeakSource.local, SpeakSource.captions]);
        final ends = <bool>[];
        s.say(
          'Walks help you.',
          trustedTextId: '11111111-2222-4333-8444-555555555555',
          onEnd: ends.add,
        );
        expect(s.sources, [SpeakSource.local]);
        await _turn();
        // One call per sentence, unmarked; the part reaches the player.
        expect(local.said, [('Walks help you.', false)]);
        expect(core.serverSaid, isEmpty);
        final out = player.lines.single;
        expect(out.parts, [(32000, 16000)]);
        out.heardTo(.5);
        out.finish();
        expect(ends, [true]);
      });

      test('French never picks the local engine', () async {
        final local = FakeLocalVoice();
        final s = speaker(
          local: local,
          lang: 'fr',
          plan: localPlan(lang: 'fr', platform: true),
        );
        expect(s.plan.sources.contains(SpeakSource.local), isFalse);
        s.say('Bonjour.', trustedTextId: '11111111-2222-4333-8444-555555555555', onEnd: (_) {});
        // The call's voice is the server's French June — the local
        // engine is never asked.
        expect(s.sources, [SpeakSource.server]);
        expect(local.said, isEmpty);
      });

      test('a failed local line finishes in captions, never on the server', () async {
        final local = FakeLocalVoice()
          ..fails = const Failure(kind: FailureKind.localVoice, code: 'model');
        final s = speaker(local: local);
        final ends = <bool>[];
        s.say('Walks help you.', onEnd: ends.add);
        await _turn();
        await _turn();
        expect(s.sources, [SpeakSource.captions]);
        expect(core.serverSaid, isEmpty);
        for (var i = 0; i < 60 && ends.isEmpty; i++) {
          s.tap().sample();
          await _turn();
        }
        expect(ends, [false]);
      });

      test('a safety reply never reaches the local engine', () async {
        final local = FakeLocalVoice();
        final pack = fakePack(voice: 'june-pocket@1', lines: [(safety, 'en', true)]);
        final s = speaker(
          local: local,
          plan: localPlan(pack: pack.voice),
          pack: pack,
        );
        // The pack is in June's own voice: its safety line is recorded,
        // and no safety sentence is ever generated.
        s.say('Walks help you.', onEnd: (_) {});
        s.say(safety, safety: true, onEnd: (_) {});
        expect(s.sources, [SpeakSource.local, SpeakSource.recorded]);
        await _turn();
        await _turn();
        expect(local.said, [('Walks help you.', false)]);
        // Her recording waits for the local line, then plays.
        player.lines.first.finish();
        await _turn();
        expect(player.lines, hasLength(2));
        s.stop();
        expect(local.cancels, greaterThan(0));
      });

      test('sentences generate one at a time, in order', () async {
        final local = FakeLocalVoice()..hold = true;
        final s = speaker(local: local);
        for (final text in ['One.', 'Two.', 'Three.', 'Four.']) {
          s.say(text, onEnd: (_) {});
        }
        await _turn();
        // All four were queued, but only the first was issued: the
        // queue serializes speaks — at most one outstanding, in order.
        expect(local.asked, [0]);
        expect(local.mostOutstanding, 1);
        local.finishSpeaks();
        await _turn();
        await _turn();
        // Sentence 2's speak started as 1's returned — one call at a
        // time, in order; the index order is the queue's, not the
        // lock's.
        expect(local.asked, [0, 1]);
        local.finishSpeaks();
        await _turn();
        await _turn();
        expect(local.asked, [0, 1, 2]);
        expect(local.mostOutstanding, 1);
        s.stop();
      });

      test('stop ends the queue: no queued sentence is issued', () async {
        final local = FakeLocalVoice()..hold = true;
        final s = speaker(local: local);
        final ends = <bool>[];
        for (final text in ['One.', 'Two.', 'Three.', 'Four.']) {
          s.say(text, onEnd: ends.add);
        }
        await _turn();
        expect(local.asked, [0]);
        s.stop();
        // The held first speak resolves after stop — the three queued
        // behind it are never issued, and cancel() ran so the real
        // engine's epoch would refuse them too.
        local.finishSpeaks();
        await _turn();
        await _turn();
        expect(local.asked, [0]);
        expect(local.cancels, 1);
        expect(ends, [false, false, false, false]);
      });

      test('after stop she speaks again on the next turn', () async {
        final local = FakeLocalVoice();
        final s = speaker(local: local);
        final ends = <bool>[];
        s.say('One.', onEnd: ends.add);
        await _turn();
        expect(local.said, [('One.', false)]);
        player.lines.single.finish();
        // A member's interruption ends the turn — never the queue.
        s.stop();
        s.say('Two.', onEnd: ends.add);
        await _turn();
        await _turn();
        // The second line was issued to the engine and plays from local.
        expect(local.said, [('One.', false), ('Two.', false)]);
        expect(s.sources.last, SpeakSource.local);
        final out = player.lines.last;
        out.heardTo(.5);
        out.finish();
        expect(ends, [true, true]);
      });

      test('a sentence queued before stop never leaks into the next turn', () async {
        final local = FakeLocalVoice()..hold = true;
        final s = speaker(local: local);
        final ends = <bool>[];
        s.say('One.', onEnd: ends.add);
        s.say('Two.', onEnd: ends.add);
        await _turn();
        expect(local.asked, [0]);
        s.stop();
        // A new turn starts at once: 'Two.' was queued under the stopped
        // turn, so its stale token keeps it out of the engine even while
        // 'Three.' runs.
        s.say('Three.', onEnd: ends.add);
        local.finishSpeaks();
        await _turn();
        await _turn();
        local.finishSpeaks();
        await _turn();
        await _turn();
        expect(local.asked, [0, 2]);
        expect(local.said, [('One.', false), ('Three.', false)]);
        final out = player.lines.last;
        out.finish();
        expect(ends, [false, false, true]);
      });

      test('her slow load never delays the plan; she joins between calls', () async {
        // A device that passes the core's local check once her facts land.
        const facts = LocalFacts(
          freeMemMb: 4000,
          abi64: true,
          powerSaver: false,
          thermal: 0,
          warmupSpeed: 3,
          cpuDotprodFp16: true,
        );
        final local = FakeLocalVoice();
        final d = FakeSpeechDevice(hasVoice: true, hasPlayer: true)
          ..juneOut = (local, facts)
          ..juneGate = Completer<LoadedLocal?>();
        speechDevice = d;
        addTearDown(() => speechDevice = const SpeechDevice());
        core
          ..voice = const VoiceCaps(stt: false, tts: true)
          ..serverVoices['en'] = 'june@1';
        final speech = Speech(core, preview: false);
        addTearDown(speech.dispose);

        // The route lookup finishes while her load is still running —
        // the plan hears `localVoice: ''`, so the server voice speaks.
        speech.plan('en');
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        final before = speech.plan('en')!;
        expect(before.sources, isNot(contains(SpeakSource.local)));
        expect(before.voice, 'june@1');

        // Her facts land between calls: the stored plan is re-asked
        // with them, and the next call's speaker gets the engine.
        d.juneGate!.complete(d.juneOut);
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        final after = speech.plan('en')!;
        expect(after.sources.first, SpeakSource.local);
        expect(after.voice, 'june-pocket@1');
        expect(speech.speaker('en').local, same(local));
      });

      /// A loaded June on a passing device: [june] is the engine's port,
      /// [facts] what her load measured.
      Speech juneSpeech(
        FakeSpeechDevice d,
        FakeLocalVoice june, {
        LocalFacts facts = okDevice,
        Completer<LoadedLocal?>? gate,
      }) {
        d
          ..juneOut = (june, facts)
          ..juneGate = gate ?? (Completer<LoadedLocal?>()..complete((june, facts)))
          ..factsOut = const DeviceFacts(
            freeMemMb: 4000,
            abi64: true,
            powerSaver: false,
            thermal: 0,
            cpuDotprodFp16: true,
          );
        speechDevice = d;
        addTearDown(() => speechDevice = const SpeechDevice());
        core
          ..voice = const VoiceCaps(stt: false, tts: true)
          ..serverVoices['en'] = 'june@1';
        final speech = Speech(core, preview: false);
        addTearDown(speech.dispose);
        return speech;
      }

      Future<void> letHerLoad(Speech speech) async {
        speech.plan('en');
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
      }

      test('memory pressure frees her once; she returns only on resume', () async {
        final local = FakeLocalVoice();
        final d = FakeSpeechDevice(hasVoice: true, hasPlayer: true);
        final speech = juneSpeech(d, local);
        await letHerLoad(speech);
        expect(speech.plan('en')!.sources.first, SpeakSource.local);
        expect(d.juneCalls, 1);

        // The trim rule (on Android 14+ `onTrimMemory` only delivers
        // UI_HIDDEN and BACKGROUND — the app going away IS the signal):
        // the engine is disposed at once, the plans re-asked, and NO
        // reload starts while the app is away — spending ~1 GB under
        // pressure invites the low-memory killer.
        speech.appPaused();
        d.pressMemory();
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        expect(local.disposes, 1, reason: 'the port is disposed, not left to the GC');
        expect(speech.plan('en')!.sources, isNot(contains(SpeakSource.local)));
        expect(d.juneCalls, 1, reason: 'no reload while the app is away');

        // Asking for her under the same backgrounded state does not
        // reload either — a speaker built now plans without her, and a
        // fresh language's first plan (the `_find` load kick) stays shut.
        expect(speech.speaker('en').local, isNull);
        speech.plan('fr');
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        expect(d.juneCalls, 1, reason: 'a new plan while away must not start the load either');

        // Back in front, the engine reloads in the background, as the
        // startup load does.
        final fresh = FakeLocalVoice();
        d.juneOut = (fresh, okDevice);
        d.juneGate = null;
        speech.appResumed();
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        expect(d.juneCalls, 2);
        expect(speech.plan('en')!.sources.first, SpeakSource.local);
        // A speaker holds its port until disposed — make this one brief.
        final brief = speech.speaker('en');
        expect(brief.local, same(fresh));
        brief.dispose();

        // And she is not double-freed: a second pressure event without
        // a new engine disposes nothing more.
        d.pressMemory();
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        expect(fresh.disposes, 1);
        expect(local.disposes, 1);
      });

      test('a call holding her port defers the release to the call\'s end', () async {
        final local = FakeLocalVoice();
        final d = FakeSpeechDevice(hasVoice: true, hasPlayer: true);
        final speech = juneSpeech(d, local);
        await letHerLoad(speech);

        final speaker = speech.speaker('en');
        speech.appPaused();
        d.pressMemory();
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        // Freed from the plans, but a running call still speaks with
        // her — the ~1 GB is returned when it ends, not mid-sentence.
        expect(speech.plan('en')!.sources, isNot(contains(SpeakSource.local)));
        expect(local.disposes, 0, reason: 'the call still holds the port');

        speaker.dispose();
        expect(local.disposes, 1, reason: 'the call ended: the port goes');
      });

      test('a release during her slow load: the stale engine is disposed', () async {
        final local = FakeLocalVoice();
        final d = FakeSpeechDevice(hasVoice: true, hasPlayer: true);
        final gate = Completer<LoadedLocal?>();
        final speech = juneSpeech(d, local, gate: gate);
        speech.plan('en');
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        expect(d.juneCalls, 1, reason: 'the load is still in flight');

        // The pressure lands mid-load: the epoch moves, so the arriving
        // engine is nobody's — disposed on arrival, never installed.
        speech.appPaused();
        d.pressMemory();
        final stale = FakeLocalVoice();
        gate.complete((stale, okDevice));
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        expect(stale.disposes, 1);
        expect(speech.plan('en')!.sources, isNot(contains(SpeakSource.local)));

        // The resume's reload is a fresh engine — exactly one is live.
        final fresh = FakeLocalVoice();
        d.juneOut = (fresh, okDevice);
        d.juneGate = null;
        speech.appResumed();
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        expect(d.juneCalls, 2);
        final brief = speech.speaker('en');
        expect(brief.local, same(fresh));
        brief.dispose();
        expect(fresh.disposes, 0);
        expect(local.disposes, 0, reason: 'the first load never arrived');
      });

      test('facts re-read between calls: power saver loses local, then regains it', () async {
        final local = FakeLocalVoice();
        final d = FakeSpeechDevice(hasVoice: true, hasPlayer: true);
        final speech = juneSpeech(d, local);
        await letHerLoad(speech);
        expect(speech.plan('en')!.sources.first, SpeakSource.local);

        // The device turns on power saver after her load measured the
        // facts: the re-read hears it and the stored plan loses local.
        d.factsOut = const DeviceFacts(
          freeMemMb: 4000,
          abi64: true,
          powerSaver: true,
          thermal: 0,
          cpuDotprodFp16: true,
        );
        await speech.refreshLocalFacts();
        expect(d.factsReads, 1);
        expect(speech.plan('en')!.sources, isNot(contains(SpeakSource.local)));

        d.factsOut = const DeviceFacts(
          freeMemMb: 4000,
          abi64: true,
          powerSaver: false,
          thermal: 0,
          cpuDotprodFp16: true,
        );
        await speech.refreshLocalFacts();
        expect(d.factsReads, 2);
        expect(speech.plan('en')!.sources.first, SpeakSource.local);
      });

      test('a sentence over her budget is captions, never the platform voice', () async {
        final local = FakeLocalVoice()..tooLong.add('A sentence too long to say.');
        final voice = FakeVoice();
        // One voice per call (ADR-0004; the founder's 2026-11-14
        // decision): the engine's own gate refuses the line before the
        // model runs, so it ends in captions like any line June can't
        // say — a mid-call switch to the platform voice never happens.
        final s = speaker(local: local, plan: localPlan(platform: true), voice: voice);
        expect(s.plan.sources, [SpeakSource.local, SpeakSource.captions]);
        final tap = s.tap();
        final ends = <bool>[];
        s.say('A sentence too long to say.', onEnd: ends.add);
        s.say('A short one.', onEnd: ends.add);
        expect(s.sources, [SpeakSource.captions, SpeakSource.local]);
        // The refused line runs its silent frames to the end; the
        // fitting line then speaks through the player.
        for (var i = 0; i < 60 && player.lines.isEmpty; i++) {
          tap.sample();
          await _turn();
        }
        // The long line is shown, not read: the platform voice never
        // gets it, and the fitting line is still hers.
        expect(voice.said, isEmpty);
        expect(local.said, [('A short one.', false)]);
        player.lines.single.finish();
        expect(ends, [true, true]);
      });

      test('over her budget without a platform voice, the line is captions', () async {
        final local = FakeLocalVoice()..tooLong.add('A sentence too long to say.');
        final s = speaker(local: local);
        s.say('A sentence too long to say.', onEnd: (_) {});
        expect(s.sources, [SpeakSource.captions]);
        expect(local.said, isEmpty);
      });

      test('her files failing their check: the plan never picks local again', () async {
        final local = FakeLocalVoice();
        final d = FakeSpeechDevice(hasVoice: true, hasPlayer: true);
        final speech = juneSpeech(d, local);
        await letHerLoad(speech);
        expect(speech.plan('en')!.sources.first, SpeakSource.local);

        // Her files fail their check on reload — the app's `tryLoad`
        // answers null, never which kind: dropped for the next call's
        // plan, and the reload does not bring her back.
        d.juneGate = Completer<LoadedLocal?>()..complete(null);
        d.pressMemory();
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        final plan = speech.plan('en')!;
        expect(plan.sources, isNot(contains(SpeakSource.local)));
        expect(speech.speaker('en').local, isNull);

        // The next line is never silence without captions: the plan's
        // next source — the server's June — takes it.
        final s = speech.speaker('en');
        final ends = <bool>[];
        s.say(
          'Walks help you.',
          trustedTextId: '11111111-2222-4333-8444-555555555555',
          onEnd: ends.add,
        );
        for (var i = 0; i < 10; i++) {
          await _turn();
        }
        expect(s.sources, [SpeakSource.server]);
        expect(core.serverSaid, ['Walks help you.']);
        expect(local.said, isEmpty);
        s.stop();
      });
    });

    group('interruptions: the call under pressure (H3)', () {
      MiraSpeaker speakerFor(FakeLocalVoice local) {
        final s = MiraSpeaker(
          core,
          lang: 'en',
          plan: core.voiceSpeakPlan(
            const SpeakFacts(
              lang: 'en',
              packVoice: '',
              serverVoice: 'june@1',
              platformVoice: false,
              localVoice: 'june-pocket@1',
              localFacts: okDevice,
            ),
          ),
          player: player,
          local: local,
          pack: fakePack(lines: const []),
          clock: clock,
        );
        // The call disposes its speaker.
        return s;
      }

      CallController call(FakeCall machine, FakeEar ear, MiraSpeaker speaker) {
        final c = CallController(
          machine: machine,
          mira: MiraConversation(core, preview: false),
          ear: ear,
          speaker: speaker,
          lang: 'en',
        );
        addTearDown(c.dispose);
        return c;
      }

      test(
        'backgrounded mid-sentence: she stops unfinished, the mic stays shut until return',
        () async {
          final local = FakeLocalVoice()..hold = true;
          final s = speakerFor(local);
          final machine = FakeCall();
          final ear = FakeEar();
          final c = call(machine, ear, s);

          c.start(greeting: 'Hi.');
          await _turn();
          expect(local.asked, [0]);

          c.pause();
          // The generation's epoch ends it; the queued speak resolves into
          // a stopped turn, so the machine hears finished:false and asks
          // to listen — held for the return.
          local.finishSpeaks();
          await _turn();
          await _turn();
          expect(local.cancels, greaterThan(0));
          expect(ear.opened, 0);
          expect(machine.mic, isNotNull);
          expect(c.ended, isFalse);

          c.resume();
          await _turn();
          expect(ear.opened, 1);
          expect(ear.listening, isTrue);
        },
      );

      test('backgrounded with the mic open: it closes, and re-opens on return', () async {
        final s = speakerFor(FakeLocalVoice());
        final machine = FakeCall();
        final ear = FakeEar();
        final c = call(machine, ear, s);

        c.start();
        await _turn();
        expect(ear.listening, isTrue);

        c.pause();
        await _turn();
        expect(ear.cancelled, 1);
        expect(ear.listening, isFalse);

        c.resume();
        await _turn();
        expect(ear.opened, 2);
        expect(ear.listening, isTrue);
        // And she still hears: a phrase flows as if uninterrupted.
        ear.say('I slept badly');
        await _turn();
        await _turn();
        expect(machine.heardText.isNotEmpty || machine.turn != null, isTrue);
      });

      test('a speak asked while backgrounded never generates; it ends unfinished', () async {
        final local = FakeLocalVoice();
        final s = speakerFor(local);
        final machine = FakeCall();
        final ear = FakeEar();
        final c = call(machine, ear, s);

        // The app is hidden before the call starts: her greeting's speak
        // is suppressed — nothing generates, the turn ends unfinished
        // (the machine's own no-voice rule), and it asks to listen,
        // which waits for the return.
        c.pause();
        c.start(greeting: 'Hi.');
        await _turn();
        await _turn();
        expect(local.asked, isEmpty);
        expect(local.said, isEmpty);
        expect(machine.state, 'listening');
        expect(ear.opened, 0);

        c.resume();
        await _turn();
        expect(ear.listening, isTrue);
      });

      test('the screen closing mid-sentence ends it unfinished and never hangs', () async {
        final local = FakeLocalVoice()..hold = true;
        final s = speakerFor(local);
        final machine = FakeCall();
        final c = call(machine, FakeEar(), s);

        c.start(greeting: 'Hi.');
        await _turn();
        expect(local.asked, [0]);

        c.dispose();
        local.finishSpeaks();
        await _turn();
        await _turn();
        expect(local.cancels, greaterThan(0));
        expect(machine.state, 'ended');
      });
    });

    test('the pace is learned only when the platform voice spoke', () async {
      final voice = FakeVoice();
      final pace = VoicePace();
      final speaker = MiraSpeaker(
        core,
        lang: 'en',
        plan: plan(pack: 'june@1', platform: true),
        voice: voice,
        player: player..hold = false,
        pack: fakePack(lines: [(safety, 'en', true)]),
        pace: pace,
        clock: clock,
      );
      addTearDown(speaker.dispose);
      speaker.say('One.', onEnd: (_) {});
      await _turn();
      expect(pace.k, 1.25);
      // A recorded line (exact) teaches nothing, and leaves the pace alone.
      speaker.say(safety, safety: true, onEnd: (_) {});
      for (var i = 0; i < 4; i++) {
        await _turn();
      }
      expect(speaker.sources, [SpeakSource.platform, SpeakSource.recorded]);
      expect(speaker.speaking, isFalse);
      expect(pace.k, 1.25);
      speaker.say('Two.', onEnd: (_) {});
      expect(core.lines.last.pace, 1.25);
      await _turn();
      expect(pace.k, closeTo(1.5625, 1e-9));

      // Captions teach nothing either.
      final quiet = MiraSpeaker(core, lang: 'en', pace: pace, clock: clock);
      addTearDown(quiet.dispose);
      final ends = <bool>[];
      quiet.say('Take your time.', onEnd: ends.add);
      for (var i = 0; i < 10 && ends.isEmpty; i++) {
        quiet.tap().sample();
      }
      expect(ends, [true]);
      expect(pace.k, closeTo(1.5625, 1e-9));
    });

    testWidgets('an exact line that failed teaches no pace', (tester) async {
      final pace = VoicePace()..k = 1.25;
      player.mute = true;
      final speaker = MiraSpeaker(
        core,
        lang: 'en',
        plan: plan(pack: 'june@1', platform: true),
        voice: FakeVoice(),
        player: player,
        pack: fakePack(lines: [(safety, 'en', true)]),
        pace: pace,
        clock: clock,
      );
      final ends = <bool>[];
      speaker.say(safety, safety: true, onEnd: ends.add);
      await tester.pump();
      await tester.pump(soundDeadline);
      for (var i = 0; i < 80 && ends.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(speaker.sources, [SpeakSource.captions]);
      expect(ends, [false]);
      expect(pace.k, 1.25);
      speaker.dispose();
    });

    test('her recorded line plays after the platform voice’s, never over it', () async {
      final voice = FakeVoice()..hold = true;
      final speaker = MiraSpeaker(
        core,
        lang: 'en',
        plan: plan(pack: 'june@1', platform: true),
        voice: voice,
        player: player,
        pack: fakePack(lines: [(safety, 'en', true)]),
        clock: clock,
      );
      addTearDown(speaker.dispose);
      speaker.say('One.', onEnd: (_) {});
      speaker.say(safety, safety: true, onEnd: (_) {});
      speaker.say('Two.', onEnd: (_) {});
      await _turn();
      await _turn();
      // The voice has only the line before the recording.
      expect(voice.said, ['One.']);
      expect(player.lines, isEmpty);
      voice.finish();
      await _turn();
      await _turn();
      expect(player.lines, hasLength(1));
      expect(voice.said, ['One.']);
      player.lines.single.finish();
      await _turn();
      expect(voice.said, ['One.', 'Two.']);
      // Stopped, the voice falls silent.
      speaker.stop();
      expect(voice.stops, 1);
    });
  });
}
