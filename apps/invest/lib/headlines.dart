// Headlines (phase 7): Today's card and a holding's list. The core shapes
// every list (news.rs: dedupe, clusters, the day sort, mutes, the paywall
// choice, when Today hides them); these widgets only draw it. Finite:
// Today shows five at most, a holding twelve, and each list ends.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'book.dart';
import 'sections.dart';
import 'failures.dart';
import 'strings.dart';

/// Today's "Headlines about what you own" (or the market's, when no story
/// is about what the holder owns). Not drawn on a hard day (the core says
/// so) or before the first read.
class HeadlinesCard extends StatelessWidget {
  const HeadlinesCard({super.key, required this.book, required this.openPlan});
  final Book book;

  /// Switches to Your plan, where muted sources are managed.
  final VoidCallback openPlan;

  @override
  Widget build(BuildContext context) {
    final news = book.headlines;
    if (news == null || news.hidden != null || news.readAt == null) {
      return const SizedBox.shrink();
    }
    final title = news.scope == 'market' ? InvestNews.market : InvestNews.headlines;
    return Card(
      key: const ValueKey('headlines'),
      margin: const EdgeInsets.only(top: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Collapsed by default: headlines are reading material, never
            // work — they wait behind one line instead of pushing the day
            // down the scroll.
            Disclosure(
              key: const ValueKey('headlines-disclosure'),
              toggleKey: 'headlines-toggle',
              title: context.t(title),
              child: Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: NewsList(
                  book: book,
                  news: news,
                  emptyTitle: InvestNews.noneTitle,
                  emptyBody: InvestNews.noneBody,
                  openPlan: openPlan,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens one holding's headlines: a sheet on phones, a dialog when wide.
Future<void> showHoldingNews(BuildContext context, Book book, String symbol) {
  final body = _HoldingNews(book: book, symbol: symbol);
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
          child: body,
        ),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.85),
        child: body,
      ),
    ),
  );
}

class _HoldingNews extends StatefulWidget {
  const _HoldingNews({required this.book, required this.symbol});
  final Book book;
  final String symbol;

  @override
  State<_HoldingNews> createState() => _HoldingNewsState();
}

class _HoldingNewsState extends State<_HoldingNews> {
  bool _expanded = false;
  News? _news;
  int _revision = -1;

  @override
  void initState() {
    super.initState();
    widget.book.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.book.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (_revision == widget.book.revision && _news != null) return;
    _revision = widget.book.revision;
    final n = await widget.book.holdingNews(widget.symbol, expanded: _expanded);
    if (mounted) setState(() => _news = n);
  }

  Future<void> _expand(bool expanded) async {
    _expanded = expanded;
    final n = await widget.book.holdingNews(widget.symbol, expanded: expanded);
    if (mounted) setState(() => _news = n);
  }

  @override
  Widget build(BuildContext context) {
    final news = _news;
    return SingleChildScrollView(
      key: ValueKey('holding-news-${widget.symbol}'),
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              '${context.t(InvestNews.tab)} · ${widget.symbol}',
              style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: Space.md),
          if (news == null)
            const Center(child: CircularProgressIndicator.adaptive())
          else
            NewsList(
              book: widget.book,
              news: news,
              emptyTitle: InvestNews.noneHoldingTitle,
              emptyBody: InvestNews.noneHoldingBody,
              onExpand: _expand,
            ),
        ],
      ),
    );
  }
}

/// One list of headlines, as the core shaped it: a day at a time, then a
/// holding's price stories folded, then what is hidden and why.
class NewsList extends StatefulWidget {
  const NewsList({
    super.key,
    required this.book,
    required this.news,
    required this.emptyTitle,
    required this.emptyBody,
    this.openPlan,
    this.onExpand,
  });
  final Book book;
  final News news;
  final Msg emptyTitle;
  final Msg emptyBody;

  /// Where "Manage in Your plan" goes; none leaves the line as text.
  final VoidCallback? openPlan;

  /// Shows more (true) or fewer (false) rows; none for a list that never
  /// grows (Today).
  final ValueChanged<bool>? onExpand;

  @override
  State<NewsList> createState() => _NewsListState();
}

class _NewsListState extends State<NewsList> {
  /// The source just hidden: its note offers Undo.
  String? _justMuted;
  bool _showPrice = false;

