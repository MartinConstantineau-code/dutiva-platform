// Talking with Mira (ADR-0003): dictation into any of the app's writing
// fields, her replies read aloud, and the voice call. The rules are the
// core's: where to listen (on the device first, then Dutiva's own speech
// service, then the platform's only with the member's consent to services
// outside Canada), where to speak (ADR-0004: the app reports the facts for
// a language, the core gives the call's plan), what is said aloud, and the
// call itself. `dutiva_voice` listens, speaks and plays; this file wires
// them together. In a call her sentences go through a MiraSpeaker, which
// picks each line's source with the core and moves her lips
// (mira_speaker.dart), and her face sits beside the strip.
//
// Nothing is recorded or kept: a phrase lives in memory until it is
// recognized. The member starts every listening.

import 'dart:async';
import 'dart:typed_data';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_mira/dutiva_mira.dart' show MiraView;
import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show Clipboard, ClipboardData, rootBundle;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'june_voice.dart';
import 'mira.dart';
import 'mira_figure.dart';
import 'mira_speaker.dart';
import 'reach_988.dart';
import 'voice_pack.dart';

/// The device's ear and voice (a fake in tests).
class SpeechDevice {
  const SpeechDevice();

  Future<DeviceCaps> caps(String lang) => DeviceSpeech.instance.caps(lang);

  /// The platform's recognizer, on the device or (with consent) its own.
  /// In a browser the ear on the device is a speech model in a worker,
  /// with [fallback] (the product's service) while the model downloads.
  Ear ear({required bool onDevice, Transcribe? fallback}) =>
      (onDevice ? modelEar(fallback: fallback) : null) ?? DeviceEar(onDevice: onDevice);

  /// The product's speech service, through the microphone.
  Ear serverEar(Transcribe transcribe) => ServerEar(transcribe);

  /// How far the browser ear's model has downloaded (0 to 1), while it
  /// downloads the first time; null otherwise.
  ValueListenable<double?> get earDownload => modelEarDownload;

  Voice voice() => DeviceVoice();

  /// The player for exact speech (where [DeviceCaps.player] says so).
  Player player() => DevicePlayer();

  /// The recorded pack bundled with the app.
  Future<VoicePack> pack() => VoicePack.load(rootBundle);

  /// June on the device, loaded and warmed, where she is installed and
  /// the engine accepts her files (a fake in tests).
  Future<LoadedLocal?> june() => JuneVoice.tryLoad();

  /// The device's own facts for the core's local-voice check, re-read on
  /// demand (ADR-0004 — reported, not decided).
  Future<DeviceFacts?> deviceFacts() => DeviceSpeech.instance.deviceFacts();

  /// June's packs from Google Play (ADR-0004): `unavailable` where no
  /// store delivers them.
  Future<JunePacks> junePacks() => DeviceSpeech.instance.junePacks();

  /// Asks the store for June's packs.
  Future<JunePacks> fetchJune() => DeviceSpeech.instance.fetchJune();

  /// The store's dialog: allow mobile data, or confirm the download.
  Future<bool> confirmJune() => DeviceSpeech.instance.confirmJune();

  /// Removes June's packs.
  Future<bool> removeJune() => DeviceSpeech.instance.removeJune();

  /// June's files are on this device at all (Play's packs, or a debug
  /// install by `tool/install_june.dart`).
  Future<bool> juneOnDevice() => JuneVoice.installed();

  /// June's packs as they download.
  Stream<JunePacks> get junePackUpdates => DeviceSpeech.instance.junePackUpdates;

  /// The OS asking for memory back (Android's `onTrimMemory`; an empty
  /// stream where the platform does not report it).
  Stream<void> get memoryPressure => DeviceSpeech.instance.onMemoryPressure;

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

typedef _Routes = ({String? listen, SpeakPlan plan, bool serverEar, bool player});

/// What the app can use to listen and speak, per language, and what is
/// being read aloud.
class Speech extends ChangeNotifier {
  Speech(this._core, {required this.preview}) {
    // The OS asking for memory back drops the engine (~1 GB loaded):
    // she is freed, the stored plans re-asked without her, and the
    // background load brings her back where the device still allows it.
    _pressure = speechDevice.memoryPressure.listen((_) => releaseLocal());
  }

  late final StreamSubscription<void> _pressure;

  final CorePort _core;

  /// The preview vault reaches no server: only the device's own speech.
  final bool preview;

