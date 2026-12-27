// The shelf: every item kept, by kind, sorted as the person chooses, and
// the way to add more. Before the first file the key's notice says what
// end-to-end encryption costs (ADR-0028, decision 3); while a file is
// added its progress shows, chunk by chunk.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:file_selector/file_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'assistant.dart';
import 'item_tile.dart';
import 'key.dart';
import 'ui.dart';
import 'workspace.dart';

class ShelfScreen extends StatelessWidget {
  const ShelfScreen({super.key, required this.workspace, required this.prefs, this.web = false});
  final Workspace workspace;
  final Prefs prefs;
  final bool web;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([workspace, prefs]),
    builder: (context, _) {
      final w = workspace;
      return LibraryPage(
        title: context.t(LibraryCommon.library),
        actions: [_SortMenu(workspace: w)],
        floating: FloatingActionButton.extended(
          key: const ValueKey('add-files'),
          onPressed: () => addFiles(context, w, prefs, web: web),
          icon: const Icon(LucideIcons.plus),
          label: Text(context.t(LibraryShelf.add)),
        ),
        slivers: [
          if (!prefs.keyNoticeRead)
            SliverToBoxAdapter(
              child: KeyNotice(prefs: prefs, workspace: w, web: web, dialogContext: context),
            ),
          // Library's help (ADR-0034): asked once, after the key's notice
          // and the first file; then what it suggests, waiting for the person.
          if (prefs.keyNoticeRead && w.items.isNotEmpty && w.agent?.chosen == false)
            SliverToBoxAdapter(
              child: ShelfAssistant(
                child: AgentQuestion(host: w, look: libraryLook),
              ),
            ),
          if (w.proposals.isNotEmpty)
            SliverToBoxAdapter(
              child: ShelfAssistant(
                child: AgentSuggestions(host: w, look: libraryLook),
              ),
            ),
          SliverToBoxAdapter(child: _Kinds(workspace: w)),
          SliverToBoxAdapter(child: _Progress(workspace: w)),
          if (w.items.isEmpty)
            SliverToBoxAdapter(
              child: w.kind == null
                  ? const EmptyState(
                      icon: LucideIcons.libraryBig,
                      title: LibraryShelf.emptyTitle,
                      body: LibraryShelf.emptyBody,
                    )
                  : const EmptyState(icon: LucideIcons.folder, title: LibraryShelf.emptyKind),
            )
          else
            ItemGrid(workspace: w, items: w.items),
        ],
      );
    },
  );
}

/// Picks files and keeps them, after the key's notice the first time.
Future<void> addFiles(BuildContext context, Workspace w, Prefs prefs, {bool web = false}) async {
  if (!prefs.keyNoticeRead) {
    final ok = await confirm(
      context,
      title: context.t(LibraryCommon.keyTitle),
      body: [
        context.t(LibraryCommon.keyBody),
        if (web) context.t(LibraryCommon.keyWeb),
      ].join('\n\n'),
      yes: context.t(LibraryCommon.keyAgree),
    );
    if (!ok) return;
    await prefs.readKeyNotice();
    if (!context.mounted) return;
    await showRecoveryCode(context, w);
    if (!context.mounted) return;
  }
  final picked = await openFiles();
  if (picked.isEmpty) return;
  final result = await w.add(picked);
  if (!context.mounted) return;
  Feel.commit();
  if (result.failed.isNotEmpty) {
    final (name, why) = result.failed.first;
    say(
      context,
      context.tf(LibraryShelf.addFailed, {'name': name, 'why': context.t(failureWords(why))}),
    );
  } else {
    final n = result.added;
    say(context, context.tf(plural(n, LibraryShelf.addedOne, LibraryShelf.addedMany), {'n': '$n'}));
  }
}

/// What the key means, said once before anything is added.
class KeyNotice extends StatelessWidget {
  const KeyNotice({
    super.key,
    required this.prefs,
    required this.workspace,
    required this.dialogContext,
    this.web = false,
  });
  final Prefs prefs;
  final Workspace workspace;

  /// A context above the notice itself. Marking the notice read removes this
  /// widget; a slow platform preference write may let that rebuild happen
  /// before the continuation, so the notice's own context can be unmounted
  /// before the recovery dialog opens.
  final BuildContext dialogContext;
  final bool web;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
      child: Container(
        key: const ValueKey('key-notice'),
        decoration: card(context),
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.keyRound, size: 20, color: t.navy),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    context.t(LibraryCommon.keyTitle),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(context.t(LibraryCommon.keyBody)),
            if (web) ...[const SizedBox(height: Space.sm), Quiet(context.t(LibraryCommon.keyWeb))],
            const SizedBox(height: Space.md),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonal(
                key: const ValueKey('key-agree'),
                onPressed: () async {
                  Feel.commit();
                  await prefs.readKeyNotice();
                  if (dialogContext.mounted) {
                    await showRecoveryCode(dialogContext, workspace);
                  }
                },
                child: Text(context.t(LibraryCommon.keyAgree)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Kinds extends StatelessWidget {
  const _Kinds({required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    Widget chip(String? kind, Msg label) => Padding(
      padding: const EdgeInsetsDirectional.only(end: Space.sm),
      child: ChoiceChip(
        key: ValueKey('kind-${kind ?? 'all'}'),
        label: Text(context.t(label)),
        selected: w.kind == kind,
        onSelected: (_) {
          Feel.selection();
          w.show(kind: kind);
        },
      ),
    );
    // On a phone the row runs past the edge: its last chip fades out there,
    // so it reads as more to scroll to, not as the end.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ShaderMask(
      key: const ValueKey('kinds-fade'),
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
        end: rtl ? Alignment.centerLeft : Alignment.centerRight,
        colors: const [Colors.black, Colors.black, Colors.transparent],
        stops: [0, 1 - (32 / bounds.width).clamp(0, 1), 1],
      ).createShader(bounds),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.xl, Space.md),
        child: Row(
          children: [
            chip(null, LibraryShelf.all),
            for (final e in LibraryShelf.kinds.entries) chip(e.key, e.value),
          ],
        ),
      ),
    );
  }
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    key: const ValueKey('sort'),
    tooltip: context.t(LibraryShelf.sort),
    icon: const Icon(LucideIcons.arrowUpDown),
    initialValue: workspace.sort,
    onSelected: (s) => workspace.show(kind: workspace.kind, sort: s),
    itemBuilder: (context) => [
      for (final (value, label) in [
        ('added', LibraryShelf.sortAdded),
        ('title', LibraryShelf.sortTitle),
        ('opened', LibraryShelf.sortOpened),
      ])
        PopupMenuItem(value: value, child: Text(context.t(label))),
    ],
  );
}

/// The file being encrypted and kept, chunk by chunk.
class _Progress extends StatelessWidget {
  const _Progress({required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Adding?>(
    valueListenable: workspace.adding,
    builder: (context, a, _) {
      if (a == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
        child: Container(
          key: const ValueKey('adding'),
          decoration: card(context),
          padding: const EdgeInsets.all(Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tf(LibraryShelf.adding, {'name': a.name}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: Space.sm),
              LinearProgressIndicator(value: a.total == 0 ? null : a.done / a.total),
            ],
          ),
        ),
      );
    },
  );
}