  Future<void> _write(Future<void> Function() call, {VoidCallback? done}) async {
    try {
      await call();
      Feel.commit();
      done?.call();
    } on Failure catch (f) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
    }
  }

  void _mute(String source) => _write(
    () => widget.book.muteNewsSource(source),
    done: () => setState(() => _justMuted = source),
  );

  void _unmute(String source) => _write(
    () => widget.book.unmuteNewsSource(source),
    done: () => setState(() => _justMuted = null),
  );

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final n = widget.news;
    final small = TextStyle(color: t.text3, fontSize: TypeScale.label);
    if (n.empty) {
      return Column(
        key: const ValueKey('news-empty'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(widget.emptyTitle), style: TextStyle(color: t.text2)),
          const SizedBox(height: Space.xs),
          Text(context.t(widget.emptyBody), style: TextStyle(color: t.text3, height: 1.4)),
        ],
      );
    }
    final justMuted = _justMuted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.t(InvestCommon.newsThirdParty), style: small),
        if (justMuted != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Semantics(
              liveRegion: true,
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    context.tf(InvestCommon.newsHidNote, {'source': justMuted}),
                    style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
                  ),
                  TextButton(
                    key: const ValueKey('news-undo-mute'),
                    onPressed: () => _unmute(justMuted),
                    child: Text(context.t(InvestCommon.undo)),
                  ),
                ],
              ),
            ),
          ),
        if (n.noBusiness)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text(
              context.t(InvestCommon.newsNoBusiness),
              style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
            ),
          ),
        for (final day in n.days) ...[
          const SizedBox(height: Space.md),
          Semantics(
            header: true,
            child: Text(
              _dayLabel(context, day),
              style: TextStyle(
                color: t.text2,
                fontSize: TypeScale.label,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final h in day.rows) _Row(headline: h, onMute: _mute),
        ],
        if (n.price.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Semantics(
            header: true,
            child: Text(
              context.t(InvestCommon.newsPriceMoves),
              style: TextStyle(
                color: t.text2,
                fontSize: TypeScale.label,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(context.t(InvestCommon.newsPriceMovesNote), style: small),
          if (_showPrice)
            for (final h in n.price) _Row(headline: h, onMute: _mute)
          else
            TextButton(
              key: const ValueKey('news-show-price'),
              onPressed: () => setState(() => _showPrice = true),
              child: Text(
                context.tf(
                  n.price.length == 1 ? InvestCommon.newsPriceShowOne : InvestCommon.newsPriceShow,
                  {'n': '${n.price.length}'},
                ),
              ),
            ),
        ],
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (n.more > 0 && widget.onExpand != null)
              TextButton(
                key: const ValueKey('news-more'),
                onPressed: () => widget.onExpand!(true),
                child: Text(
                  context.tf(n.more == 1 ? InvestCommon.newsMoreOne : InvestCommon.newsMore, {
                    'n': '${n.more}',
                  }),
                ),
              ),
            if (n.canShowFewer && widget.onExpand != null)
              TextButton(
                key: const ValueKey('news-less'),
                onPressed: () => widget.onExpand!(false),
                child: Text(context.t(InvestCommon.newsLess)),
              ),
            if (n.paywalledHidden > 0)
              Tooltip(
                message: context.tf(InvestCommon.newsPaywalledSources, {
                  'sources': n.paywalledSources.join(', '),
                }),
                child: TextButton(
                  key: const ValueKey('news-show-paywalled'),
                  onPressed: () => _write(() => widget.book.setShowPaywalled(true)),
                  child: Text(
                    context.tf(
                      n.paywalledHidden == 1
                          ? InvestCommon.newsPaywalledHiddenOne
                          : InvestCommon.newsPaywalledHidden,
                      {'n': '${n.paywalledHidden}'},
                    ),
                  ),
                ),
              ),
            if (n.showPaywalled)
              TextButton(
                key: const ValueKey('news-hide-paywalled'),
                onPressed: () => _write(() => widget.book.setShowPaywalled(false)),
                child: Text(context.t(InvestCommon.newsPaywalledShown)),
              ),
          ],
        ),
        if (n.muted.isNotEmpty)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${context.t(InvestCommon.newsMuted)} ${n.muted.join(', ')}',
                key: const ValueKey('news-muted'),
                style: small,
              ),
              if (widget.openPlan != null)
                TextButton(
                  key: const ValueKey('news-manage'),
                  onPressed: widget.openPlan,
                  child: Text(context.t(S.newsManage)),
                ),
            ],
          ),
      ],
    );
  }
}

String _dayLabel(BuildContext context, NewsDay day) => switch (day.when) {
  'today' => context.t(InvestCommon.newsToday),
  'yesterday' => context.t(InvestCommon.newsYesterday),
  'undated' => context.t(InvestCommon.newsUndated),
  _ => formatDay(day.day ?? '', french: context.isFrench),
};

/// How long ago, in the web's words (`formatAgo`); none for a time that
/// does not parse or is in the future.
String? newsAgo(BuildContext context, String? at, {DateTime? now}) {
  final t = at == null ? null : DateTime.tryParse(at);
  if (t == null) return null;
  final d = (now ?? DateTime.now()).toUtc().difference(t.toUtc());
  if (d.isNegative) return null;
  final m = d.inMinutes;
  if (m < 1) return context.t(InvestNews.agoNow);
  if (m < 60) return context.tf(InvestNews.agoMinutes, {'n': '$m'});
  if (d.inHours < 24) return context.tf(InvestNews.agoHours, {'n': '${d.inHours}'});
  return context.tf(InvestNews.agoDays, {'n': '${d.inDays}'});
}

const _kinds = {
  'event': InvestCommon.newsKindEvent,
  'view': InvestCommon.newsKindView,
  'move': InvestCommon.newsKindMove,
  'filing': InvestCommon.newsKindFiling,
};