  final _asked = <String, Future<void>>{};
  final _known = <String, _Routes>{};
  Voice? _voice;
  Player? _player;
  Future<VoicePack>? _pack;
  VoicePack _packNow = VoicePack.empty;

  /// June on the device: loading and her warm-up run in the background —
  /// they take minutes on a slow device, so a plan never waits on them.
  /// Until her facts are in, the plan hears `localVoice: ''`; when they
  /// land, the stored plans are re-asked — between calls, never inside
  /// one (a call keeps the speaker its plan gave it).
  Future<LoadedLocal?>? _june;
  LoadedLocal? _juneNow;

  /// The load epoch: `releaseLocal` bumps it, so a load that was in
  /// flight when the engine was freed is disposed on arrival — never
  /// installed beside its replacement (two engines would be ~2 GB).
  int _juneEpoch = 0;

  /// Live speakers holding each port, so a released engine is freed
  /// only once no call still uses it — at once between calls, at the
  /// call's end during one.
  final _localUsers = <LocalVoicePort, int>{};
  final _releasing = <LocalVoicePort>{};

  /// The app is away: no load starts while the OS may be reclaiming
  /// memory (spending ~1 GB under pressure invites the low-memory
  /// killer). The engine wanted again once the app is back in front.
  bool _inBackground = false;
  bool _localDropped = false;

  /// The facts each language's plan was asked with, so a later June can
  /// re-ask them — only the local fields change.
  final _inputs = <String, SpeakFacts>{};

  Future<LoadedLocal?> _loadJune() {
    _localDropped = false;
    final epoch = _juneEpoch;
    return _june ??= speechDevice.june().then((j) {
      if (epoch != _juneEpoch) {
        // Released while it loaded: the result is nobody's — freed at
        // once, never installed.
        j?.$1.dispose();
        return null;
      }
      _juneNow = j;
      _juneReady();
      return j;
    });
  }

  /// Her facts are in: re-ask every stored plan with them. A call that
  /// already started keeps its speaker and plan; the next one may hear
  /// `local`.
  void _juneReady() {
    final june = _juneNow;
    if (june == null) return;
    _setLocal('june-pocket@1', june.$2);
  }

