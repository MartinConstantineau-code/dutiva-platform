// The day's check-in on Today, as the web's TodayEntryCard has it: how the
// member is arriving (mood and energy as words, never numbers), one
// reflective prompt, and a note Mira may read. Every piece is skippable;
// Save needs only one. The card stays editable all day: saving again
// updates the day. The core holds the rules (one per day, the scales, what
// counts as something said); the card collects and shows.
//
// "Tell Mira instead" opens Mira with the web's starting line. Once the
// field guide's day modes have a line, the card asks what kind of day it is
// (unset by default; the member picks, nothing infers it) and shows their
// own notes for the mode. The mode is saved the moment it is picked, on its
// own, as the web's setDayMode does.
//
// After a heavy day the thanks offers "Take a slow minute": the breathing
// pause. A member with a community handle may also share the note to the
// public square: off every time, never remembered, the server deciding it
// like any post (a crisis hold is met with the support card).
//
// "Not sure yet" sits under the mood words, apart from the scale: an
// explicit choice that leaves the mood null. Sensory load is words along
// a slider, never numbers; the pick is saved with the check-in (S2b) and
// the vault fills it back, so it never enables Save on its own.
//
// After a save, Mira's reflection on the check-in just saved appears
// beside the acknowledgment (S2c): one short line in her own words,
// from `mira-chat` with the saved check-in as context — words, never
// numbers, never a score. It loads after the save and never holds it up;
// a failure leaves the save standing and the reflection absent. A note
// that trips the device's crisis rule is never sent: no reflection is
// requested, and the support card answers instead. The reflection can
// be talked over with Mira (S4): "Discuss with Mira" opens her
// conversation in Talk with her own words quoted above the composer.
//
// Who may read the check-in is the member's per-entry choice (S2d),
// the same two states as a journal page or a record item: "Just me"
// or "Mira may read". "Just me" means the note goes nowhere — no
// reflection is requested, the square share is not offered, and the
// choice syncs so the server can keep the check-in out of Mira's
// contexts. "Mira may read" keeps the behaviour above. Listeners and
// circles do not exist yet, so they show as unavailable, never promised.

import 'dart:async';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'strings.dart' show S;
import 'community_screen.dart';
import 'mira.dart';
import 'pause_screen.dart';
import 'sections.dart';
import 'settings.dart';
import 'sync_state_line.dart';
import 'vault.dart';
import 'visibility.dart';
import 'voice.dart';

enum _Ack { none, saved, failed }

class CheckinCard extends StatefulWidget {
  const CheckinCard({super.key, required this.vault, required this.now, this.framed = true});
  final Vault vault;

  /// Whether the card draws its own frame. A private moment's shell already
  /// frames it in the feed; a second frame there only crowds a phone.
  final bool framed;

  /// The clock: the day's prompt turns over at local midnight.
  final DateTime Function() now;

  @override
  State<CheckinCard> createState() => _CheckinCardState();
}

class _CheckinCardState extends State<CheckinCard> with AutomaticKeepAliveClientMixin {
  // Kept while Home scrolls it away: the picks and the note being
  // written are the member's until they save or leave.
  @override
  bool get wantKeepAlive => true;

  int? _mood;
  int? _energy;

  /// Sensory load, 1 to 5, saved with the check-in; the vault fills it
  /// back, so the card shows what the member saved.
  int? _sensory;

  /// Who may read this check-in (S2d): true is "Mira may read", false
  /// is "Just me". Saved with the check-in; the vault fills it back,
  /// so the card shows what the member picked. True is the default, as
  /// the note was disclosed Mira-readable before the choice existed.
  bool _miraReads = true;

  /// The member said "Not sure yet" about the mood: an explicit choice
  /// that leaves the mood null, not a sixth word on the scale.
  bool _moodUncertain = false;

  final _note = TextEditingController();

  /// The day the prompt was picked for, and how many times "Another
  /// question" turned it since: a new day starts again from its own.
  String? _promptDay;
  int _promptTurns = 0;

