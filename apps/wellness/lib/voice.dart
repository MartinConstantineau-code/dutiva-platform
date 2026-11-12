// Talking with Mira (ADR-0003): dictation into any of the app's writing
// fields, her replies read aloud, and the voice call. The rules are the
// core's: where to listen and speak (on the device first, then Dutiva's
// own speech service, then the platform's only with the member's consent
// to services outside Canada), what is said aloud, and the call itself.
// `dutiva_voice` listens and speaks; this file wires the two together.
//
// Nothing is recorded or kept: a phrase lives in memory until it is
// recognized. The member starts every listening.

import 'dart:async';
import 'dart:typed_data';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'mira.dart';

/// The device's ear and voice (a fake in tests).
class SpeechDevice {
  const SpeechDevice();

  Future<DeviceCaps> caps(String lang) => DeviceSpeech.instance.caps(lang);

  /// The platform's recognizer, on the device or (with consent) its own.
  Ear ear({required bool onDevice}) => DeviceEar(onDevice: onDevice);

  /// The product's speech service, through the microphone.
  Ear serverEar(Transcribe transcribe) => ServerEar(transcribe);

  Voice voice() => DeviceVoice();

  /// Keeps the screen on (during a call only).
  Future<void> keepAwake(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } on Object {
      // The platform has no wake lock: the call goes on regardless.
    }
  }
}

/// The app's device speech (replaced in tests).
SpeechDevice speechDevice = const SpeechDevice();

typedef _Routes = ({String? listen, String? speak, bool serverEar});

/// What the app can use to listen and speak, per language, and what is
/// being read aloud.
class Speech extends ChangeNotifier {
  Speech(this._core, {required this.preview});

  final CorePort _core;

  /// The preview vault reaches no server: only the device's own speech.
  final bool preview;

  final _asked = <String, Future<void>>{};
  final _known = <String, _Routes>{};
  Voice? _voice;

  /// Finds again where speech goes (the member changed their consent).
  void refresh() {
    _asked.clear();
    _known.clear();
    notifyListeners();
  }

  void _find(String lang) {
    _asked[lang] ??= () async {
      final device = await speechDevice.caps(lang);
      var stt = false;
      var consent = false;
      if (!preview) {
        try {
          stt = (await _core.voiceCaps()).stt;
        } on Object {
          // Offline, or the service is not set up: the device only.
        }
        try {
          consent = await _core.cloudAiConsent();
        } on Object {
          // Unknown reads as no.
        }
      }
      _known[lang] = (
        listen: _core.voiceListenRoute(
          onDevice: device.onDeviceEar,
          server: stt,
          platform: device.platformEar,
          consent: consent,
        ),
        // The service's voice is not played yet: a device voice or none.
        speak: _core.voiceSpeakRoute(deviceVoice: device.voice, server: false),
        serverEar: stt,
      );
      notifyListeners();
    }();
  }

  /// Where listening goes in [lang]: `device`, `server`, `platform`, or
  /// null (no mic is shown), once known.
  String? listenRoute(String lang) {
    _find(lang);
    return _known[lang]?.listen;
  }

  /// Where speaking goes in [lang], once known.
  String? speakRoute(String lang) {
    _find(lang);
    return _known[lang]?.speak;
  }

  /// A new ear for one phrase in [lang], on the route the core chose.
  Ear? ear(String lang) {
    final r = _known[lang];
    return switch (r?.listen) {
      'device' when r!.serverEar => FallbackEar(
        speechDevice.ear(onDevice: true),
        speechDevice.serverEar(_transcribe),
      ),
      'device' => speechDevice.ear(onDevice: true),
      'server' => speechDevice.serverEar(_transcribe),
      'platform' => speechDevice.ear(onDevice: false),
      _ => null,
    };
  }

  Future<String> _transcribe(Uint8List pcm, int rate, String lang) =>
      _core.transcribe(pcm, rate, lang);

  /// Her voice in [lang], where there is one.
  Voice? voice(String lang) =>
      _known[lang]?.speak == 'device' ? (_voice ??= speechDevice.voice()) : null;

  /// A new call with Mira (the core's).
  CallMachine newCall() => _core.newVoiceCall();

  /// The words of a reply as said aloud.
  String spoken(String markdown) => _core.voiceSpokenText(markdown);

  /// The reply being read aloud.
  String? reading;

  /// Reads one of her replies aloud; another one stops first.
  Future<void> read(String id, String markdown, String lang) async {
    final v = voice(lang);
    if (v == null) return;
    await stopReading();
    reading = id;
    notifyListeners();
    await v.say(
      spoken(markdown),
      lang,
      onEnd: (_) {
        if (reading != id) return;
        reading = null;
        notifyListeners();
      },
    );
  }

  Future<void> stopReading() async {
    if (reading == null) return;
    reading = null;
    notifyListeners();
    await _voice?.stop();
  }
}

