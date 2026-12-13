// Search runs on the device (ADR-0028, decision 5): the core's index of
// titles, tags, notes and the words inside files, in the encrypted store.

import 'dart:async';

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'item_tile.dart';
import 'ui.dart';
import 'workspace.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _query = TextEditingController();
  List<ShelfHit>? _hits;
  Timer? _wait;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_refreshHits);
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_refreshHits);
    _wait?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _refreshHits() {
    final q = _query.text;
    if (q.trim().isNotEmpty) unawaited(_search(q));
  }

  void _changed(String q) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 180), () => _search(q));
  }

  Future<void> _search(String q) async {
    final asked = ++_asked;
    if (q.trim().isEmpty) {
      setState(() => _hits = null);
      return;
    }
    final hits = await widget.workspace.core.search(q);
    if (mounted && asked == _asked) setState(() => _hits = hits);
  }

  @override
  Widget build(BuildContext context) {
    final hits = _hits;
    return LibraryPage(
      title: context.t(LibraryCommon.search),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          sliver: SliverToBoxAdapter(
            child: SearchBar(
              key: const ValueKey('search-field'),
              controller: _query,
              hintText: context.t(LibraryShelf.searchHint),
              leading: const Icon(LucideIcons.search),
              onChanged: _changed,
              onSubmitted: _search,
            ),
          ),
        ),
        if (hits == null)
          SliverPadding(
            padding: const EdgeInsets.all(Space.lg),
            sliver: SliverToBoxAdapter(child: Quiet(context.t(LibraryShelf.searchLocal))),
          )
        else if (hits.isEmpty)
          const SliverToBoxAdapter(
            child: EmptyState(icon: LucideIcons.search, title: LibraryShelf.noMatches),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.md),
            sliver: SliverList.builder(
              itemCount: hits.length,
              itemBuilder: (context, i) => ItemRow(
                workspace: widget.workspace,
                item: hits[i].item,
                line: hits[i].snippet.isEmpty ? null : hits[i].snippet,
              ),
            ),
          ),
      ],
    );
  }
}