  /// The day's prompt, turning over at local midnight.
  int get _prompt {
    final now = widget.now();
    final day = '${now.year}-${now.month}-${now.day}';
    if (day != _promptDay) {
      _promptDay = day;
      _promptTurns = 0;
    }
    final n = WellnessToday.prompts.length;
    return (dailyIndex(n, now) + _promptTurns) % n;
  }

  bool _saving = false;
  _Ack _ack = _Ack.none;
  int? _savedMood;

  /// Mira's reflection on the check-in just saved (S2c): her words, in
  /// her voice, about what the member chose to share. It lives only
  /// until the next edit or a new day — the next save asks again — and
  /// is never stored, posted or remembered anywhere.
  String? _reflection;

  /// Requests for a reflection, in order: a newer save or an edit wins,
  /// and an older answer arriving late is dropped.
  int _reflectionSeq = 0;

  /// The member changed something since the card last showed the vault's.
  bool _edited = false;

  /// The vault's check-in the card last showed.
  Checkin? _shown;

  /// The member's active community handle, if any: sharing is offered then.
  String? _handle;

  /// Share this note to the public square (off each time, never kept).
  bool _share = false;
  bool _shareRow = false;

  /// What the server said about the shared copy.
  Msg? _shareSaid;
  bool _shareCrisis = false;

  @override
  void initState() {
    super.initState();
    _fill(widget.vault.today);
    widget.vault.addListener(_vaultChanged);
    _note.addListener(_noteChanged);
    _loadHandle();
  }

  Future<void> _loadHandle() async {
    final vault = widget.vault;
    if (vault.preview || !vault.signedIn) return;
    try {
      final me = await vault.core.communityMe();
      final ok = me.handleStatus == 'active' && !me.suspended && me.mutedUntil == null;
      if (mounted) setState(() => _handle = ok ? me.handle : null);
    } on Failure {
      // No community today: the card simply offers no sharing.
    }
  }

  Future<void> _shareToRow(String mood, String? line, String lang) async {
    Msg said;
    var crisis = wordsInCrisis(widget.vault.core, [mood, line ?? ''].join('\n'));
    if (crisis && mounted) setState(() => _shareCrisis = true);
    try {
      final o = await widget.vault.core.shareCheckin(mood, line, lang);
      crisis = crisis || o.crisis;
      final reason = o.reason?.trim() ?? '';
      said = switch (o.status) {
        'published' => WellnessCommunity.sharePublished,
        'rejected' when reason.isEmpty => S.shareRejectedPlain,
        'rejected' => Msg(
          WellnessCommunity.shareRejected.en.replaceAll('{reason}', reason),
          WellnessCommunity.shareRejected.fr.replaceAll('{reason}', reason),
        ),
        _ => WellnessCommunity.shareHeld,
      };
    } on Failure {
      said = WellnessCommunity.shareError;
    }
    if (mounted) {
      setState(() {
        _shareSaid = crisis && !identical(said, WellnessCommunity.shareError) ? null : said;
        _shareCrisis = crisis;
      });
    }
  }

  Future<void> _shareNote(String note) async {
    Msg said;
    // The core's check on the device first (ADR-0007, decision 5): the card
    // shows at once, whatever the network says.
    var crisis = wordsInCrisis(widget.vault.core, note);
    if (crisis && mounted) setState(() => _shareCrisis = true);
    try {
      final o = await widget.vault.core.shareToSquare(note);
      crisis = crisis || o.crisis;
      final reason = o.reason?.trim() ?? '';
      said = switch (o.status) {
        'published' => WellnessCommunity.sharePublished,
        // No reason given: the sentence ends there, with no dangling dash.
        'rejected' when reason.isEmpty => S.shareRejectedPlain,
        'rejected' => Msg(
          WellnessCommunity.shareRejected.en.replaceAll('{reason}', reason),
          WellnessCommunity.shareRejected.fr.replaceAll('{reason}', reason),
        ),
        _ => WellnessCommunity.shareHeld,
      };
    } on Failure {
      said = WellnessCommunity.shareError;
    }
    if (mounted) {
      setState(() {
        // A failed share says so, beside the card if there is one.
        _shareSaid = crisis && !identical(said, WellnessCommunity.shareError) ? null : said;
        _shareCrisis = crisis;
      });
    }
  }