  /// June's voice and facts in every stored plan: her arrival puts her
  /// in, her release takes her out, and a facts re-read refreshes them —
  /// all between calls (a running call keeps the speaker its plan gave
  /// it). Re-asks only where the stored facts actually differ.
  void _setLocal(String voice, LocalFacts? facts) {
    var changed = false;
    for (final lang in _inputs.keys.toList()) {
      final base = _inputs[lang]!;
      if (base.localVoice == voice && _sameFacts(base.localFacts, facts)) continue;
      _inputs[lang] = SpeakFacts(
        lang: base.lang,
        packVoice: base.packVoice,
        serverVoice: base.serverVoice,
        platformVoice: base.platformVoice,
        localVoice: voice,
        localFacts: facts,
      );
      final r = _known[lang];
      if (r != null) {
        _known[lang] = (
          listen: r.listen,
          plan: _core.voiceSpeakPlan(_inputs[lang]!),
          serverEar: r.serverEar,
          player: r.player,
        );
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  static bool _sameFacts(LocalFacts? a, LocalFacts? b) =>
      a == null && b == null ||
      a != null &&
          b != null &&
          a.freeMemMb == b.freeMemMb &&
          a.abi64 == b.abi64 &&
          a.powerSaver == b.powerSaver &&
          a.thermal == b.thermal &&
          a.cpuDotprodFp16 == b.cpuDotprodFp16 &&
          a.warmupSpeed == b.warmupSpeed;

  /// The OS asked for memory back (on Android 14+ `onTrimMemory` only
  /// delivers `UI_HIDDEN` and `BACKGROUND`, so in practice this fires
  /// when the app leaves the screen — releasing her there is the rule):
  /// June's engine, about a gigabyte loaded, is disposed the moment no
  /// speaker holds it, and the stored plans lose her — a call already
  /// running on her keeps its speaker until it ends. She is NOT
  /// reloaded here: spending ~1 GB under memory pressure invites the
  /// low-memory killer, so the load waits for the app's return to the
  /// front, or for the next plan that wants her.
  /// Her files came or went (the member's download, or Remove): the
  /// engine is dropped and, while the app is in front, loaded again from
  /// wherever her files now are. The next call's plan hears the result.
  void juneChanged() {
    releaseLocal();
    _june = null;
    if (!_inBackground) unawaited(_loadJune());
  }

  /// Loads June now if she isn't loaded or loading (the member opened
  /// her screen): never while the app is away.
  void wantJune() {
    if (_june == null && !_inBackground) unawaited(_loadJune());
  }

  /// The core's plan for [lang] speaks with June on this device.
  bool juneSpeaks(String lang) => plan(lang)?.sources.contains(SpeakSource.local) ?? false;

  /// June is loaded on this device (her facts measured), whether or not
  /// the core's check let her speak.
  bool get juneLoaded => _juneNow != null;

  void releaseLocal() {
    if (_juneNow == null && _june == null) return;
    _juneEpoch++; // a load in flight now lands stale: disposed, never installed
    _releasePort(_juneNow);
    _juneNow = null;
    _june = null;
    _localDropped = true;
    _setLocal('', null);
  }

  /// Frees [old]'s port at once where no speaker uses it, else marks it
  /// for the call's end (`_speakerDone` disposes when its count runs
  /// out). The engine's memory is returned deterministically, not when
  /// the GC's finalizer gets to it.
  void _releasePort(LoadedLocal? old) {
    final port = old?.$1;
    if (port == null) return;
    if ((_localUsers[port] ?? 0) == 0) {
      port.dispose();
    } else {
      _releasing.add(port);
    }
  }

  void _speakerDone(LocalVoicePort? port) {
    if (port == null) return;
    final left = (_localUsers[port] ?? 0) - 1;
    if (left > 0) {
      _localUsers[port] = left;
      return;
    }
    _localUsers.remove(port);
    if (_releasing.remove(port)) port.dispose();
  }

  /// The app left the screen: no engine load starts while away (the
  /// trim rule is what backgrounded means on Android 14+).
  void appPaused() {
    _inBackground = true;
  }

  /// Back in front: an engine the trim rule dropped reloads in the
  /// background, the way the startup load works; a device that stopped
  /// qualifying never returns.
  void appResumed() {
    _inBackground = false;
    if (_localDropped && _june == null) unawaited(_loadJune());
  }

  /// The device's facts can change after her load measured them — power
  /// saver turned on, the phone warm, memory tight. Re-read between
  /// calls (never inside one: a call keeps the speaker its plan gave
  /// it); the warm-up speed keeps its loaded value — only the device's
  /// answers are re-read.
  Future<void> refreshLocalFacts() async {
    final june = _juneNow;
    if (june == null) return;
    final device = await speechDevice.deviceFacts();
    if (device == null || !identical(_juneNow, june)) return;
    _juneNow = (june.$1, localFactsOf(device, june.$2.warmupSpeed));
    _setLocal('june-pocket@1', _juneNow!.$2);
  }

  /// Finds again where speech goes (the member changed their consent).
  void refresh() {
    _asked.clear();
    _known.clear();
    _inputs.clear();
    notifyListeners();
  }

  /// Asks again for any language that found no voice or no ear: the
  /// device's speech engine can be slow to start the first time, and a
  /// miss then must not last until the app restarts. Called on resume —
  /// when the device's facts may also have changed while the app was
  /// away.
  void retryMissing() {
    unawaited(refreshLocalFacts());
    final missing = [
      for (final MapEntry(:key, :value) in _known.entries)
        if (!_sounds(value.plan) || value.listen == null) key,
    ];
    for (final lang in missing) {
      _asked.remove(lang);
      _known.remove(lang);
      _inputs.remove(lang);
    }
    if (missing.isNotEmpty) notifyListeners();
  }

  void _find(String lang) {
    _asked[lang] ??= () async {
      final device = await speechDevice.caps(lang);
      final pack = _packNow = await (_pack ??= speechDevice.pack());
      var caps = const VoiceCaps(stt: false, tts: false);
      var consent = false;
      var serverVoice = '';
      if (!preview) {
        try {
          caps = await _core.voiceCaps();
        } on Object {
          // Offline, or the service is not set up: the device only.
        }
        try {
          consent = await _core.cloudAiConsent();
        } on Object {
          // Unknown reads as no.
        }
        // June's exact server route is configured independently of the
        // legacy plain-audio TTS capability: a non-empty configured voice
        // is the fact that matters here.
        if (device.player) {
          try {
            serverVoice = await _core.voiceServerVoice(lang);
          } on Object {
            // Unknown: no voice from the service.
          }
        }
      }
      // June on the device loads in the background — her warm-up is
      // minutes on a slow device, so the route never waits: until the
      // facts land the plan hears `localVoice: ''`, and `_juneReady`
      // re-asks between calls. Never while the app is away — the trim
      // rule dropped her under pressure; reloading under the same
      // pressure invites the low-memory killer.
      if (device.player && _juneNow == null && !_inBackground) unawaited(_loadJune());
      _inputs[lang] = SpeakFacts(
        lang: lang,
        packVoice: device.player ? _core.voicePackVoice(pack.voiceFor(lang), pack.recipe) : '',
        serverVoice: serverVoice,
        platformVoice: device.voice,
        localVoice: _juneNow == null ? '' : 'june-pocket@1',
        localFacts: _juneNow?.$2,
      );
      _known[lang] = (
        listen: _core.voiceListenRoute(
          onDevice: device.onDeviceEar,
          server: caps.stt,
          platform: device.platformEar,
          consent: consent,
        ),
        // The facts for the language; the core chooses (ADR-0004).
        plan: _core.voiceSpeakPlan(_inputs[lang]!),
        serverEar: caps.stt,
        player: device.player,
      );
      notifyListeners();
    }();
  }

  /// Where listening goes in [lang]: `device`, `server`, `platform`, or
  /// null (no mic is shown), once known; null for the rest of the visit
  /// once listening could not start here ([earUnavailable]).
  String? listenRoute(String lang) {
    _find(lang);
    if (_earDown) return null;
    return _known[lang]?.listen;
  }

  bool _earDown = false;

  /// The ear's one-time download was said (once a visit, as it starts).
  bool toldDownload = false;

  /// Listening could not start on this device (the mic stream or the
  /// recognizer refused): the mic, the voice call and the video call stop
  /// being offered until the app opens again, rather than failing each
  /// time they are tried.
  void earUnavailable() {
    if (_earDown) return;
    _earDown = true;
    notifyListeners();
  }

  /// The speaking plan for a call in [lang] (the core's), once known.
  SpeakPlan? plan(String lang) {
    _find(lang);
    return _known[lang]?.plan;
  }

  /// She can speak her ordinary lines in [lang] (not captions alone): a
  /// voice call can start.
  bool canSpeak(String lang) => _sounds(plan(lang));

  /// Her replies can be read aloud in [lang]: the plan speaks with the
  /// platform voice (Read aloud and voice replies use it alone).
  bool canRead(String lang) => plan(lang)?.sources.contains(SpeakSource.platform) ?? false;

  static bool _sounds(SpeakPlan? plan) =>
      plan != null && plan.sources.any((s) => s != SpeakSource.captions);

  /// A new ear for one phrase in [lang], on the route the core chose.
  Ear? ear(String lang) {
    final r = _known[lang];
    return switch (r?.listen) {
      'device' when r!.serverEar => FallbackEar(
        speechDevice.ear(onDevice: true, fallback: _transcribe),
        speechDevice.serverEar(_transcribe),
      ),
      'device' => speechDevice.ear(onDevice: true),
      'server' => speechDevice.serverEar(_transcribe),
      'platform' => speechDevice.ear(onDevice: false),
      _ => null,
    };
  }

  /// The speech service; refused because this member has no cloud AI
  /// access (ADR-0011), the phrase fails as `invite-only`, never as a
  /// dead microphone.
  Future<String> _transcribe(Uint8List pcm, int rate, String lang) async {
    try {
      return await _core.transcribe(pcm, rate, lang);
    } on Failure catch (f) {
      if (f.code == 'not_a_member') throw EarFailure('invite-only', f.code);
      rethrow;
    }
  }

  /// The platform voice in [lang], where the plan uses it (her ordinary
  /// lines, or a safety reply with no recording).
  Voice? voice(String lang) {
    final p = _known[lang]?.plan;
    final uses =
        p != null &&
        (p.sources.contains(SpeakSource.platform) || p.safety.contains(SpeakSource.platform));
    return uses ? (_voice ??= speechDevice.voice()) : null;
  }

  /// The platform voice's pace, per language: in memory only.
  final _paces = <String, VoicePace>{};

  /// Her voice in [lang] with her lips, by the call's plan: her recorded
  /// lines and June through the player, the platform voice, or captions.
  /// The local port is counted as in use until the speaker is disposed,
  /// so a released engine is freed at the call's end, not mid-sentence.
  /// A call built while the trim rule dropped her is the other reload
  /// trigger (the first is [appResumed]): the load starts before the
  /// call, this call still plans without her — the next may hear local.
  MiraSpeaker speaker(String lang) {
    final r = _known[lang];
    final local = _juneNow?.$1;
    if (local == null && _june == null && !_inBackground && (r?.player ?? false)) {
      unawaited(_loadJune());
    }
    if (local != null) _localUsers[local] = (_localUsers[local] ?? 0) + 1;
    return MiraSpeaker(
      _core,
      lang: lang,
      plan: r?.plan,
      voice: voice(lang),
      player: r?.player ?? false ? (_player ??= speechDevice.player()) : null,
      local: local,
      onDispose: () => _speakerDone(local),
      pack: _packNow,
      pace: _paces.putIfAbsent(lang, VoicePace.new),
    );
  }

  /// A new call with Mira (the core's). Exact product-server speech waits
  /// for the reply's final trusted identity; device/platform speech keeps
  /// speaking sentence by sentence.
  CallMachine newCall(String lang) {
    final p = plan(lang);
    final exactServer =
        p != null &&
        p.voice != ownVoiceId &&
        p.sources.contains(SpeakSource.server) &&
        !p.sources.contains(SpeakSource.local);
    return _core.newVoiceCall(bufferReplies: exactServer);
  }

  /// The words of a reply as said aloud.
  String spoken(String markdown) => _core.voiceSpokenText(markdown);

  /// The reply being read aloud.
  String? reading;

  /// Reads one of her replies aloud; another one stops first.
  Future<void> read(String id, String markdown, String lang) async {
    final v = canRead(lang) ? voice(lang) : null;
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

  @override
  void dispose() {
    unawaited(_pressure.cancel());
    _juneEpoch++; // a load still in flight lands stale: disposed on arrival
    _releasePort(_juneNow);
    _juneNow = null;
    _june = null;
    super.dispose();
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
  void initState() {
    super.initState();
    speechDevice.earDownload.addListener(_downloading);
  }

  void _downloading() {
    final speech = widget.speech;
    if (speech.toldDownload || _ear == null || speechDevice.earDownload.value == null || !mounted) {
      return;
    }
    speech.toldDownload = true;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(context.t(WellnessVoice.preparing)), persist: false));
  }

  @override
  void dispose() {
    speechDevice.earDownload.removeListener(_downloading);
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
        case EarReady():
          break;
        case EarEnded():
          setState(() => _ear = null);
        case EarFailed(:final failure, :final detail):
          setState(() => _ear = null);
          if (failure == 'unavailable') widget.speech.earUnavailable();
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(context.t(dictationFailure(failure))),
              // What the device said, for the member to pass on: the
              // mic fails on devices we can't see (an iPhone's browser).
              action: detail == null
                  ? null
                  : SnackBarAction(
                      key: const ValueKey('mic-details'),
                      label: context.t(WellnessVoice.details),
                      onPressed: () => _showDetail(failure, detail),
                    ),
            ),
          );
      }
    });
  }

  Future<void> _showDetail(String failure, String detail) {
    final text = '$failure — $detail';
    return showAdaptiveDialog<void>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(WellnessVoice.detailsTitle)),
        content: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.t(WellnessVoice.detailsBody)),
              const SizedBox(height: WellnessSpace.md),
              CopyableText(
                text,
                textKey: const ValueKey('mic-detail-text'),
                style: const TextStyle(fontFamily: 'monospace', fontSize: WellnessTypeScale.label),
              ),
            ],
          ),
        ),
        actions: [
          adaptiveAction(
            c,
            key: const ValueKey('mic-detail-copy'),
            primary: true,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              Navigator.pop(c);
            },
            child: Text(c.t(WellnessProviderNote.copy)),
          ),
          adaptiveAction(
            c,
            onPressed: () => Navigator.pop(c),
            child: Text(c.t(WellnessCommon.close)),
          ),
        ],
      ),
    );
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
      return ValueListenableBuilder<double?>(
        valueListenable: speechDevice.earDownload,
        builder: (context, download, _) {
          final button = IconButton(
            key: ValueKey(widget.id),
            tooltip: context.t(
              download != null
                  ? WellnessVoice.preparing
                  : (on ? WellnessVoice.stop : WellnessVoice.mic),
            ),
            isSelected: on,
            onPressed: widget.enabled || on ? () => _toggle(lang) : null,
            icon: Icon(on ? LucideIcons.square : LucideIcons.mic, color: on ? t.clay : null),
          );
          if (download == null) return button;
          // The model's one-time download, around the mic.
          return Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.square(
                dimension: 40,
                child: CircularProgressIndicator.adaptive(
                  key: ValueKey('${widget.id}-download'),
                  value: download,
                  strokeWidth: 2,
                ),
              ),
              button,
            ],
          );
        },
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