/// Dictation into [controller]: shown only where the core found a way to
/// listen. What is heard joins what was written; a failure says why.
class MicButton extends StatefulWidget {
  const MicButton({
    super.key,
    required this.speech,
    required this.controller,
    this.enabled = true,
    this.id = 'mic',
  });
  final Speech speech;
  final TextEditingController controller;
  final bool enabled;

  /// The button's key in tests.
  final String id;

  @override
  State<MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<MicButton> {
  Ear? _ear;
  String _before = '';

  @override
  void dispose() {
    unawaited(_ear?.cancel());
    super.dispose();
  }

  Future<void> _toggle(String lang) async {
    Feel.selection();
    if (_ear case final ear?) {
      await ear.stop();
      return;
    }
    final ear = widget.speech.ear(lang);
    if (ear == null) return;
    _before = widget.controller.text.trimRight();
    setState(() => _ear = ear);
    final finals = <String>[];
    await ear.open(lang, (e) {
      if (!mounted || _ear != ear) return;
      switch (e) {
        case Heard(:final text, :final isFinal):
          if (isFinal) finals.add(text);
          _write([...finals, if (!isFinal) text].join(' '));
        case EarEnded():
          setState(() => _ear = null);
        case EarFailed(:final failure):
          setState(() => _ear = null);
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(context.t(dictationFailure(failure)))));
      }
    });
  }

  void _write(String words) {
    final text = [if (_before.isNotEmpty) _before, words.trim()].join(' ');
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.speech,
    builder: (context, _) {
      final lang = context.isFrench ? 'fr' : 'en';
      if (widget.speech.listenRoute(lang) == null) return const SizedBox.shrink();
      final on = _ear != null;
      final t = WellnessTokens.of(context);
      return IconButton(
        key: ValueKey(widget.id),
        tooltip: context.t(on ? WellnessVoice.stop : WellnessVoice.mic),
        isSelected: on,
        onPressed: widget.enabled || on ? () => _toggle(lang) : null,
        icon: Icon(on ? LucideIcons.square : LucideIcons.mic, color: on ? t.clay : null),
      );
    },
  );
}

/// Makes the app's [Speech] reachable from any field.
class SpeechScope extends InheritedNotifier<Speech> {
  const SpeechScope({super.key, required Speech speech, required super.child})
    : super(notifier: speech);

  static Speech? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SpeechScope>()?.notifier;
}

/// A mic for [controller], where the app has speech.
Widget? micFor(BuildContext context, TextEditingController controller, {String id = 'mic'}) {
  final speech = SpeechScope.maybeOf(context);
  return speech == null ? null : MicButton(speech: speech, controller: controller, id: id);
}

/// One voice call: the core's machine, the ear, her voice and Mira's
/// conversation, joined. The machine decides; this does what it says.
class CallController extends ChangeNotifier {
  CallController({
    required this.machine,
    required this.mira,
    required this.ear,
    required this.voice,
    required this.lang,
  }) : view = machine.view();

  final CallMachine machine;
  final MiraConversation mira;
  final Ear ear;
  final Voice voice;
  final String lang;

  /// What the strip shows.
  CallView view;

  bool get ended => view.state == 'ended';

  final _timers = <Timer>[];
  String _draft = '';

  void start() {
    _draft = mira.draft.text;
    mira.draft.clear();
    _run(machine.start());
  }

  void tap() => _run(machine.tap());
  void toggleMute() => _run(machine.toggleMute());
  void toggleQuiet() => _run(machine.toggleQuiet());

  void end() {
    if (ended) return;
    _run(machine.end());
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    mira.turnListener = null;
    if (mira.draft.text.isEmpty) mira.draft.text = _draft;
  }

  bool _disposed = false;

  @override
  void dispose() {
    end();
    _disposed = true;
    super.dispose();
  }

  void _run(List<CallAction> actions) {
    // A signal that arrives after the call closed (her voice cut short,
    // the ear's last word) changes nothing.
    if (_disposed) return;
    for (final a in actions) {
      _act(a);
    }
    view = machine.view();
    notifyListeners();
  }

