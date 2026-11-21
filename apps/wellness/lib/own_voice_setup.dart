// Mira's voice and ears on the member's own provider (ADR-0014), from
// "Mira & your data": a preset fills the usual address and models, the
// member's key is typed once and never shown again, and two switches (her
// voice, her ears) stay off until the member turns them on. The words say
// where speech goes before any switch can be turned on. The rules (the
// address, the key, which voice speaks) are the core's.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'mira_data_screen.dart' show QuietNote;
import 'vault.dart';

/// A provider the member may start from: its address and usual models.
class OwnVoicePreset {
  const OwnVoicePreset(this.label, this.url, this.tts, this.voice, this.stt);
  final Msg label;
  final String url;
  final String tts;
  final String voice;
  final String stt;
}

const ownVoicePresets = [
  OwnVoicePreset(
    WellnessOwnVoice.presetOpenRouter,
    'https://openrouter.ai/api/v1',
    'openai/gpt-4o-mini-tts',
    'alloy',
    'openai/gpt-4o-mini-transcribe',
  ),
  OwnVoicePreset(
    WellnessOwnVoice.presetOpenAi,
    'https://api.openai.com/v1',
    'gpt-4o-mini-tts',
    'alloy',
    'gpt-4o-mini-transcribe',
  ),
  // Kokoro-FastAPI's usual address; it speaks, it doesn't listen.
  OwnVoicePreset(
    WellnessOwnVoice.presetComputer,
    'http://localhost:8880/v1',
    'kokoro',
    'af_heart',
    '',
  ),
];

/// The sentence for a refusal of the member's provider settings.
Msg? ownVoiceFailure(Failure f) => switch (f.code) {
  'bad_address' || 'not_private' => WellnessOwnVoice.errAddress,
  'no_model' => WellnessOwnVoice.errModel,
  'own_voice_key' => WellnessOwnVoice.errKey,
  'own_voice_limit' => WellnessOwnVoice.errLimit,
  _ => f.kind == FailureKind.invalidMessage ? WellnessOwnVoice.errModel : null,
};

class OwnVoiceScreen extends StatefulWidget {
  const OwnVoiceScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<OwnVoiceScreen> createState() => _OwnVoiceScreenState();
}