/// One voice call: the core's machine, the ear, her voice (with her lips)
/// and Mira's conversation, joined. The machine decides; this does what it
/// says. The same call shows as the strip or as the video call.
class CallController extends ChangeNotifier {
  CallController({
    required this.machine,
    required this.mira,
    required this.ear,
    required this.speaker,
    required this.lang,
    this.onEarUnavailable,
  }) : view = machine.view();

  /// Told when listening could not start at all ([Speech.earUnavailable]).
  final VoidCallback? onEarUnavailable;

  final CallMachine machine;
  final MiraConversation mira;
  final Ear ear;

  /// Says each of her sentences where the core says (her recording, June,
  /// the platform voice or captions), and moves her lips with it.
  final MiraSpeaker speaker;
  final String lang;

  /// What the strip shows.
  CallView view;

  bool get ended => view.state == 'ended';

  /// Her greeting is being said (a video call opens with it); the call
  /// listens once it ends, or at the member's tap (the core's rule).
  bool get greeting => view.state == 'greeting';

  /// She is speaking: her greeting, or her turn.
  bool get speaking => greeting || view.state == 'speaking';

  /// The microphone is open for this phrase: until then (a permission
  /// prompt, the recognizer starting) the strip does not say it listens.
  bool micReady = false;

  List<CallAction> _ready() {
    micReady = true;
    return const [];
  }

