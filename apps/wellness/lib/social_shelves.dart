// Story's social shelves (ADR-0009, section 5): the member's topics and
// saved posts. Both are quiet and private: topics shape For you on the
// device; saving is only the member's own shelf.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'community_screen.dart';
import 'core_port.dart';
import 'sections.dart';
import 'strings.dart';

/// The topics the member follows, and the server's fixed list to add from.
class TopicsShelfScreen extends StatefulWidget {
  const TopicsShelfScreen({super.key, required this.core});
  final CorePort core;

  @override
  State<TopicsShelfScreen> createState() => _TopicsShelfScreenState();
}

class _TopicsShelfScreenState extends State<TopicsShelfScreen> {
  List<CommunityTopic>? _all;
  List<TopicView>? _mine;
  List<String>? _blocked;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await widget.core.topicList();
      final mine = await widget.core.topics();
      final blocked = await widget.core.topicBlocks();
      if (mounted) {
        setState(() {
          _all = all;
          _mine = mine;
          _blocked = blocked;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _all = const [];
          _mine = const [];
          _blocked = const [];
        });
      }
    }
  }

  Future<void> _set(String key, bool on) async {
    if (on) {
      await widget.core.addTopic(key, 'member');
    } else {
      await widget.core.removeTopic(key);
    }
    Feel.selection();
    await _load();
  }

  Future<void> _unblock(String key) async {
    await widget.core.unblockTopic(key);
    Feel.selection();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final all = _all;
    final mine = _mine;
    final blocked = _blocked ?? const <String>[];
    final chosen = {for (final x in mine ?? const <TopicView>[]) x.key};
    final names = {for (final x in all ?? const <CommunityTopic>[]) x.key: x};
    return Scaffold(
      appBar: AppBar(title: Text(context.t(S.topicsShelf))),
      body: SafeArea(
        child: ReadingColumn(
          ListView(
            padding: const EdgeInsets.all(WellnessSpace.xl),
            children: [
              Text(context.t(S.topicsEmptyHint), style: TextStyle(color: t.text2, height: 1.5)),
              const SizedBox(height: WellnessSpace.lg),
              if (all == null || mine == null)
                const Center(child: CircularProgressIndicator.adaptive())
              else
                CappedWrap(
                  count: all.length,
                  cap: 3,
                  toggleKey: 'topics-cap',
                  item: (i) {
                    final topic = all[i];
                    return FilterChip(
                      key: ValueKey('topic-${topic.key}'),
                      label: Text(context.isFrench ? topic.nameFr : topic.nameEn),
                      selected: chosen.contains(topic.key),
                      showCheckmark: false,
                      onSelected: (on) => _set(topic.key, on),
                    );
                  },
                  showAllLabel: () => cappedShowAll(context, all.length),
                  showFewerLabel: context.t(S.showFewer),
                ),
              if (blocked.isNotEmpty) ...[
                const SizedBox(height: WellnessSpace.xl),
                Text(
                  context.t(S.topicsBlocked),
                  style: TextStyle(color: t.text2, fontWeight: FontWeight.w600),
                ),
                CappedList(
                  count: blocked.length,
                  cap: 3,
                  toggleKey: 'blocked-topics-cap',
                  row: (i) {
                    final key = blocked[i];
                    return ListTile(
                      key: ValueKey('blocked-topic-$key'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        names[key] == null
                            ? key
                            : context.isFrench
                            ? names[key]!.nameFr
                            : names[key]!.nameEn,
                      ),
                      trailing: TextButton(
                        key: ValueKey('undo-topic-$key'),
                        onPressed: () => _unblock(key),
                        child: Text(context.t(S.undo)),
                      ),
                    );
                  },
                  showAllLabel: () => cappedShowAll(context, blocked.length),
                  showFewerLabel: context.t(S.showFewer),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The posts the member saved, newest save first.
class SavedShelfScreen extends StatefulWidget {
  const SavedShelfScreen({super.key, required this.core});
  final CorePort core;

  @override
  State<SavedShelfScreen> createState() => _SavedShelfScreenState();
}

class _SavedShelfScreenState extends State<SavedShelfScreen> {
  List<CommunityPost>? _posts;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final posts = await widget.core.savedPosts();
      if (mounted) setState(() => _posts = posts);
    } catch (_) {
      if (mounted) setState(() => _posts = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final posts = _posts;
    return Scaffold(
      appBar: AppBar(title: Text(context.t(S.savedShelf))),
      body: SafeArea(
        child: ReadingColumn(
          RefreshIndicator.adaptive(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(WellnessSpace.xl),
              children: [
                if (posts == null)
                  const Center(child: CircularProgressIndicator.adaptive())
                else if (posts.isEmpty)
                  Text(context.t(S.profileEmpty), style: TextStyle(color: t.text2))
                else
                  CappedList(
                    count: posts.length,
                    cap: 3,
                    toggleKey: 'saved-posts-cap',
                    row: (i) => Padding(
                      padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
                      child: PostCard(core: widget.core, post: posts[i], onChange: _load),
                    ),
                    showAllLabel: () => cappedShowAll(context, posts.length),
                    showFewerLabel: context.t(S.showFewer),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
