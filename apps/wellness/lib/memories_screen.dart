// What Mira knows: everything she keeps, in the member's hands. "Nothing
// hidden — forget any of it." Three parts, as the memory spec has them:
// what waits on the member (Mira's proposals, "Still true?"), what is
// kept, and teaching her something new.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'carry_screens.dart';
import 'failures.dart';
import 'sections.dart';
import 'strings.dart';
import 'vault.dart';

class MemoriesScreen extends StatelessWidget {
  const MemoriesScreen({super.key, required this.vault});
  final Vault vault;

  /// Runs a change; a failure becomes a sentence in a notice. True when
  /// the change went through.
  static Future<bool> act(BuildContext context, Future<void> Function() change) async {
    final messenger = ScaffoldMessenger.of(context);
    final say = context.t;
    try {
      await change();
      return true;
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(say(failureMessage(f)))));
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) {
        final t = WellnessTokens.of(context);
        final text = Theme.of(context).textTheme;
        final kept = vault.kept;
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: Text(context.t(WellnessMemoryText.whatMiraKnows))),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => showTeach(context, vault),
            icon: const Icon(LucideIcons.plus),
            label: Text(context.t(WellnessMemoryText.teach)),
          ),
          body: SafeArea(
            child: ReadingColumn(
              ListView(
                padding: const EdgeInsets.fromLTRB(
                  WellnessSpace.lg,
                  WellnessSpace.sm,
                  WellnessSpace.lg,
                  96,
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: WellnessSpace.sm),
                    child: Text(
                      context.t(WellnessMemoryText.whatMiraRemembersHint),
                      style: text.bodyLarge?.copyWith(color: t.text2),
                    ),
                  ),
                  if (vault.due.isNotEmpty) ...[
                    _Label(WellnessMemoryText.stillTrue),
                    CappedList(
                      count: vault.due.length,
                      cap: 3,
                      toggleKey: 'memory-due-cap',
                      row: (i) {
                        final m = vault.due[i];
                        return _Asking(
                          memory: m,
                          yes: WellnessMemoryText.yes,
                          no: S.notAnymore,
                          onYes: () => act(context, () => vault.answerReview(m.id, true)),
                          onNo: () => act(context, () => vault.answerReview(m.id, false)),
                        );
                      },
                      showAllLabel: () => cappedShowAll(context, vault.due.length),
                      showFewerLabel: context.t(S.showFewer),
                    ),
                  ],
                  if (vault.drafts.isNotEmpty) ...[
                    _Label(S.miraSuggested),
                    CappedList(
                      count: vault.drafts.length,
                      cap: 3,
                      toggleKey: 'memory-drafts-cap',
                      row: (i) {
                        final m = vault.drafts[i];
                        return _Asking(
                          memory: m,
                          yes: WellnessMemoryText.proposeRemember,
                          no: WellnessMemoryText.noThanks,
                          onYes: () => act(context, () => vault.confirm(m.id)),
                          onNo: () => act(context, () => vault.decline(m.id)),
                        );
                      },
                      showAllLabel: () => cappedShowAll(context, vault.drafts.length),
                      showFewerLabel: context.t(S.showFewer),
                    ),
                  ],
                  _Label(WellnessMemoryText.whatMiraRemembers),
                  if (kept.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(WellnessSpace.sm),
                      child: Text(
                        context.t(WellnessMemoryText.noneYet),
                        style: TextStyle(color: t.text3),
                      ),
                    )
                  else
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          CappedList(
                            count: kept.length,
                            cap: 3,
                            toggleKey: 'memory-kept-cap',
                            row: (i) => Column(
                              children: [
                                if (i > 0) Divider(height: 1, color: t.border),
                                _Kept(memory: kept[i], vault: vault),
                              ],
                            ),
                            showAllLabel: () => cappedShowAll(context, kept.length),
                            showFewerLabel: context.t(S.showFewer),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.msg);
  final Msg msg;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        WellnessSpace.sm,
        WellnessSpace.xl,
        WellnessSpace.sm,
        WellnessSpace.sm,
      ),
      child: Text(
        context.t(msg).toUpperCase(),
        style: TextStyle(
          color: t.text3,
          fontSize: WellnessTypeScale.label,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

/// A memory with a question on it: a proposal, or "Still true?".
class _Asking extends StatelessWidget {
  const _Asking({
    required this.memory,
    required this.yes,
    required this.no,
    required this.onYes,
    required this.onNo,
  });
  final Memory memory;
  final Msg yes;
  final Msg no;
  final VoidCallback onYes;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.md),
      child: Card(
        color: t.accentSoft,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(WellnessRadii.panel)),
        child: Padding(
          padding: const EdgeInsets.all(WellnessSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(memory.text, style: Theme.of(context).textTheme.bodyLarge),
              const SizedBox(height: WellnessSpace.md),
              Wrap(
                spacing: WellnessSpace.sm,
                runSpacing: WellnessSpace.sm,
                children: [
                  FilledButton(
                    onPressed: () {
                      Feel.commit();
                      onYes();
                    },
                    child: Text(context.t(yes)),
                  ),
                  OutlinedButton(onPressed: onNo, child: Text(context.t(no))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A kept memory: its words, who said it, where it lives, and Forget.
class _Kept extends StatelessWidget {
  const _Kept({required this.memory, required this.vault});
  final Memory memory;
  final Vault vault;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final notes = [
      context.t(
        memory.source == 'model_proposed'
            ? WellnessMemoryText.sourceMira
            : WellnessMemoryText.sourceMember,
      ),
      if (memory.deviceOnly) context.t(WellnessMemoryText.onThisDevice),
      if (!memory.deviceOnly && memory.syncState == 'pending')
        context.t(WellnessMemoryText.syncPending),
      if (!memory.deviceOnly && memory.syncState == 'rejected')
        context.t(WellnessMemoryText.syncRejected),
      if (!memory.deviceOnly && memory.syncState == 'held') context.t(WellnessMemoryText.syncHeld),
      if (!memory.assistantMayRead && !memory.deviceOnly) context.t(S.miraCantRead),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        WellnessSpace.lg,
        WellnessSpace.md,
        WellnessSpace.sm,
        WellnessSpace.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(memory.text, style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: WellnessSpace.xs),
                Text(
                  notes.join(' · '),
                  style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.bodySmall),
                ),
              ],
            ),
          ),
          // A memory kept on this device only never leaves it: neither
          // Mira nor another app (the core refuses both). A pattern
          // whose journey switch is closed cannot be opened here: the
          // core refuses that consent while the part is closed, so the
          // button waits instead of promising it.
          if (!memory.deviceOnly) ...[
            if (memory.syncState == 'held' || memory.syncState == 'rejected')
              IconButton(
                key: ValueKey('memory-sync-retry-${memory.id}'),
                tooltip: context.t(WellnessMemoryText.syncRetry),
                icon: Icon(LucideIcons.refreshCw, size: 18, color: t.accentStrong),
                onPressed: () {
                  Feel.selection();
                  MemoriesScreen.act(context, () => vault.retryMemorySync(memory.id));
                },
              ),
            IconButton(
              key: ValueKey('memory-read-${memory.id}'),
              tooltip: context.t(memory.assistantMayRead ? S.miraMayRead : S.miraCantRead),
              isSelected: memory.assistantMayRead,
              icon: Icon(LucideIcons.eyeOff, size: 18, color: t.text3),
              selectedIcon: Icon(LucideIcons.eye, size: 18, color: t.accentStrong),
              onPressed:
                  memory.kind == 'pattern' &&
                      !vault.journeyPrivacy.patterns &&
                      !memory.assistantMayRead
                  ? null
                  : () {
                      Feel.selection();
                      MemoriesScreen.act(
                        context,
                        () => vault.setMemoryConsent(memory.id, !memory.assistantMayRead),
                      );
                    },
            ),
            IconButton(
              key: ValueKey('memory-send-${memory.id}'),
              tooltip: context.t(CarryText.send),
              icon: Icon(LucideIcons.send, size: 18, color: t.text2),
              onPressed: () => showCarrySheet(context, vault, memory),
            ),
          ],
          TextButton(
            key: ValueKey('memory-forget-${memory.id}'),
            onPressed: () async {
              // Forgetting removes it for good, so it asks first.
              final yes = await confirm(
                context,
                title: context.t(WellnessMemoryText.forget),
                body: memory.text,
                confirmLabel: context.t(WellnessMemoryText.forget),
                cancelLabel: context.t(WellnessCommon.cancel),
                destructive: true,
              );
              if (!yes || !context.mounted) return;
              final messenger = ScaffoldMessenger.of(context);
              final said = context.t(S.forgotten);
              final done = await MemoriesScreen.act(context, () => vault.forget(memory.id));
              if (!done) return;
              Feel.commit();
              messenger.showSnackBar(SnackBar(content: Text(said), persist: false));
            },
            child: Text(context.t(WellnessMemoryText.forget)),
          ),
        ],
      ),
    );
  }
}

/// "Teach Mira": a new memory in the member's own words. It may stay on
/// this device only; otherwise Mira may read it unless the member says no
/// (the memory spec's answered question 2).
Future<void> showTeach(BuildContext context, Vault vault) {
  return showModalBottomSheet(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    // Above the tab bar, as a sheet covers the screen on the platform.
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _TeachSheet(vault: vault),
  );
}

class _TeachSheet extends StatefulWidget {
  const _TeachSheet({required this.vault});
  final Vault vault;

  @override
  State<_TeachSheet> createState() => _TeachSheetState();
}

class _TeachSheetState extends State<_TeachSheet> {
  final _text = TextEditingController();
  bool _deviceOnly = false;
  bool _mayRead = true;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_text.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final say = context.t;
    try {
      await widget.vault.remember(
        NewMemory(
          text: _text.text.trim(),
          kind: 'fact',
          deviceOnly: _deviceOnly,
          assistantMayRead: _mayRead && !_deviceOnly,
          imported: false,
        ),
      );
      Feel.commit();
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text(say(WellnessCommon.saved)), persist: false));
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(say(failureMessage(f)))));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          WellnessSpace.xl,
          0,
          WellnessSpace.xl,
          WellnessSpace.xl + inset,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.t(WellnessMemoryText.teach),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: WellnessSpace.lg),
              TextField(
                controller: _text,
                autofocus: true,
                minLines: 2,
                maxLines: 6,
                maxLength: 4000,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(hintText: context.t(WellnessMemoryText.teachHint)),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _deviceOnly,
                onChanged: (v) => setState(() => _deviceOnly = v),
                title: Text(context.t(WellnessMemoryText.teachDeviceOnly)),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _mayRead && !_deviceOnly,
                onChanged: _deviceOnly ? null : (v) => setState(() => _mayRead = v),
                title: Text(context.t(S.miraMayRead)),
              ),
              const SizedBox(height: WellnessSpace.md),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(context.t(WellnessCommon.save)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