  List<CallAction> _heard(int session, String text, bool isFinal) {
    micReady = true;
    return machine.heard(session, text, isFinal: isFinal);
  }

  final _timers = <Timer>[];
  String _draft = '';
  String _replyText = '';
  String? _replyMessageId;

  bool get _exactServer =>
      speaker.plan.voice != ownVoiceId &&
      speaker.plan.sources.contains(SpeakSource.server) &&
      !speaker.plan.sources.contains(SpeakSource.local);

  /// Starts the call; with [greeting], she says it before she listens.
  void start({String? greeting}) {
    _draft = mira.draft.text;
    mira.draft.clear();
    _run(greeting == null ? machine.start() : machine.greet(greeting));
  }

  /// The call's one gesture; during her greeting it lets the member speak.
  void tap() => _run(machine.tap());

  void toggleMute() => _run(machine.toggleMute());

  void toggleQuiet() => _run(machine.toggleQuiet());

  void end() {
    if (ended) return;
    _run(machine.end());
    // The machine stops her turn; anything her voice still says stops too.
    speaker.stop();
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    mira.turnListener = null;
    if (mira.draft.text.isEmpty) mira.draft.text = _draft;
  }

  bool _disposed = false;

  /// The app has the floor: while [_paused], no mic opens and no
  /// sentence generates. The ear session the machine asked for is kept,
  /// so [resume] can re-open it.
  bool _paused = false;
  int? _earSession;

