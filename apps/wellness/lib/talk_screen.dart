// Talk (ADR-0007; docs/specs/wellness-four-places.md): every conversation
// in one inbox. Mira pinned first, then requests and private notes; later,
// listeners. Before the member has a community name, Talk is Mira alone,
// with a line saying where notes come from.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'notes_screen.dart';
import 'strings.dart';
import 'vault.dart';

class TalkScreen extends StatefulWidget {
  const TalkScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends State<TalkScreen> {
  /// Whether the member has an active community face: notes need one.
  bool? _face;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    if (widget.vault.preview) return setState(() => _face = false);
    try {
      final me = await widget.vault.core.communityMe();
      if (mounted) setState(() => _face = me.handle != null && me.handleStatus == 'active');
    } on Failure {
      if (mounted) setState(() => _face = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final vault = widget.vault;
    final face = _face;
    final mira = Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: const ValueKey('talk-mira'),
        minTileHeight: 80,
        contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
        leading: CircleAvatar(
          backgroundColor: t.accentSoft,
          child: Icon(LucideIcons.sparkles, size: 18, color: t.accentStrong),
        ),
        title: Text(
          context.t(WellnessCommon.mira),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(context.t(S.talkMiraHint), style: TextStyle(color: t.text2)),
        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
        onTap: () => vault.mira.open(),
      ),
    );
    return NotesScreen(
      // A new face rebuilds the inbox below Mira.
      key: ValueKey('talk-$face'),
      core: vault.core,
      onMira: () => vault.mira.open(),
      title: S.placeTalk,
      inbox: face == true,
      lead: [
        mira,
        const SizedBox(height: WellnessSpace.lg),
        if (face == false && !vault.preview)
          Text(
            context.t(S.talkNoHandle),
            key: const ValueKey('talk-no-handle'),
            style: TextStyle(color: t.text2, height: 1.5),
          ),
      ],
    );
  }
}