  @override
  void dispose() {
    widget.vault.removeListener(_vaultChanged);
    _note.dispose();
    super.dispose();
  }

  /// The calendar day the card's "Not sure yet" choice belongs to: a new
  /// day starts it fresh.
  String? _shownDay;

  void _fill(Checkin? c) {
    // A new day starts the card fresh; the same day keeps the
    // "Not sure yet" choice, which the vault holds no record of — a save
    // must not silently drop it. The sensory pick comes from the vault,
    // which holds it since S2b.
    final day = widget.vault.todayKey;
    final newDay = _shownDay != null && _shownDay != day;
    _shownDay = day;
    _shown = c;
    _mood = c?.mood;
    _energy = c?.energy;
    _sensory = c?.sensoryLoad;
    _miraReads = c?.miraReads ?? true;
    _note.text = c?.note ?? '';
    if (newDay) {
      _moodUncertain = false;
      // A new day's card has no reflection yet: the next save asks.
      _reflection = null;
      _reflectionSeq++;
    } else if (_mood != null) {
      _moodUncertain = false;
    }
    _edited = false;
  }

  /// A sync may bring the day from another device; it replaces what the
  /// card shows only while the member has not started changing it.
  void _vaultChanged() {
    final next = widget.vault.today;
    if (_edited || next == _shown || !mounted) return;
    setState(() => _fill(next));
  }

  void _noteChanged() {
    if (_note.text == (_shown?.note ?? '')) {
      setState(() {}); // Save's state follows the text.
      return;
    }
    _changed();
  }

  /// Any edit takes the last acknowledgment away, as on the web — and
  /// the reflection with it, which was about the words just saved.
  void _changed() => setState(() {
    _edited = true;
    _ack = _Ack.none;
    _shareSaid = null;
    _reflection = null;
    _reflectionSeq++;
  });

  bool get _hasContent => _mood != null || _energy != null || _note.text.trim().isNotEmpty;

