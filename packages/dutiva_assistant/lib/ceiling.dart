// The organization's ceiling (ADR-0034), drawn the same in every app: an
// admin lowers a kind for everyone here, while each person's own choice
// still holds. The rule and the write are the core's; this only asks it.

import 'package:dutiva_bridge/dutiva_bridge.dart' show AgentCap;
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'dutiva_assistant.dart';

/// The kinds an admin may lower for everyone in the organization. [save]
/// replaces the ceiling and answers what the core kept.
class AgentCeilingEditor extends StatefulWidget {
  const AgentCeilingEditor({
    super.key,
    required this.host,
    required this.look,
    required this.kinds,
    required this.title,
    required this.note,
    required this.each,
    required this.save,
  });

  final AssistantHost host;
  final AssistantLook look;
  final List<String> kinds;
  final Msg title;
  final Msg note;
  final Msg each;
  final Future<List<AgentCap>> Function(List<AgentCap>) save;

  @override
  State<AgentCeilingEditor> createState() => _AgentCeilingEditorState();
}

class _AgentCeilingEditorState extends State<AgentCeilingEditor> {
  Map<String, String> _caps = const {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _caps = _read();
  }

  @override
  void didUpdateWidget(AgentCeilingEditor old) {
    super.didUpdateWidget(old);
    // The host can be refreshed outside this editor (another admin, or the
    // app's settings reload); while idle its values are the source of truth.
    if (!_busy) _caps = _read();
  }

  Map<String, String> _read() => {
    for (final c in widget.host.agent?.orgCaps ?? const <AgentCap>[]) c.kind: c.level,
  };

  Future<void> _change(String kind, String? level) async {
    if (level == null || _busy) return;
    final before = _caps;
    final next = {
      for (final e in _caps.entries)
        if (e.key != kind) e.key: e.value,
      if (level != 'each') kind: level,
    };
    setState(() {
      _caps = next;
      _busy = true;
    });
    try {
      final kept = await widget.save([
        for (final MapEntry(:key, :value) in next.entries) AgentCap(kind: key, level: value),
      ]);
      if (mounted) {
        setState(() => _caps = {for (final c in kept) c.kind: c.level});
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _caps = before);
        final t = context.t(widget.look.failure(e));
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(t)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text2 =
        Theme.of(context).extension<DutivaTokens>()?.text2 ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      key: const ValueKey('org-agent'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.t(widget.title), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: Space.xs),
        Text(context.t(widget.note), style: TextStyle(color: text2)),
        const SizedBox(height: Space.sm),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: Space.sm),
        for (final kind in widget.kinds)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: KeyedSubtree(
              key: ValueKey('org-cap-state-$kind-${_caps[kind] ?? 'each'}'),
              child: DropdownButtonFormField<String>(
                key: ValueKey('org-cap-$kind'),
                initialValue: _caps[kind] ?? 'each',
                isExpanded: true,
                decoration: InputDecoration(labelText: context.t(AgentText.kinds[kind]!)),
                items: [
                  DropdownMenuItem(value: 'each', child: Text(context.t(widget.each))),
                  for (final level in const ['suggest', 'prepare', 'off'])
                    DropdownMenuItem(value: level, child: Text(context.t(AgentText.caps[level]!))),
                ],
                onChanged: _busy ? null : (v) => _change(kind, v),
              ),
            ),
          ),
      ],
    );
  }
}