  void _act(CallAction a) {
    switch (a.action) {
      case 'open_mic':
        final session = a.id;
        unawaited(
          ear.open(
            lang,
            (e) => _run(switch (e) {
              Heard(:final text, :final isFinal) => machine.heard(session, text, isFinal: isFinal),
              EarEnded() => machine.earEnded(session),
              EarFailed(:final failure) => machine.earFailed(session, failure),
            }),
          ),
        );
      case 'stop_mic':
        unawaited(ear.stop());
      case 'cancel_mic':
        unawaited(ear.cancel());
      case 'arm_silence':
        _arm(a.ms, () => machine.silence(a.id));
      case 'send':
        final turn = a.id;
        mira.turnListener = MiraTurnListener(
          event: (e) => switch (e.kind) {
            MiraEventKind.delta => _run(machine.replyDelta(turn, e.text)),
            MiraEventKind.busy => _run(machine.replyBusy(turn, e.tools)),
            _ => null,
          },
          done: (ok) => _run(machine.replyDone(turn, ok: ok)),
        );
        mira.draft.text = a.text;
        unawaited(mira.send(lang));
      case 'arm_reply_deadline':
        _arm(a.ms, () => machine.replyDeadline(a.id));
      case 'stop_reply':
        unawaited(mira.stop());
      case 'speak':
        final turn = a.id;
        unawaited(
          voice.say(
            a.text,
            lang,
            onStart: () => _run(machine.speechStarted(turn)),
            onEnd: (finished) => _run(machine.speechEnded(turn, finished: finished)),
          ),
        );
      case 'stop_speaking':
        unawaited(voice.stop());
      case 'keep_awake':
        unawaited(speechDevice.keepAwake(a.on_));
    }
  }

  void _arm(int ms, List<CallAction> Function() fire) {
    late final Timer timer;
    timer = Timer(Duration(milliseconds: ms), () {
      _timers.remove(timer);
      if (!ended) _run(fire());
    });
    _timers.add(timer);
  }
}

/// The call, in place of the composer while it lasts: what is happening,
/// what she heard, and the member's controls. Tapping it is the call's
/// one gesture: talk, send, interrupt, or try again.
class CallStrip extends StatelessWidget {
  const CallStrip({super.key, required this.call, required this.onEnd});
  final CallController call;
  final VoidCallback onEnd;

  Msg? _line(CallView v) {
    if (v.muted) return WellnessVoice.muted;
    return switch (v.state) {
      'listening' when v.quiet => WellnessVoice.recording,
      'listening' => v.heard.isEmpty ? WellnessVoice.listening : WellnessVoice.hearing,
      'thinking' => v.busy.isEmpty ? WellnessVoice.thinking : miraBusyLabel(v.busy),
      'speaking' => WellnessVoice.speaking,
      'quiet' => v.quiet ? WellnessVoice.pttHint : WellnessVoice.talk,
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        final v = call.view;
        final note = callNote(v.note);
        final line = _line(v);
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            WellnessSpace.lg,
            WellnessSpace.sm,
            WellnessSpace.lg,
            WellnessSpace.md,
          ),
          child: Card(
            key: const ValueKey('call-strip'),
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                Feel.selection();
                call.tap();
              },
              child: Padding(
                padding: const EdgeInsets.all(WellnessSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          v.state == 'speaking' ? LucideIcons.audioLines : LucideIcons.mic,
                          size: 18,
                          color: t.accentStrong,
                        ),
                        const SizedBox(width: WellnessSpace.sm),
                        Expanded(
                          child: Text(
                            context.t(WellnessVoice.callTitle),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: WellnessSpace.sm),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        context.t(note ?? line ?? WellnessVoice.callTitle),
                        key: const ValueKey('call-line'),
                        style: TextStyle(color: note == null ? t.text2 : t.clay, height: 1.45),
                      ),
                    ),
                    if (note != null)
                      Text(
                        context.t(WellnessVoice.retry),
                        style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                      ),
                    if (v.heard.isNotEmpty && v.state != 'speaking') ...[
                      const SizedBox(height: WellnessSpace.sm),
                      Text(
                        v.heard,
                        key: const ValueKey('call-heard'),
                        style: TextStyle(color: t.text, fontStyle: FontStyle.italic, height: 1.5),
                      ),
                    ],
                    const SizedBox(height: WellnessSpace.md),
                    Wrap(
                      spacing: WellnessSpace.sm,
                      runSpacing: WellnessSpace.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        IconButton.filledTonal(
                          key: const ValueKey('call-mute'),
                          tooltip: context.t(v.muted ? WellnessVoice.unmute : WellnessVoice.mute),
                          isSelected: v.muted,
                          onPressed: () {
                            Feel.selection();
                            call.toggleMute();
                          },
                          icon: Icon(v.muted ? LucideIcons.micOff : LucideIcons.mic),
                        ),
                        OutlinedButton(
                          key: const ValueKey('call-mode'),
                          onPressed: () {
                            Feel.selection();
                            call.toggleQuiet();
                          },
                          child: Text(
                            context.t(v.quiet ? WellnessVoice.ptt : WellnessVoice.openMic),
                          ),
                        ),
                        FilledButton.icon(
                          key: const ValueKey('call-end'),
                          style: FilledButton.styleFrom(
                            backgroundColor: t.claySoft,
                            foregroundColor: t.clay,
                          ),
                          onPressed: () {
                            Feel.commit();
                            onEnd();
                          },
                          icon: const Icon(LucideIcons.phoneOff, size: 18),
                          label: Text(context.t(WellnessVoice.callEnd)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