  Future<void> _save() async {
    setState(() => _saving = true);
    final mood = _mood;
    final energy = _energy;
    final sensory = _sensory;
    final miraReads = _miraReads;
    final note = _note.text;
    final lang = Localizations.localeOf(context).languageCode;
    final share = _share && note.trim().isNotEmpty ? note : null;
    final rowMood = mood == null
        ? context.t(WellnessToday.moodNotSure)
        : context.t(WellnessToday.moodWords[(mood - 1).clamp(0, 4)]);
    // The device's crisis rule runs before any text leaves it (ADR-0007,
    // decision 5): a note that trips it gets the support card, never a
    // model reflection — and the reflection is never requested.
    final crisis = wordsInCrisis(widget.vault.core, note);
    try {
      await widget.vault.saveCheckin(
        mood: mood,
        energy: energy,
        note: note,
        sensoryLoad: sensory,
        miraReads: miraReads,
      );
      Feel.commit();
      // Never remembered: the next save starts unshared.
      _share = false;
      // Saved: say so now, so a crisis card on the share shows at once,
      // before the network answers.
      if (mounted) {
        setState(() {
          _ack = _Ack.saved;
          _savedMood = mood;
          if (crisis) _shareCrisis = true;
        });
      }
      if (share != null) await _shareNote(share);
      final shareRow = _shareRow;
      _shareRow = false;
      if (shareRow && (mood != null || note.trim().isNotEmpty)) {
        await _shareToRow(rowMood, note.trim().isEmpty ? null : note.trim(), lang);
      }
      if (!mounted) return;
      setState(() {
        _fill(widget.vault.today);
        _ack = _Ack.saved;
        _savedMood = mood;
      });
      // Mira's reflection on the words just saved: it loads beside the
      // acknowledgment and never holds the save up. A "Just me"
      // check-in asks for none: requesting it would send the note to
      // Mira against the member's choice.
      if (!crisis && miraReads) {
        unawaited(
          _loadReflection(mood: mood, energy: energy, sensoryLoad: sensory, note: note, lang: lang),
        );
      }
    } on Failure {
      if (mounted) setState(() => _ack = _Ack.failed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Asks Mira for her reflection on the check-in just saved. A failure,
  /// an empty answer or a preview vault leaves the save standing and
  /// the reflection quietly absent — never an error state. A newer
  /// request wins; an older answer arriving late is dropped.
  Future<void> _loadReflection({
    required int? mood,
    required int? energy,
    required int? sensoryLoad,
    required String note,
    required String lang,
  }) async {
    if (widget.vault.preview || !widget.vault.signedIn) return;
    final seq = ++_reflectionSeq;
    final day = widget.vault.todayKey;
    String? text;
    try {
      text = await widget.vault.core.miraCheckinReflection(
        mood: mood,
        energy: energy,
        sensoryLoad: sensoryLoad,
        note: note,
        lang: lang,
      );
    } on Failure {
      return;
    }
    if (!mounted || seq != _reflectionSeq || day != widget.vault.todayKey) return;
    if (text == null || text.trim().isEmpty) return;
    setState(() => _reflection = text!.trim());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final refused = widget.vault.today?.refused != null;
    final label = _saving
        ? WellnessToday.saving
        : widget.vault.today == null
        ? WellnessToday.save
        : WellnessToday.update;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(context.t(S.checkinTitle), style: text.titleLarge)),
        const SizedBox(height: WellnessSpace.xs + 2),
        Text(
          context.t(WellnessToday.hint),
          style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.6),
        ),
        if (widget.vault.hasModes) ...[
          const SizedBox(height: WellnessSpace.xl),
          _DayMode(vault: widget.vault),
        ],
        const SizedBox(height: WellnessSpace.xl),
        _FeelingRow(
          label: WellnessToday.moodLabel,
          words: WellnessToday.moodWords,
          dots: true,
          value: _mood,
          onPick: (v) {
            setState(() {
              _mood = v;
              if (v != null) _moodUncertain = false;
            });
            _changed();
          },
          notSure: _moodUncertain,
          onNotSure: (on) {
            Feel.selection();
            setState(() {
              _moodUncertain = on;
              if (on) _mood = null;
            });
            _changed();
          },
        ),
        const SizedBox(height: WellnessSpace.lg + 4),
        _SensoryRow(
          label: WellnessToday.energyLabel,
          words: WellnessToday.energyWords,
          sliderKey: 'energy-slider',
          value: _energy,
          onPick: (v) {
            if (v != _energy) Feel.selection();
            setState(() => _energy = v);
            _changed();
          },
        ),
        const SizedBox(height: WellnessSpace.lg + 4),
        _SensoryRow(
          label: WellnessToday.sensoryLabel,
          words: WellnessToday.sensoryWords,
          sliderKey: 'sensory-slider',
          value: _sensory,
          onPick: (v) {
            if (v != _sensory) Feel.selection();
            setState(() => _sensory = v);
            _changed();
          },
        ),
        const SizedBox(height: WellnessSpace.xl),
        Divider(color: t.line.withValues(alpha: 0.5), height: 1),
        const SizedBox(height: WellnessSpace.xl),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                context.t(WellnessToday.prompts[_prompt]),
                style: text.titleMedium?.copyWith(height: 1.45),
              ),
            ),
            IconButton(
              tooltip: context.t(WellnessToday.anotherQuestion),
              onPressed: () {
                Feel.selection();
                setState(() => _promptTurns++);
              },
              icon: Icon(LucideIcons.refreshCw, size: 16, color: t.text3),
            ),
          ],
        ),
        const SizedBox(height: WellnessSpace.md),
        TextField(
          key: const ValueKey('checkin-note'),
          controller: _note,
          minLines: 3,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: context.t(WellnessToday.placeholder),
            suffixIcon: micFor(context, _note, id: 'checkin-mic'),
          ),
        ),
        const SizedBox(height: WellnessSpace.sm),
        Row(
          children: [
            Icon(_miraReads ? LucideIcons.sparkles : LucideIcons.lock, size: 12, color: t.text3),
            const SizedBox(width: WellnessSpace.xs + 2),
            Flexible(
              child: Text(
                context.t(_miraReads ? WellnessToday.miraHint : WellnessToday.visibilityJustMeNote),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
            ),
          ],
        ),
        const SizedBox(height: WellnessSpace.lg),
        VisibilityChoice(
          miraReads: _miraReads,
          keyPrefix: 'visibility',
          onChanged: (reads) {
            setState(() {
              _miraReads = reads;
              // "Just me" takes the note nowhere: a square share
              // picked earlier goes with it.
              if (!reads) {
                _share = false;
                _shareRow = false;
              }
            });
            _changed();
          },
        ),
        if (_handle case final h? when _miraReads)
          SwitchListTile.adaptive(
            key: const ValueKey('share-to-square'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(context.t(WellnessCommunity.shareToggle)),
            subtitle: Text(context.tf(WellnessCommunity.shareAs, {'handle': h})),
            value: _share && _note.text.trim().isNotEmpty,
            onChanged: _note.text.trim().isEmpty
                ? null
                : (on) {
                    Feel.selection();
                    setState(() => _share = on);
                  },
          ),
        if (_handle != null &&
            _miraReads &&
            (PrefsScope.maybeOf(context)?.shareCheckinsRow ?? false))
          SwitchListTile.adaptive(
            key: const ValueKey('share-to-row'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(context.t(S.shareCheckinsRow)),
            value: _shareRow,
            onChanged: (on) {
              Feel.selection();
              setState(() => _shareRow = on);
            },
          ),
        const SizedBox(height: WellnessSpace.lg),
        Wrap(
          spacing: WellnessSpace.lg,
          runSpacing: WellnessSpace.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton(
              onPressed: _hasContent && !_saving ? _save : null,
              child: Text(context.t(label)),
            ),
            if (!widget.vault.preview)
              TextButton.icon(
                onPressed: () => widget.vault.mira.open(context.t(WellnessMira.tellSeed)),
                icon: Icon(LucideIcons.sparkles, size: 14, color: t.signal),
                label: Text(context.t(WellnessMira.tellInstead)),
              ),
          ],
        ),
        if (_ack == _Ack.saved) ...[
          _Acknowledgment(mood: _savedMood),
          if (_reflection case final reflection?)
            _Reflection(
              text: reflection,
              onDiscuss: widget.vault.preview
                  ? null
                  : () => widget.vault.mira.open(
                      context.tf(WellnessMira.discussReflectionSeed, {
                        'quote': seedQuote(reflection),
                      }),
                    ),
              onDismiss: () => setState(() => _reflection = null),
            ),
          if (_shareSaid case final said?)
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.sm),
              child: Text(
                context.t(said),
                key: const ValueKey('share-said'),
                style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
              ),
            ),
          if (_shareCrisis)
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.md),
              child: SupportCard(
                onMira: () => widget.vault.mira.open(),
                onDismiss: () => setState(() => _shareCrisis = false),
              ),
            ),
          if ((_savedMood ?? 3) <= 2)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('slow-minute'),
                onPressed: () => openPause(context, widget.vault, practice: 'breathe'),
                icon: Icon(LucideIcons.wind, size: 14, color: t.signal),
                label: Text(context.t(WellnessArrival.slowMinute)),
              ),
            ),
        ] else if (_ack == _Ack.failed)
          Padding(
            padding: const EdgeInsets.only(top: WellnessSpace.md),
            child: Semantics(
              liveRegion: true,
              child: Text(
                context.t(WellnessToday.saveFailed),
                style: TextStyle(color: t.text2, height: 1.55),
              ),
            ),
          ),
        if (refused)
          Padding(
            padding: const EdgeInsets.only(top: WellnessSpace.md),
            child: SyncStateLine(
              stateKey: const ValueKey('checkin-content-sync'),
              pendingSync: false,
              syncError: widget.vault.today?.refused,
              pendingMessage: WellnessToday.syncPending,
              conflictMessage: WellnessToday.checkinSyncConflict,
              refusedMessage: WellnessToday.checkinSyncRefused,
            ),
          ),
      ],
    );
    if (!widget.framed) {
      return KeyedSubtree(
        key: const ValueKey('checkin'),
        child: Material(color: Colors.transparent, child: body),
      );
    }
    return Card(
      key: const ValueKey('checkin'),
      color: Color.alphaBlend(t.signalSoft.withValues(alpha: 0.5), t.panel),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(WellnessRadii.panel),
        side: BorderSide(color: t.signal.withValues(alpha: 0.35)),
      ),
      child: Padding(padding: const EdgeInsets.all(WellnessSpace.xl), child: body),
    );
  }
}

