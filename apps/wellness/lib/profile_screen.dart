// A handle's quiet profile (ADR-0009, decision 6): only what the member
// chose to show — the handle, their about line, shared milestones and
// posts. No counts, no dates, no trust, no follower lists. Following is
// quiet: the other member is never told.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'community_screen.dart';
import 'core_port.dart';
import 'sections.dart';
import 'failures.dart';
import 'notes_screen.dart';
import 'strings.dart';

/// Opens [handle]'s profile. `handle` may be written with or without `@`.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.core, required this.handle, this.onMira});

  final CorePort core;
  final String handle;

  /// Where a private-writing crisis card can send the member.
  final VoidCallback? onMira;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  CommunityProfile? _profile;
  bool _failed = false;
  bool _busy = false;
  bool _canWrite = false;

  String get _handle => widget.handle.replaceFirst('@', '');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final profile = await widget.core.profile(_handle);
      CommunityMe? me;
      try {
        me = await widget.core.communityMe();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _profile = profile;
          _canWrite = me?.tier == 'established';
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _toggleFollow() async {
    final p = _profile;
    if (p == null || p.mine || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.core.setHandleFollowing(p.handle, !p.following);
      Feel.selection();
      await _load();
    } catch (e) {
      if (mounted) {
        showFailure(context, e is Failure ? e : const Failure(kind: FailureKind.server, code: ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  CommunityPost? get _postAnchor {
    final p = _profile;
    if (p == null || p.mine) return null;
    return [...p.milestones, ...p.posts].firstOrNull;
  }

  Future<void> _writePrivately() async {
    final profile = _profile;
    if (profile == null) return;
    await requestHandleNoteSheet(context, widget.core, profile.handle, widget.onMira ?? () {});
  }

  Future<void> _mute() async {
    final p = _profile;
    if (p == null) return;
    try {
      await widget.core.setHandleMuted(p.handle, true);
      Feel.selection();
    } catch (e) {
      if (mounted) {
        showFailure(context, e is Failure ? e : const Failure(kind: FailureKind.server, code: ''));
      }
    }
  }

  Future<void> _block() async {
    final p = _profile;
    if (p == null) return;
    final yes = await confirm(
      context,
      title: context.t(S.blockHandle),
      body: context.t(S.blockHandleConfirm),
      confirmLabel: context.t(S.blockHandle),
      cancelLabel: context.t(WellnessCommon.cancel),
      destructive: true,
    );
    if (!yes || !mounted) return;
    try {
      await widget.core.setHandleBlocked(p.handle, true);
      Feel.commit();
      if (mounted) Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) {
        showFailure(context, e is Failure ? e : const Failure(kind: FailureKind.server, code: ''));
      }
    }
  }

  Future<void> _report() async {
    final post = _postAnchor;
    if (post == null) return;
    final reason = await showModalBottomSheet<(String, String)>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const ReportSheet(),
    );
    if (reason == null) return;
    try {
      await widget.core.reportPost(post.id, reason.$1, reason.$2);
    } on Failure {
      // As on the post card, the member is never left wondering whether
      // the report reached a person; the server deduplicates repeat sends.
    }
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(context.t(WellnessCommunity.reportSent))));
    }
  }

  Future<void> _editAbout() async {
    final p = _profile;
    if (p == null || !p.mine) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      sheetAnimationStyle: motionStyle(context),
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: _AboutSheet(core: widget.core, initial: p.about),
      ),
    );
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = _profile;
    return Scaffold(
      appBar: AppBar(title: Text(_handle)),
      body: SafeArea(
        child: ReadingColumn(
          RefreshIndicator.adaptive(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(WellnessSpace.xl),
              children: [
                if (_failed)
                  Padding(
                    padding: const EdgeInsets.all(WellnessSpace.xl),
                    child: Text(context.t(S.offlineFeed), style: TextStyle(color: t.text2)),
                  )
                else if (p == null)
                  const Padding(
                    padding: EdgeInsets.all(WellnessSpace.xl),
                    child: Center(child: CircularProgressIndicator.adaptive()),
                  )
                else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      HandleMark(handle: p.handle, dutiva: false, size: 64),
                      const SizedBox(width: WellnessSpace.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.handle,
                              style: TextStyle(
                                color: t.text1,
                                fontWeight: FontWeight.w700,
                                fontSize: WellnessTypeScale.title,
                              ),
                            ),
                            if (p.about.trim().isNotEmpty) ...[
                              const SizedBox(height: WellnessSpace.sm),
                              Text(p.about, style: TextStyle(color: t.text2)),
                            ],
                          ],
                        ),
                      ),
                      if (!p.mine)
                        PopupMenuButton<String>(
                          key: const ValueKey('profile-overflow'),
                          icon: Icon(LucideIcons.ellipsis, color: t.text2),
                          tooltip: context.t(S.moreActions),
                          onSelected: (action) => switch (action) {
                            'write' => _writePrivately(),
                            'mute' => _mute(),
                            'block' => _block(),
                            'report' => _report(),
                            _ => null,
                          },
                          itemBuilder: (c) => [
                            if (_canWrite)
                              PopupMenuItem(
                                value: 'write',
                                key: const ValueKey('profile-write'),
                                child: Text(c.t(S.writePrivately)),
                              ),
                            PopupMenuItem(
                              value: 'mute',
                              key: const ValueKey('profile-mute'),
                              child: Text(c.t(S.muteHandle)),
                            ),
                            PopupMenuItem(
                              value: 'block',
                              key: const ValueKey('profile-block'),
                              child: Text(c.t(S.blockHandle)),
                            ),
                            if (_postAnchor != null)
                              PopupMenuItem(
                                value: 'report',
                                key: const ValueKey('profile-report'),
                                child: Text(c.t(S.reportHandle)),
                              ),
                          ],
                        ),
                    ],
                  ),
                  if (p.mine) ...[
                    const SizedBox(height: WellnessSpace.lg),
                    OutlinedButton.icon(
                      key: const ValueKey('profile-edit-about'),
                      onPressed: _editAbout,
                      icon: Icon(LucideIcons.penLine, size: 18),
                      label: Text(context.t(S.editAbout)),
                    ),
                  ] else ...[
                    const SizedBox(height: WellnessSpace.lg),
                    FilledButton.tonalIcon(
                      key: const ValueKey('profile-follow'),
                      onPressed: _busy ? null : _toggleFollow,
                      icon: Icon(
                        p.following ? LucideIcons.userCheck : LucideIcons.userPlus,
                        size: 18,
                      ),
                      label: Text(context.t(p.following ? S.followingAction : S.follow)),
                    ),
                  ],
                  const SizedBox(height: WellnessSpace.xl),
                  if (p.milestones.isNotEmpty) ...[
                    Text(
                      context.t(S.milestonesTitle),
                      style: TextStyle(color: t.text1, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: WellnessSpace.sm),
                    CappedList(
                      count: p.milestones.length,
                      cap: 3,
                      toggleKey: 'profile-milestones-cap',
                      row: (i) => PostCard(
                        key: ValueKey('profile-milestone-${p.milestones[i].id}'),
                        core: widget.core,
                        post: p.milestones[i],
                        onChange: _load,
                      ),
                      showAllLabel: () => cappedShowAll(context, p.milestones.length),
                      showFewerLabel: context.t(S.showFewer),
                    ),
                    const SizedBox(height: WellnessSpace.lg),
                  ],
                  Text(
                    context.t(S.postsTitle),
                    style: TextStyle(color: t.text1, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: WellnessSpace.sm),
                  if (p.posts.isEmpty && p.milestones.isEmpty)
                    Text(context.t(S.profileEmpty), style: TextStyle(color: t.text2))
                  else
                    CappedList(
                      count: p.posts.length,
                      cap: 3,
                      toggleKey: 'profile-posts-cap',
                      row: (i) => PostCard(
                        key: ValueKey('profile-post-${p.posts[i].id}'),
                        core: widget.core,
                        post: p.posts[i],
                        onChange: _load,
                      ),
                      showAllLabel: () => cappedShowAll(context, p.posts.length),
                      showFewerLabel: context.t(S.showFewer),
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

/// Editing the one public about line. Empty clears it; the server decides
/// whether the words may show.
class _AboutSheet extends StatefulWidget {
  const _AboutSheet({required this.core, required this.initial});

  final CorePort core;
  final String initial;

  @override
  State<_AboutSheet> createState() => _AboutSheetState();
}

class _AboutSheetState extends State<_AboutSheet> {
  late final _about = TextEditingController(text: widget.initial);
  bool _busy = false;
  String? _said;

  @override
  void dispose() {
    _about.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final outcome = await widget.core.setAbout(_about.text.trim());
      Feel.commit();
      if (!mounted) return;
      if (outcome.status == 'published') {
        Navigator.pop(context, true);
      } else {
        setState(() {
          _said = outcome.reason?.trim().isNotEmpty == true
              ? outcome.reason!.trim()
              : context.t(outcome.status == 'rejected' ? S.aboutRejected : S.aboutHeld);
        });
      }
    } catch (e) {
      if (mounted) {
        showFailure(context, e is Failure ? e : const Failure(kind: FailureKind.server, code: ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(WellnessSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('profile-about-input'),
            controller: _about,
            maxLength: 140,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(hintText: context.t(S.aboutHint)),
          ),
          const SizedBox(height: WellnessSpace.md),
          if (_said case final said?) ...[
            const SizedBox(height: WellnessSpace.sm),
            Text(said, style: TextStyle(color: WellnessTokens.of(context).text2)),
          ],
          const SizedBox(height: WellnessSpace.md),
          FilledButton(
            key: const ValueKey('profile-about-save'),
            onPressed: _busy ? null : _save,
            child: Text(context.t(S.saveAbout)),
          ),
        ],
      ),
    ),
  );
}