class _Row extends StatelessWidget {
  const _Row({required this.headline, required this.onMute});
  final Headline headline;
  final ValueChanged<String> onMute;

  Future<void> _open() async {
    final url = headline.url;
    if (url == null) return;
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final h = headline;
    final kind = _kinds[h.kind];
    final ago = newsAgo(context, h.publishedAt);
    final meta = TextStyle(color: t.text3, fontSize: TypeScale.label);
    final source = h.source;
    return Padding(
      key: ValueKey('headline-${h.id}'),
      padding: const EdgeInsets.only(top: Space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: InkWell(
              onTap: h.url == null ? null : _open,
              borderRadius: BorderRadius.circular(Radii.control),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      h.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.text1, height: 1.35),
                    ),
                    const SizedBox(height: Space.xs),
                    Wrap(
                      spacing: Space.sm,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (kind != null)
                          Text(
                            context.t(kind),
                            style: meta.copyWith(color: t.text2, fontWeight: FontWeight.w500),
                          ),
                        if (h.symbol != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 1),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(Radii.pill),
                              border: Border.all(color: t.line),
                            ),
                            child: Text(h.symbol!, style: meta.copyWith(color: t.text2)),
                          ),
                        if (source != null) Text(source, style: meta),
                        if (h.url != null)
                          ExcludeSemantics(
                            child: Icon(LucideIcons.externalLink, size: 12, color: t.text3),
                          ),
                        if (ago != null) Text(ago, style: meta),
                        if (h.viaTheme != null)
                          Text(
                            context.tf(InvestCommon.newsViaTheme, {'theme': h.viaTheme!}),
                            style: meta,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (source != null)
            PopupMenuButton<String>(
              key: ValueKey('headline-menu-${h.id}'),
              tooltip: context.t(InvestCommon.newsRowMore),
              icon: Icon(LucideIcons.ellipsis, size: 18, color: t.text3),
              onSelected: onMute,
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: source,
                  child: Row(
                    children: [
                      const Icon(LucideIcons.eyeOff, size: 16),
                      const SizedBox(width: Space.sm),
                      Flexible(child: Text(context.tf(InvestCommon.newsMute, {'source': source}))),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Your plan's muted sources: each with a way back, a way to mute one by
/// name, and the paywall choice for this device.
class MutedSources extends StatefulWidget {
  const MutedSources({super.key, required this.book});
  final Book book;

  @override
  State<MutedSources> createState() => _MutedSourcesState();
}

class _MutedSourcesState extends State<MutedSources> {
  final _field = TextEditingController();
  bool _adding = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _write(Future<void> Function() call, {Msg? done, String? name}) async {
    try {
      await call();
      Feel.commit();
      if (!mounted || done == null) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tf(done, {'name': name ?? ''}))));
    } on Failure catch (f) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
    }
  }

  Future<void> _add() async {
    final name = _field.text.trim();
    if (name.isEmpty) return;
    await _write(() => widget.book.muteNewsSource(name));
    if (!mounted) return;
    _field.clear();
    setState(() => _adding = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final book = widget.book;
    final news = book.headlines;
    final muted = news?.muted ?? const <String>[];
    return Column(
      key: const ValueKey('muted-sources'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            context.t(InvestNews.mutes),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: Space.sm),
        if (muted.isEmpty)
          Text(context.t(InvestNews.noMutes), style: TextStyle(color: t.text3))
        else
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final s in muted)
                InputChip(
                  key: ValueKey('muted-$s'),
                  label: Text(s),
                  deleteButtonTooltipMessage: '${context.t(InvestCommon.remove)} $s',
                  onDeleted: () =>
                      _write(() => book.unmuteNewsSource(s), done: InvestNews.muteRemoved, name: s),
                ),
            ],
          ),
        const SizedBox(height: Space.sm),
        if (_adding)
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('mute-field'),
                  controller: _field,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _add(),
                  decoration: InputDecoration(labelText: context.t(InvestNews.muteInput)),
                ),
              ),
              const SizedBox(width: Space.sm),
              FilledButton(
                key: const ValueKey('mute-save'),
                onPressed: _add,
                child: Text(context.t(InvestNews.addMute)),
              ),
            ],
          )
        else
          TextButton.icon(
            key: const ValueKey('mute-add'),
            onPressed: () => setState(() => _adding = true),
            icon: const Icon(LucideIcons.eyeOff, size: 16),
            label: Text(context.t(InvestNews.addMute)),
          ),
        const SizedBox(height: Space.sm),
        SwitchListTile.adaptive(
          key: const ValueKey('show-paywalled'),
          contentPadding: EdgeInsets.zero,
          value: news?.showPaywalled ?? false,
          onChanged: news == null
              ? null
              : (v) {
                  Feel.selection();
                  _write(() => book.setShowPaywalled(v));
                },
          title: Text(context.t(S.newsShowPaywalled)),
          subtitle: Text(context.t(S.newsShowPaywalledHint)),
        ),
      ],
    );
  }
}