  /// The app went to the background (or lost its audio floor to a call):
  /// generation stops and the mic closes — nothing plays and nothing
  /// listens while the floor is gone. The call itself stays: a line
  /// mid-way ends unfinished, the way `stop()` ends it, and the machine
  /// moves on its own rule.
  void pause() {
    if (_disposed || ended || _paused) return;
    _paused = true;
    if (_earSession != null) unawaited(ear.cancel());
    speaker.stop();
  }

  /// Back in front: the mic the machine wanted open re-opens with its
  /// session. A sentence skipped or cut while paused is not returned
  /// to — it already ended unfinished.
  void resume() {
    if (!_paused || _disposed || ended) return;
    _paused = false;
    final session = _earSession;
    if (session != null) _openEar(session);
  }

  @override
  void dispose() {
    if (_disposed) return;
    end();
    _disposed = true;
    speaker.dispose();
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

  void _turnEvent(int turn, MiraEvent e) {
    switch (e.kind) {
      case MiraEventKind.delta:
        _replyText += e.text;
        _run(machine.replyDelta(turn, e.text, safety: e.safety));
      case MiraEventKind.restart:
        _replyText = '';
        _run(machine.replyRestart(turn));
      case MiraEventKind.replace:
        _replyText = e.text;
        _run(machine.replyReplace(turn, e.text, safety: e.safety));
      case MiraEventKind.busy:
        _run(machine.replyBusy(turn, e.tools));
      case MiraEventKind.done:
        _replyMessageId = e.messageId;
      case MiraEventKind.member:
        break;
    }
  }

  void _act(CallAction a) {
    switch (a.action) {
      case 'open_mic':
        final session = a.id;
        _earSession = session;
        if (_paused) return;
        _openEar(session);
      case 'stop_mic':
        _earSession = null;
        unawaited(ear.stop());
      case 'cancel_mic':
        _earSession = null;
        unawaited(ear.cancel());
      case 'arm_silence':
        _arm(a.ms, () => machine.silence(a.id));
      case 'send':
        final turn = a.id;
        // Mira is busy (a held turn retrying): the words can't go now, so
        // the call hears the turn failed instead of waiting on "thinking"
        // until its deadline, and the composer keeps the member's draft.
        if (!mira.canSendNow) {
          scheduleMicrotask(() => _run(machine.replyDone(turn, ok: false)));
          return;
        }
        _replyText = '';
        _replyMessageId = null;
        mira.turnListener = MiraTurnListener(
          event: (e) => _turnEvent(turn, e),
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
        if (_paused) {
          // The app has no floor: the line ends unfinished without ever
          // starting — the same end `stop()` gives one — and the machine
          // moves on its own rule.
          _run(machine.speechEnded(turn, finished: false));
          return;
        }
        speaker.say(
          a.text,
          // A sentence of a safety reply (the server's mark, the core's
          // rule): never in a generated voice.
          safety: a.safety,
          serverText: _exactServer ? _replyText : null,
          trustedTextId: _exactServer ? _replyMessageId : null,
          onStart: () => _run(machine.speechStarted(turn)),
          onEnd: (finished) => _run(machine.speechEnded(turn, finished: finished)),
        );
      case 'stop_speaking':
        speaker.stop();
      case 'keep_awake':
        unawaited(speechDevice.keepAwake(a.on_));
    }
  }

  /// Opens the ear for [session] — the machine's open-mic action, and
  /// again on [resume] for a session it still wants.
  void _openEar(int session) {
    micReady = false;
    unawaited(
      ear.open(
        lang,
        (e) => _run(switch (e) {
          EarReady() => _ready(),
          Heard(:final text, :final isFinal) => _heard(session, text, isFinal),
          EarEnded() => _earGone(session),
          EarFailed(:final failure) => _earGone(session, failure),
        }),
      ),
    );
  }

  /// The ear closed for [session], cleanly or failing: the machine
  /// hears it, and the session is gone either way.
  List<CallAction> _earGone(int session, [String? failure]) {
    if (_earSession == session) _earSession = null;
    if (failure == 'unavailable') onEarUnavailable?.call();
    return failure == null ? machine.earEnded(session) : machine.earFailed(session, failure);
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

/// What the call is doing, in a line (the strip's and the video call's).
Msg? callLine(CallController call) {
  final v = call.view;
  if (v.muted) return WellnessVoice.muted;
  final speaking = call.speaker.silent ? WellnessVoice.speakingCaptions : WellnessVoice.speaking;
  return switch (v.state) {
    'greeting' => speaking,
    'listening' when !call.micReady => WellnessVoice.micOpening,
    'listening' when v.quiet => WellnessVoice.recording,
    'listening' => v.heard.isEmpty ? WellnessVoice.listening : WellnessVoice.hearing,
    'thinking' => v.busy.isEmpty ? WellnessVoice.thinking : miraBusyLabel(v.busy),
    'speaking' => speaking,
    'quiet' => v.quiet ? WellnessVoice.pttHint : WellnessVoice.talk,
    _ => null,
  };
}

/// The member's controls in a call: mute, open mic or tap-to-talk, and end.
/// Keys start with [id] (`call-mute`, `call-mode`, `call-end`).
class CallControls extends StatelessWidget {
  const CallControls({
    super.key,
    required this.call,
    required this.onEnd,
    this.id = 'call',
    this.extra = const [],
  });
  final CallController call;
  final VoidCallback onEnd;
  final String id;

  /// More controls, after the mode.
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final v = call.view;
    return Wrap(
      spacing: WellnessSpace.sm,
      runSpacing: WellnessSpace.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton.filledTonal(
          key: ValueKey('$id-mute'),
          tooltip: context.t(v.muted ? WellnessVoice.unmute : WellnessVoice.mute),
          isSelected: v.muted,
          onPressed: () {
            Feel.selection();
            call.toggleMute();
          },
          icon: Icon(v.muted ? LucideIcons.micOff : LucideIcons.mic),
        ),
        OutlinedButton(
          key: ValueKey('$id-mode'),
          onPressed: () {
            Feel.selection();
            call.toggleQuiet();
          },
          child: Text(context.t(v.quiet ? WellnessVoice.ptt : WellnessVoice.openMic)),
        ),
        ...extra,
        // The label in text colour (clay on claySoft is under 4.5:1 in the
        // light theme); the icon keeps clay, which holds the 3:1 an icon needs.
        FilledButton.icon(
          key: ValueKey('$id-end'),
          style: FilledButton.styleFrom(backgroundColor: t.claySoft, foregroundColor: t.text1),
          onPressed: () {
            Feel.commit();
            onEnd();
          },
          icon: Icon(LucideIcons.phoneOff, size: 18, color: t.clay),
          label: Text(context.t(WellnessVoice.callEnd)),
        ),
      ],
    );
  }
}

/// The call, in place of the composer while it lasts: her face, what is
/// happening, what she heard, the member's controls and the 9-8-8 notice.
/// Tapping it is the call's one gesture: talk, send, interrupt, or try
/// again. [onVideo] shows the same call as the video call.
class CallStrip extends StatelessWidget {
  const CallStrip({super.key, required this.call, required this.onEnd, this.onVideo});
  final CallController call;
  final VoidCallback onEnd;
  final VoidCallback? onVideo;

  /// Her face beside the strip's title.
  static const faceSize = Size(64, 72);

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        final v = call.view;
        final note = callNote(v.note);
        final line = callLine(call);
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(WellnessRadii.control),
                          child: SizedBox.fromSize(
                            size: faceSize,
                            child: CallFigure(
                              key: const ValueKey('call-face'),
                              call: call,
                              view: MiraView.close,
                            ),
                          ),
                        ),
                        const SizedBox(width: WellnessSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    call.speaking
                                        ? (call.speaker.silent
                                              ? LucideIcons.captions
                                              : LucideIcons.audioLines)
                                        : LucideIcons.mic,
                                    size: 18,
                                    color: t.signal,
                                  ),
                                  const SizedBox(width: WellnessSpace.sm),
                                  Expanded(
                                    child: Text(
                                      context.t(
                                        call.speaker.silent
                                            ? WellnessVoice.callCaptions
                                            : WellnessVoice.callTitle,
                                      ),
                                      style: Theme.of(context).textTheme.titleMedium,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: WellnessSpace.xs),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  context.t(
                                    note ??
                                        line ??
                                        (call.speaker.silent
                                            ? WellnessVoice.callCaptions
                                            : WellnessVoice.callTitle),
                                  ),
                                  key: const ValueKey('call-line'),
                                  style: TextStyle(
                                    color: note == null ? t.text2 : t.clay,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                              if (note != null)
                                Text(
                                  context.t(WellnessVoice.retry),
                                  style: TextStyle(
                                    color: t.text3,
                                    fontSize: WellnessTypeScale.label,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (v.heard.isNotEmpty && !call.speaking) ...[
                      const SizedBox(height: WellnessSpace.sm),
                      Text(
                        v.heard,
                        key: const ValueKey('call-heard'),
                        style: TextStyle(color: t.text1, fontStyle: FontStyle.italic, height: 1.5),
                      ),
                    ],
                    const SizedBox(height: WellnessSpace.md),
                    CallControls(
                      call: call,
                      onEnd: onEnd,
                      extra: [
                        if (onVideo case final open?)
                          IconButton(
                            key: const ValueKey('call-video'),
                            tooltip: context.t(WellnessVoice.videoShow),
                            onPressed: () {
                              Feel.selection();
                              open();
                            },
                            icon: const Icon(LucideIcons.video),
                          ),
                      ],
                    ),
                    const SizedBox(height: WellnessSpace.sm),
                    // The notice stays wherever she appears.
                    Text988(
                      context.t(WellnessCommon.miraDisclaimer),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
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
