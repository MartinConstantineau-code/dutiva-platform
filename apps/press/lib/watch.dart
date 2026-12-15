// Signal's watch (SURFACES.md): search keywords whose rank a person checks,
// AI-answer prompts with a person's spot-checks kept apart from the sweep's,
// and the feeds the sweep reads for coverage.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

/// A keyword's last rank and its change, in words.
String rankWords(BuildContext context, PressKeyword k) {
  if (k.checkedAt == null) return context.t(PressSearch.unchecked);
  final now = k.position;
  final before = k.previousPosition;
  final rank = now == null
      ? context.t(PressSearch.notRanked)
      : context.tf(PressSearch.rank, {'n': '$now'});
  if (now == null || before == null) return rank;
  final change = switch (now.compareTo(before)) {
    < 0 => context.tf(PressSearch.up, {'n': '${before - now}'}),
    > 0 => context.tf(PressSearch.down, {'n': '${now - before}'}),
    _ => context.t(PressSearch.same),
  };
  return '$rank, $change';
}

class SearchCard extends StatelessWidget {
  const SearchCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    return PressCard(
      title: context.t(PressSearch.title),
      trailing: IconButton(
        key: const ValueKey('new-keyword'),
        tooltip: context.t(PressSearch.newOne),
        icon: const Icon(LucideIcons.plus),
        onPressed: () => open(context, KeywordForm(workspace: w)),
      ),
      children: [
        if (w.keywords.isEmpty) Quiet(context.t(PressSearch.empty)),
        for (final k in w.keywords)
          RecordTile(
            key: ValueKey('keyword-${k.id}'),
            title: k.keyword,
            subtitle: rankWords(context, k),
            pending: k.pendingSync,
            error: k.syncError,
            workspace: w,
            kind: 'keyword',
            id: k.id,
            onTap: () => open(context, KeywordForm(workspace: w, keyword: k)),
          ),
      ],
    );
  }
}

class KeywordForm extends StatefulWidget {
  const KeywordForm({super.key, required this.workspace, this.keyword});
  final Workspace workspace;
  final PressKeyword? keyword;

  @override
  State<KeywordForm> createState() => _KeywordFormState();
}

class _KeywordFormState extends State<KeywordForm> {
  late PressKeyword? k = widget.keyword;
  late final _keyword = TextEditingController(text: k?.keyword);
  late final _target = TextEditingController(text: k?.targetUrl);
  final _position = TextEditingController();
  Msg? _error;