/// "What kind of day is it?": full, steady or low battery, and the
/// member's own notes for the one they pick. Tapping it again clears it.
class _DayMode extends StatelessWidget {
  const _DayMode({required this.vault});
  final Vault vault;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final mode = vault.today?.dayMode;
    final notes = mode == null ? const <GuideLine>[] : vault.modeLines(mode);
    return Semantics(
      label: context.t(WellnessGuide.modeLabel),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t(WellnessGuide.modeQuestion),
            style: TextStyle(
              color: t.text3,
              fontSize: WellnessTypeScale.label,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: WellnessSpace.sm + 2),
          Wrap(
            spacing: WellnessSpace.sm,
            runSpacing: WellnessSpace.sm,
            children: [
              for (final m in ['full', 'steady', 'low'])
                ChoiceChip(
                  label: Text(context.t(WellnessGuide.modes[m]!)),
                  selected: mode == m,
                  showCheckmark: false,
                  onSelected: (on) async {
                    Feel.selection();
                    try {
                      await vault.setDayMode(on ? m : null);
                    } on Failure catch (f) {
                      if (context.mounted) showFailure(context, f);
                    }
                  },
                ),
            ],
          ),
          if (vault.today?.modeRefused != null)
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.md),
              child: SyncStateLine(
                stateKey: const ValueKey('checkin-mode-sync'),
                pendingSync: false,
                syncError: vault.today?.modeRefused,
                pendingMessage: WellnessToday.syncPending,
                conflictMessage: WellnessToday.dayModeSyncConflict,
                refusedMessage: WellnessToday.dayModeSyncRefused,
              ),
            ),
          if (notes.isNotEmpty)
            Container(
              key: const ValueKey('mode-notes'),
              margin: const EdgeInsets.only(top: WellnessSpace.md),
              padding: const EdgeInsets.symmetric(
                horizontal: WellnessSpace.lg,
                vertical: WellnessSpace.md,
              ),
              decoration: BoxDecoration(
                color: t.signalSoft.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(WellnessRadii.panel),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.t(WellnessGuide.yourModes),
                    // text2: text3 falls under 4.5:1 on this tinted panel
                    // in dark.
                    style: TextStyle(
                      color: t.text2,
                      fontSize: WellnessTypeScale.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  CappedList(
                    count: notes.length,
                    cap: 3,
                    toggleKey: 'checkin-mode-notes-$mode-cap',
                    row: (i) => Padding(
                      padding: const EdgeInsets.only(top: WellnessSpace.xs),
                      child: Text(notes[i].body, style: TextStyle(color: t.text1, height: 1.5)),
                    ),
                    showAllLabel: () => cappedShowAll(context, notes.length),
                    showFewerLabel: context.t(S.showFewer),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One tile on a scale: still a choice chip, shaped as a tile.
Widget _tile(
  WellnessTokens t,
  double width, {
  Key? key,
  required Color? dot,
  required String text,
  required bool selected,
  required ValueChanged<bool> onSelected,
}) => ChoiceChip(
  key: key,
  padding: EdgeInsets.zero,
  labelPadding: EdgeInsets.zero,
  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
  showCheckmark: false,
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(WellnessRadii.control)),
  // text3, not borderStrong: on the check-in's tinted card borderStrong
  // falls under the 3:1 a control's edge needs in dark.
  side: BorderSide(color: selected ? t.signal : t.text3, width: selected ? 2 : 1),
  selected: selected,
  onSelected: onSelected,
  // At least the tile's height; taller when large text or a long French
  // word needs a second line, never cut.
  label: ConstrainedBox(
    constraints: BoxConstraints.tightFor(width: width - 4).copyWith(minHeight: 68),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (dot != null) ...[
          ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: dot,
                shape: BoxShape.circle,
                border: Border.all(color: t.text1.withValues(alpha: 0.15), width: 2),
              ),
              child: const SizedBox.square(dimension: 16),
            ),
          ),
          const SizedBox(height: WellnessSpace.xs + 2),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: WellnessSpace.xs,
            vertical: WellnessSpace.xs,
          ),
          child: Text(text, textAlign: TextAlign.center, style: const TextStyle(height: 1.2)),
        ),
      ],
    ),
  ),
);

