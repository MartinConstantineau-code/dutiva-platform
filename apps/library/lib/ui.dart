// Library's building blocks: its mark, a page, a pushed screen, a card,
// quiet words, an empty state, the testing build's notice, the core's
// refusals in words, sizes and times in the person's words, and native
// feel (Cupertino on Apple platforms, haptics on choices and commits;
// AGENTS.md rule 8).

import 'dart:math' as math;

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'files.dart';

/// True on Apple platforms, where Cupertino controls are the native ones.
bool isCupertino(BuildContext context) =>
    const {TargetPlatform.iOS, TargetPlatform.macOS}.contains(Theme.of(context).platform);

/// Haptics, the way native apps use them.
abstract final class Feel {
  static void selection() => HapticFeedback.selectionClick();
  static void commit() => HapticFeedback.mediumImpact();
}

/// The reading column's widest.
const column = 960.0;

/// The words for a failure: the core's rule by its code, else plainly.
/// A refusal from the person's own server (`Rejected`, `shelf_s3.rs`)
/// has its own words; `remote_<status>` is the refusal without a name.
Msg failureWords(Object e) => switch (e) {
  Failure(kind: FailureKind.invalidShelf, :final code) =>
    LibraryRules.codes[code] ?? LibraryCommon.failed,
  Failure(kind: FailureKind.rejected, :final code) =>
    LibraryRules.rejected[code] ??
        LibraryRules.codes[code] ??
        (code.startsWith('remote_') ? LibraryRules.rejectedRemote : LibraryCommon.failed),
  Failure(kind: FailureKind.offline) => LibraryCommon.offline,
  Failure(kind: FailureKind.signedOut) => LibraryCommon.sessionEnded,
  ShelfFileDeleteFailure() => LibraryCommon.fileCleanupFailedBody,
  _ => LibraryCommon.failed,
};

/// Backup and first-run restore failures, where the core's general codes
/// need their backup meaning rather than the shelf's item/key meaning.
Msg backupFailureWords(Object e) {
  const backupCodes = <String, Msg>{
    'backup_changed': LibraryCommon.backupChanged,
    'backup_complete': LibraryCommon.backupAlreadyComplete,
    'not_found': LibraryCommon.backupNotFound,
    'unreadable': LibraryCommon.backupUnreadable,
    'incomplete': LibraryCommon.backupCancelIncomplete,
    'not_empty': LibraryCommon.backupRestoreNotEmpty,
  };
  return switch (e) {
    Failure(kind: FailureKind.invalidShelf, :final code) => backupCodes[code] ?? failureWords(e),
    _ => failureWords(e),
  };
}

/// A short word in a snackbar, replacing the one showing.
void say(BuildContext context, String text, {SnackBarAction? action}) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));

/// A size in the person's words: `12.4 GB`, `12,4 Go`.
String formatBytes(int bytes, {required bool french}) {
  const en = ['B', 'KB', 'MB', 'GB', 'TB'];
  const fr = ['o', 'ko', 'Mo', 'Go', 'To'];
  var v = bytes.toDouble();
  var u = 0;
  while (v >= 1000 && u < en.length - 1) {
    v /= 1000;
    u++;
  }
  final n = u == 0 || v >= 100 ? v.round().toString() : v.toStringAsFixed(1);
  // French: a decimal comma and a no-break space before the unit.
  return french ? '${n.replaceAll('.', ',')} ${fr[u]}' : '$n ${en[u]}';
}

/// One complete backup's date, encrypted-file count and size. A narrow line
/// may wrap between fields, but never between a size's number and its unit.
String formatBackupLine(BuildContext context, BackupInfo backup) {
  final size = formatBytes(backup.bytes, french: context.isFrench).replaceFirst(' ', ' ');
  return context.tf(LibraryCommon.backupLine, {
    'date': backup.createdAt.replaceFirst('T', ' ').substring(0, 19),
    'files': context.tf(
      plural(backup.files, LibraryCommon.backupFileOne, LibraryCommon.backupFileMany),
      {'n': '${backup.files}'},
    ),
    'size': size,
  });
}

/// A playing time: `4:05`, `1:02:09`.
String formatClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// Each kind's icon.
IconData kindIcon(String kind) => switch (kind) {
  'document' => LucideIcons.fileText,
  'book' => LucideIcons.bookOpen,
  'video' => LucideIcons.film,
  'audio' => LucideIcons.music,
  'image' => LucideIcons.image,
  _ => LucideIcons.file,
};

/// Library's mark: shelved books on the palette's navy, in a rounded
/// tile, drawn in the page's own colour so it holds in both themes.
class LibraryMark extends StatelessWidget {
  const LibraryMark({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: t.navy, borderRadius: BorderRadius.circular(size * 0.28)),
        child: Icon(LucideIcons.libraryBig, size: size * 0.5, color: t.floor),
      ),
    );
  }
}