  @override
  void dispose() {
    for (final t in [_keyword, _target, _position]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveKeyword(
        PressKeyword(
          id: k?.id ?? '',
          keyword: _keyword.text,
          targetUrl: _target.text,
          position: k?.position,
          previousPosition: k?.previousPosition,
          checkedAt: k?.checkedAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await widget.workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  Future<void> _check({required bool ranked}) async {
    final id = k?.id;
    if (id == null) return;
    final position = ranked ? int.tryParse(_position.text.trim()) : null;
    if (ranked && position == null) {
      setState(() => _error = PressRules.codes['bad_position']);
      return;
    }
    try {
      await widget.workspace.core.checkKeyword(id, position);
      Feel.commit();
      await widget.workspace.changed();
      if (!mounted) return;
      setState(() {
        _error = null;
        _position.clear();
        k = widget.workspace.keywords.where((x) => x.id == id).firstOrNull ?? k;
      });
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => PressScreen(
    title: k?.keyword ?? context.t(PressSearch.newOne),
    actions: [
      if (k case final x?) DeleteAction(workspace: widget.workspace, kind: 'keyword', id: x.id),
    ],
    children: [
      Field('keyword-keyword', PressSearch.keyword, _keyword),
      Field('keyword-target', PressSearch.target, _target, type: TextInputType.url),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('keyword-save'),
        onPressed: _save,
        child: Text(context.t(PressCommon.save)),
      ),
      if (k case final kw?) ...[
        const SizedBox(height: Space.lg),
        PressCard(
          title: context.t(PressSearch.check),
          children: [
            Text(rankWords(context, kw), key: const ValueKey('keyword-rank')),
            const SizedBox(height: Space.sm),
            Quiet(context.t(PressSearch.how)),
            const SizedBox(height: Space.md),
            Field('keyword-position', PressSearch.position, _position, type: TextInputType.number),
            FilledButton.tonal(
              key: const ValueKey('keyword-check'),
              onPressed: () => _check(ranked: true),
              child: Text(context.t(PressSearch.check)),
            ),
            const SizedBox(height: Space.sm),
            OutlinedButton(
              key: const ValueKey('keyword-not-ranked'),
              onPressed: () => _check(ranked: false),
              child: Text(context.t(PressSearch.notRanked)),
            ),
          ],
        ),
      ],
    ],
  );
}

class AnswersCard extends StatelessWidget {
  const AnswersCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    return PressCard(
      title: context.t(PressAnswers.title),
      trailing: IconButton(
        key: const ValueKey('new-prompt'),
        tooltip: context.t(PressAnswers.newOne),
        icon: const Icon(LucideIcons.plus),
        onPressed: () => open(context, PromptForm(workspace: w)),
      ),
      children: [
        Quiet(context.t(PressAnswers.hedge)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('ask-prompts'),
            icon: const Icon(LucideIcons.sparkles),
            onPressed: () async {
              final lang = context.isFrench ? 'fr' : 'en';
              final ok = await withPaige(context, () async {
                await w.core.proposePrompts(lang);
                return true;
              });
              if (ok == true && context.mounted) {
                say(context, PressHelp.proposed);
                await w.sync();
              }
            },
            label: Text(context.t(PressHelp.askPrompts)),
          ),
        ),
        const SizedBox(height: Space.sm),
        if (w.geoPrompts.isEmpty) Quiet(context.t(PressAnswers.empty)),
        for (final p in w.geoPrompts)
          RecordTile(
            key: ValueKey('prompt-${p.id}'),
            title: p.prompt,
            subtitle: [
              context.t(PressAnswers.engines[p.engine] ?? PressAnswers.engines['other']!),
              context.t(PressAnswers.results[p.result] ?? PressAnswers.results['unchecked']!),
              if (p.checkedAt != null)
                context.t(p.checkedVia == 'auto' ? PressAnswers.bySweep : PressAnswers.byYou),
            ].join(' · '),
            pending: p.pendingSync,
            error: p.syncError,
            workspace: w,
            kind: 'geo_prompt',
            id: p.id,
            onTap: () => open(context, PromptForm(workspace: w, prompt: p)),
          ),
      ],
    );
  }
}

class PromptForm extends StatefulWidget {
  const PromptForm({super.key, required this.workspace, this.prompt});
  final Workspace workspace;
  final PressGeoPrompt? prompt;

  @override
  State<PromptForm> createState() => _PromptFormState();
}

class _PromptFormState extends State<PromptForm> {
  late PressGeoPrompt? p = widget.prompt;
  late final _prompt = TextEditingController(text: p?.prompt);
  late final _note = TextEditingController(text: p?.checkedVia == 'auto' ? '' : p?.note);
  late String _engine = p?.engine.isNotEmpty == true ? p!.engine : 'chatgpt';
  String? _result;
  Msg? _error;

  @override
  void dispose() {
    _prompt.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveGeoPrompt(
        PressGeoPrompt(
          id: p?.id ?? '',
          prompt: _prompt.text,
          engine: _engine,
          result: p?.result ?? 'unchecked',
          note: p?.note ?? '',
          noteSource: p?.noteSource ?? 'manual',
          checkedAt: p?.checkedAt,
          checkedVia: p?.checkedVia ?? 'manual',
          pendingSync: false,
        ),
      );
      Feel.commit();
      await widget.workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  Future<void> _check() async {
    final id = p?.id;
    final result = _result;
    if (id == null || result == null) return;
    try {
      await widget.workspace.core.checkGeoPrompt(id, result, _note.text);
      Feel.commit();
      await widget.workspace.changed();
      if (!mounted) return;
      setState(() {
        _error = null;
        p = widget.workspace.geoPrompts.where((x) => x.id == id).firstOrNull ?? p;
      });
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => PressScreen(
    title: p?.prompt ?? context.t(PressAnswers.newOne),
    actions: [
      if (p case final x?) DeleteAction(workspace: widget.workspace, kind: 'geo_prompt', id: x.id),
    ],
    children: [
      Field('prompt-prompt', PressAnswers.prompt, _prompt, lines: 2),
      Choice(
        'prompt-engine',
        PressAnswers.engine,
        _engine,
        PressAnswers.engines,
        (v) => setState(() => _engine = v ?? 'chatgpt'),
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('prompt-save'),
        onPressed: _save,
        child: Text(context.t(PressCommon.save)),
      ),
      if (p case final gp?) ...[
        const SizedBox(height: Space.lg),
        PressCard(
          title: context.t(PressAnswers.check),
          children: [
            Text(
              [
                context.t(PressAnswers.results[gp.result] ?? PressAnswers.results['unchecked']!),
                if (gp.checkedAt != null)
                  context.t(gp.checkedVia == 'auto' ? PressAnswers.bySweep : PressAnswers.byYou),
              ].join(' · '),
              key: const ValueKey('prompt-result'),
            ),
            if (gp.note.isNotEmpty) Quiet(gp.note),
            const SizedBox(height: Space.md),
            Choice('prompt-check-result', PressAnswers.result, _result, {
              for (final r in ['cited', 'mentioned', 'absent']) r: PressAnswers.results[r]!,
            }, (v) => setState(() => _result = v)),
            Field('prompt-check-note', PressAnswers.note, _note, lines: 2),
            FilledButton.tonal(
              key: const ValueKey('prompt-check'),
              onPressed: _result == null ? null : _check,
              child: Text(context.t(PressAnswers.check)),
            ),
          ],
        ),
      ],
    ],
  );
}

class FeedsCard extends StatelessWidget {
  const FeedsCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    final fr = context.isFrench;
    return PressCard(
      title: context.t(PressFeeds.title),
      trailing: IconButton(
        key: const ValueKey('new-feed'),
        tooltip: context.t(PressFeeds.newOne),
        icon: const Icon(LucideIcons.plus),
        onPressed: () => open(context, FeedForm(workspace: w)),
      ),
      children: [
        if (w.feeds.isEmpty) Quiet(context.t(PressFeeds.empty)),
        for (final f in w.feeds)
          RecordTile(
            key: ValueKey('feed-${f.id}'),
            title: f.label.isEmpty ? f.url : f.label,
            subtitle: f.lastSyncedAt == null
                ? context.t(PressFeeds.neverRead)
                : context.tf(PressFeeds.lastRead, {
                    'when': formatDay(f.lastSyncedAt!, french: fr),
                    'n': '${f.lastItemCount ?? 0}',
                  }),
            pending: f.pendingSync,
            error: f.syncError,
            workspace: w,
            kind: 'feed',
            id: f.id,
            onTap: () => open(context, FeedForm(workspace: w, feed: f)),
          ),
      ],
    );
  }
}

class FeedForm extends StatefulWidget {
  const FeedForm({super.key, required this.workspace, this.feed});
  final Workspace workspace;
  final PressFeed? feed;

  @override
  State<FeedForm> createState() => _FeedFormState();
}

class _FeedFormState extends State<FeedForm> {
  late final f = widget.feed;
  late final _url = TextEditingController(text: f?.url);
  late final _label = TextEditingController(text: f?.label);
  Msg? _error;

  @override
  void dispose() {
    _url.dispose();
    _label.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveFeed(
        PressFeed(
          id: f?.id ?? '',
          url: _url.text,
          label: _label.text,
          lastSyncedAt: f?.lastSyncedAt,
          lastItemCount: f?.lastItemCount,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await widget.workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => PressScreen(
    title: f == null ? context.t(PressFeeds.newOne) : (f!.label.isEmpty ? f!.url : f!.label),
    actions: [
      if (f case final x?) DeleteAction(workspace: widget.workspace, kind: 'feed', id: x.id),
    ],
    children: [
      Field('feed-url', PressFeeds.url, _url, type: TextInputType.url),
      Field('feed-label', PressFeeds.label, _label),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('feed-save'),
        onPressed: _save,
        child: Text(context.t(PressCommon.save)),
      ),
    ],
  );
}