/// Five words for one scale. Tapping the chosen word again clears it.
/// [below], when given, sits under the words on its own row — the "Not
/// sure yet" affordance, which is a choice about the scale, not a word
/// on it.
class _FeelingRow extends StatelessWidget {
  const _FeelingRow({
    required this.label,
    required this.words,
    required this.value,
    required this.onPick,
    this.notSure = false,
    this.onNotSure,
    this.dots = false,
  });

  /// "Not sure yet", the sixth tile under the mood words: an explicit
  /// choice that leaves the scale unset.
  final bool notSure;
  final ValueChanged<bool>? onNotSure;

  /// A dot beside each word, from clay at the heavy end to sage at the
  /// bright one (ADR-0010, proposed). The word still carries the meaning;
  /// the dot only helps the eye find it again.
  final bool dots;
  final Msg label;
  final List<Msg> words;
  final int? value;
  final void Function(int?) onPick;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t(label),
          style: TextStyle(
            color: t.text3,
            fontSize: WellnessTypeScale.label,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: WellnessSpace.sm + 2),
        // Three tiles to a row (ADR-0010): a dot and the word, the picked
        // one edged in sage; "Not sure yet" is the sixth.
        LayoutBuilder(
          builder: (context, box) {
            final tile = ((box.maxWidth - WellnessSpace.sm * 2) / 3).floorToDouble();
            return Wrap(
              spacing: WellnessSpace.sm,
              runSpacing: WellnessSpace.sm,
              children: [
                for (final (i, word) in words.indexed)
                  Semantics(
                    label: context.tf(WellnessToday.scaleAria, {
                      'label': context.t(label),
                      'value': '${i + 1}',
                    }),
                    excludeSemantics: false,
                    child: _tile(
                      t,
                      tile,
                      dot: dots ? [t.mood1, t.mood2, t.mood3, t.mood4, t.mood5][i] : null,
                      text: context.t(word),
                      selected: value == i + 1,
                      onSelected: (on) {
                        Feel.selection();
                        onPick(on ? i + 1 : null);
                      },
                    ),
                  ),
                if (onNotSure case final pick?)
                  _tile(
                    t,
                    tile,
                    key: const ValueKey('mood-not-sure'),
                    dot: dots ? t.moodUnsure : null,
                    text: context.t(WellnessToday.moodNotSure),
                    selected: notSure,
                    onSelected: pick,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Sensory load, as words along a slider, never numbers. The slider's
/// thumb rests in the middle until the member picks a word — by dragging
/// or by tapping a word — and the picked word shows beside the label.
/// The pick lives in the card's state only: nothing persists it yet
/// (S2b), so it is not part of what enables Save.
class _SensoryRow extends StatelessWidget {
  const _SensoryRow({
    required this.label,
    required this.words,
    required this.sliderKey,
    required this.value,
    required this.onPick,
  });
  final Msg label;
  final List<Msg> words;
  final String sliderKey;
  final int? value;
  final void Function(int) onPick;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final picked = value == null ? null : words[value! - 1];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              context.t(label),
              style: TextStyle(
                color: t.text3,
                fontSize: WellnessTypeScale.label,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (picked != null) ...[
              const SizedBox(width: WellnessSpace.sm),
              Flexible(
                child: Text(
                  context.t(picked),
                  style: TextStyle(
                    color: t.signal,
                    fontSize: WellnessTypeScale.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: t.signal,
            // text3: borderStrong falls under 3:1 on the tinted card in dark.
            inactiveTrackColor: t.text3,
            thumbColor: t.signal,
            overlayColor: t.signalSoft,
            trackHeight: 4,
          ),
          child: Slider.adaptive(
            key: ValueKey(sliderKey),
            value: (value ?? 3).toDouble(),
            min: 1,
            max: 5,
            divisions: 4,
            label: picked == null ? null : context.t(picked),
            semanticFormatterCallback: (v) => context.t(words[v.round() - 1]),
            onChanged: (v) => onPick(v.round()),
          ),
        ),
        Row(
          children: [
            for (final (i, word) in words.indexed)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: value == i + 1,
                  label: context.t(word),
                  child: InkWell(
                    onTap: () => onPick(i + 1),
                    // Each word is a full-size target.
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: wellnessMinTarget),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: WellnessSpace.xs,
                          horizontal: 2,
                        ),
                        // A word longer than its fifth of the row ("Beaucoup" on
                        // a phone) shrinks to fit rather than run into the next.
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              context.t(word),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              style: TextStyle(
                                color: value == i + 1 ? t.signal : t.text3,
                                fontSize: WellnessTypeScale.label,
                                fontWeight: value == i + 1 ? FontWeight.w600 : FontWeight.normal,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// The web's thanks after a save: softer after a heavy day, noticing after
/// a bright one.
class _Acknowledgment extends StatelessWidget {
  const _Acknowledgment({required this.mood});
  final int? mood;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final m = mood;
    final words = m != null && m <= 2
        ? WellnessToday.savedAckHeavy
        : m != null && m >= 4
        ? WellnessToday.savedAckBright
        : WellnessToday.savedAck;
    return Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.lg),
      child: Semantics(
        liveRegion: true,
        child: Container(
          key: const ValueKey('checkin-ack'),
          padding: const EdgeInsets.symmetric(
            horizontal: WellnessSpace.lg,
            vertical: WellnessSpace.md,
          ),
          decoration: BoxDecoration(
            color: t.signalSoft.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(WellnessRadii.panel),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(LucideIcons.heart, size: 15, color: t.signal),
              ),
              const SizedBox(width: WellnessSpace.sm + 2),
              Expanded(
                child: Text(context.t(words), style: TextStyle(color: t.text1, height: 1.6)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mira's reflection on the check-in just saved, beside the
/// acknowledgment: her words, in her voice, about what the member chose
/// to share — words, never numbers, never a score or judgement.
/// Dismissible; it never survives an edit or a new day, and it is never
/// stored, posted or remembered anywhere. "Discuss with Mira" opens her
/// conversation in Talk with the reflection quoted above the composer
/// (S4); the member reads it and chooses whether to send it.
class _Reflection extends StatelessWidget {
  const _Reflection({required this.text, required this.onDiscuss, required this.onDismiss});
  final String text;

  /// Null in the preview: there is no Mira there to talk to.
  final VoidCallback? onDiscuss;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.md),
      child: Semantics(
        liveRegion: true,
        child: Container(
          key: const ValueKey('checkin-reflection'),
          padding: const EdgeInsets.symmetric(
            horizontal: WellnessSpace.lg,
            vertical: WellnessSpace.md,
          ),
          decoration: BoxDecoration(
            color: t.signalSoft.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(WellnessRadii.panel),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(LucideIcons.sparkles, size: 15, color: t.signal),
              ),
              const SizedBox(width: WellnessSpace.sm + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t(WellnessToday.reflectionLabel),
                      style: TextStyle(
                        color: t.text3,
                        fontSize: WellnessTypeScale.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: WellnessSpace.xs),
                    Text(text, style: TextStyle(color: t.text1, height: 1.6)),
                    if (onDiscuss case final discuss?)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: const ValueKey('checkin-reflection-discuss'),
                          style: TextButton.styleFrom(
                            foregroundColor: t.text2,
                            textStyle: const TextStyle(
                              fontSize: WellnessTypeScale.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: discuss,
                          icon: const Icon(LucideIcons.messagesSquare, size: 14),
                          label: Text(context.t(WellnessMira.discuss)),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.t(WellnessCommon.close),
                onPressed: onDismiss,
                icon: Icon(LucideIcons.x, size: 16, color: t.text3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