class _OwnVoiceScreenState extends State<OwnVoiceScreen> {
  final _url = TextEditingController();
  final _key = TextEditingController();
  final _tts = TextEditingController();
  final _voice = TextEditingController();
  final _stt = TextEditingController();
  OwnVoice? _kept;
  Msg? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final c in [_url, _key, _tts, _voice, _stt]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final kept = await widget.vault.core.ownVoice();
      if (!mounted) return;
      setState(() => _kept = kept);
      if (kept != null) {
        _url.text = kept.url;
        _tts.text = kept.ttsModel;
        _voice.text = kept.voice;
        _stt.text = kept.sttModel;
      } else if (_url.text.isEmpty) {
        _fill(ownVoicePresets.first);
      }
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    }
  }

  void _fill(OwnVoicePreset p) {
    Feel.selection();
    setState(() {
      _url.text = p.url;
      _tts.text = p.tts;
      _voice.text = p.voice;
      _stt.text = p.stt;
      _error = null;
    });
  }

  Future<void> _act(Future<void> Function() action, {Msg? done}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (done != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t(done))));
      }
    } on Failure catch (f) {
      final m = ownVoiceFailure(f);
      if (!mounted) return;
      if (m != null) {
        setState(() => _error = m);
      } else {
        showFailure(context, f);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  Future<void> _save() => _act(() async {
    final key = _key.text.trim();
    await widget.vault.core.setOwnVoice(
      _url.text,
      // Empty keeps the kept key; a key is never shown again.
      key: key.isEmpty ? null : key,
      ttsModel: _tts.text,
      voice: _voice.text,
      sttModel: _stt.text,
    );
    _key.clear();
    Feel.commit();
  }, done: WellnessOwnVoice.saved);

  Future<void> _use({required bool speak, required bool listen}) => _act(() async {
    await widget.vault.core.setOwnVoiceUse(speak: speak, listen: listen);
    Feel.selection();
    // The call's plan is the core's: ask it again with the new voice.
    widget.vault.speech.refresh();
  });

  Future<void> _forget() async {
    final ok = await confirm(
      context,
      title: context.t(WellnessOwnVoice.forgetTitle),
      body: context.t(WellnessOwnVoice.forgetBody),
      confirmLabel: context.t(WellnessOwnVoice.forget),
      cancelLabel: context.t(WellnessCommon.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _act(() async {
      await widget.vault.core.clearOwnVoice();
      Feel.warning();
      widget.vault.speech.refresh();
      _url.clear();
      _fill(ownVoicePresets.first);
    }, done: WellnessOwnVoice.forgotten);
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final kept = _kept;
    Widget field(
      TextEditingController c,
      Msg label, {
      Key? key,
      Msg? help,
      bool secret = false,
      TextInputType? type,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.md),
      child: TextField(
        key: key,
        controller: c,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: !secret,
        keyboardType: type,
        decoration: InputDecoration(
          labelText: context.t(label),
          helperText: help == null ? null : context.t(help),
          helperMaxLines: 3,
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessOwnVoice.title))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
            child: ListView(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              children: [
                Text(
                  context.t(WellnessOwnVoice.intro),
                  style: TextStyle(color: t.text2, height: 1.6),
                ),
                const SizedBox(height: WellnessSpace.lg),
                Wrap(
                  spacing: WellnessSpace.sm,
                  runSpacing: WellnessSpace.sm,
                  children: [
                    for (final (i, p) in ownVoicePresets.indexed)
                      ChoiceChip(
                        key: ValueKey('own-voice-preset-$i'),
                        label: Text(context.t(p.label)),
                        selected: _url.text == p.url,
                        onSelected: _busy ? null : (_) => _fill(p),
                      ),
                  ],
                ),
                const SizedBox(height: WellnessSpace.lg),
                field(
                  _url,
                  WellnessOwnVoice.address,
                  key: const ValueKey('own-voice-url'),
                  type: TextInputType.url,
                ),
                field(
                  _key,
                  WellnessOwnVoice.key,
                  key: const ValueKey('own-voice-key'),
                  secret: true,
                  help: kept?.hasKey == true ? WellnessOwnVoice.keyKept : WellnessOwnVoice.keyHint,
                ),
                field(_tts, WellnessOwnVoice.speakModel, key: const ValueKey('own-voice-tts')),
                field(_voice, WellnessOwnVoice.voiceName, key: const ValueKey('own-voice-voice')),
                field(
                  _stt,
                  WellnessOwnVoice.listenModel,
                  key: const ValueKey('own-voice-stt'),
                  help: WellnessOwnVoice.listenModelHint,
                ),
                if (_error case final e?) ...[
                  Text(
                    context.t(e),
                    key: const ValueKey('own-voice-error'),
                    style: TextStyle(color: t.danger),
                  ),
                  const SizedBox(height: WellnessSpace.md),
                ],
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    key: const ValueKey('own-voice-save'),
                    onPressed: _busy ? null : _save,
                    child: Text(context.t(WellnessOwnVoice.save)),
                  ),
                ),
                if (kept != null) ...[
                  const SizedBox(height: WellnessSpace.xl),
                  QuietNote(
                    key: const ValueKey('own-voice-where'),
                    icon: LucideIcons.info,
                    text: context.tf(WellnessOwnVoice.whereItGoes, {'host': kept.host}),
                  ),
                  const SizedBox(height: WellnessSpace.sm),
                  SwitchListTile.adaptive(
                    key: const ValueKey('own-voice-speak'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.t(WellnessOwnVoice.speakSwitch)),
                    value: kept.speak,
                    onChanged: _busy || kept.ttsModel.isEmpty
                        ? null
                        : (on) => _use(speak: on, listen: kept.listen),
                  ),
                  SwitchListTile.adaptive(
                    key: const ValueKey('own-voice-listen'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.t(WellnessOwnVoice.listenSwitch)),
                    value: kept.listen,
                    onChanged: _busy || kept.sttModel.isEmpty
                        ? null
                        : (on) => _use(speak: kept.speak, listen: on),
                  ),
                  const SizedBox(height: WellnessSpace.md),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const ValueKey('own-voice-forget'),
                      style: TextButton.styleFrom(foregroundColor: t.clay),
                      onPressed: _busy ? null : _forget,
                      icon: const Icon(LucideIcons.trash2, size: 16),
                      label: Text(context.t(WellnessOwnVoice.forget)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