/// Quiet words: the second text colour.
class Quiet extends StatelessWidget {
  const Quiet(this.text, {super.key, this.center = false});
  final String text;
  final bool center;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: center ? TextAlign.center : null,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: DutivaTokens.of(context).text2),
  );
}

/// A panel on the page: rounded 16 px, a faint edge.
BoxDecoration card(BuildContext context) {
  final t = DutivaTokens.of(context);
  return BoxDecoration(
    color: t.panel,
    borderRadius: BorderRadius.circular(Radii.panel),
    border: Border.all(color: t.line),
  );
}

/// A top-level place: its title, then what scrolls under it.
class LibraryPage extends StatelessWidget {
  const LibraryPage({
    super.key,
    required this.title,
    required this.slivers,
    this.actions = const [],
    this.floating,
  });

  final String title;
  final List<Widget> slivers;
  final List<Widget> actions;
  final Widget? floating;

  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: floating,
    body: SafeArea(
      bottom: false,
      // The page scrolls from the whole window, its content in the column
      // (the shared frame), its text selectable.
      child: SelectionArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final inset = math.max(0.0, (box.maxWidth - column) / 2);
            Widget side(Widget sliver) => SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              sliver: sliver,
            );
            return CustomScrollView(
              primary: true,
              slivers: [
                side(
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.md),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          const LibraryMark(size: 32),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
                            ),
                          ),
                          ...actions,
                        ],
                      ),
                    ),
                  ),
                ),
                for (final s in slivers) side(s),
                const SliverPadding(padding: EdgeInsets.only(bottom: 96)),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// Slivers in the column, scrolling from the whole window (the shared
/// frame's way, at the Library's own width).
class ColumnSlivers extends StatelessWidget {
  const ColumnSlivers({super.key, required this.slivers});
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: LayoutBuilder(
      builder: (context, box) {
        final inset = math.max(0.0, (box.maxWidth - column) / 2);
        return CustomScrollView(
          primary: true,
          slivers: [
            for (final s in slivers)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                sliver: s,
              ),
          ],
        );
      },
    ),
  );
}

/// A pushed screen: an app bar over the column, then the column.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.footer,
  });

  final String title;
  final List<Widget> children;
  final List<Widget> actions;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => DutivaPage(
    title: title,
    actions: actions,
    padding: const EdgeInsets.all(Space.lg),
    footer: footer,
    children: children,
  );
}

/// Nothing to show yet: an icon, a line, and what to do.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.body, this.action});
  final IconData icon;
  final Msg title;
  final Msg? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xxl),
      child: Column(
        children: [
          Icon(icon, size: 40, color: t.text3),
          const SizedBox(height: Space.md),
          Text(
            context.t(title),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (body case final b?) ...[
            const SizedBox(height: Space.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Quiet(context.t(b), center: true),
            ),
          ],
          if (action case final a?) ...[const SizedBox(height: Space.lg), a],
        ],
      ),
    );
  }
}

/// The testing build's notice, above every screen: never dismissed, so
/// nobody takes what they keep here for synced storage. Its colour is a
/// status's, its words always there.
class TestingNotice extends StatelessWidget {
  const TestingNotice({super.key, required this.child, this.hosted = false});

  final Widget child;

  /// A hosted build no longer carries the no-account testing notice.
  final bool hosted;

  @override
  Widget build(BuildContext context) {
    if (hosted) return child;
    final t = DutivaTokens.of(context);
    final c = t.status('partial');
    final pad = MediaQuery.paddingOf(context);
    return Column(
      children: [
        Material(
          color: t.panel,
          child: Container(
            key: const ValueKey('testing-notice'),
            width: double.infinity,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c, width: 2)),
            ),
            padding: EdgeInsets.fromLTRB(
              pad.left + Space.lg,
              pad.top + Space.sm,
              pad.right + Space.lg,
              Space.sm,
            ),
            child: Semantics(
              container: true,
              child: Row(
                children: [
                  Icon(LucideIcons.flaskConical, size: 18, color: c),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      context.t(LibraryCommon.testingNotice),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.text1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
        ),
      ],
    );
  }
}

/// A yes or no, adaptive: Cupertino's on Apple platforms.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String yes,
  bool destructive = false,
}) async {
  final no = context.t(LibraryCommon.cancel);
  final ok = await showAdaptiveDialog<bool>(
    context: context,
    animationStyle: motionStyle(context),
    builder: (c) => AlertDialog.adaptive(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(no)),
        TextButton(
          key: const ValueKey('confirm-yes'),
          onPressed: () => Navigator.pop(c, true),
          style: destructive
              ? TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg)
              : null,
          child: Text(yes),
        ),
      ],
    ),
  );
  return ok ?? false;
}
