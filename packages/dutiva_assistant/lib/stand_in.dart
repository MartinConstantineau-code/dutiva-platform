// The assistant's rules for a build without the core: the testing builds'
// stand-ins (Ops, Press, Sentinel on the web) and the apps' test fakes.
// The real rules are the core's (`agent.rs`); this keeps the same levels,
// ceilings and states, as far as a build with no core needs them: a look
// proposes what the app found, each proposal waits for a person, and
// nothing here runs on its own.

import 'package:dutiva_bridge/dutiva_bridge.dart'
    show AgentCap, AgentProposal, AgentRun, AgentSettings, AgentStep, Failure, FailureKind;

/// What an app found that its assistant could propose.
class AgentCandidate {
  const AgentCandidate({
    required this.kind,
    required this.action,
    required this.dedupe,
    required this.subject,
    this.args = const [],
    this.steps = const [],
    this.id,
  });

  /// One of the core's kinds (`record`, `remind`, ...).
  final String kind;
  final String action;

  /// No second proposal while one with this key waits, is done or was
  /// declined.
  final String dedupe;
  final List<String> subject;
  final List<String> args;

  /// A grouped proposal's steps, approved together.
  final List<AgentStep> steps;

  /// The stand-in's id, when a test needs one stable across runs.
  final String? id;
}

/// The highest a kind may go, as the core's `ceiling`.
const agentCeilings = {
  'read': 'act',
  'organize': 'act',
  'remind': 'act',
  'draft': 'act',
  'record': 'prepare',
  'send': 'prepare',
  'money': 'prepare',
  'verdict': 'suggest',
};

const _order = ['off', 'suggest', 'prepare', 'act'];

/// The person's choices and the proposals, in memory.
class AgentStandIn {
  AgentStandIn({String Function()? now})
    : _now = now ?? (() => DateTime.now().toUtc().toIso8601String());

  final String Function() _now;
  String level = 'suggest';
  bool chosen = false;
  bool paused = false;

  /// The organization's ceiling, as the core lists it.
  List<AgentCap> orgCaps = const [];

  /// The kinds let run without asking. The stand-in records the choice;
  /// what it finds still waits (it has nothing of a kind that may act).
  List<String> act = const [];

  /// The kinds asked for fewer of, and the weekly look's day (the
  /// stand-in keeps the choice; it runs no weekly look).
  List<AgentStep> muted = const [];
  int? weeklyDay;

  /// The app's own rule for whether what [p] did can still be taken back,
  /// and what taking it back does. The core owns these rules in a real app.
  bool Function(AgentProposal p)? canUndo;
  Future<void> Function(AgentProposal p)? takeBack;

  final _proposals = <String, AgentProposal>{};
  final _keys = <String, String>{};
  final _undo = <String, Future<void> Function(AgentProposal p)>{};
  int _ids = 0;

  AgentSettings settings() => AgentSettings(
    level: level,
    chosen: chosen,
    paused: paused,
    act: act,
    dailyMax: 25,
    orgCaps: orgCaps,
    muted: muted,
    weeklyDay: weeklyDay,
    weeklyFound: 0,
  );

  AgentProposal _as(
    AgentProposal p,
    String state, {
    String? by,
    String? laterUntil,
    bool undoable = false,
  }) => AgentProposal(
    id: p.id,
    kind: p.kind,
    action: p.action,
    subject: p.subject,
    args: p.args,
    sources: p.sources,
    state: state,
    decidedBy: by ?? p.decidedBy,
    createdAt: p.createdAt,
    expiresAt: p.expiresAt,
    decidedAt: state == 'pending' ? null : _now(),
    undoable: undoable,
    origin: p.origin,
    laterUntil: laterUntil ?? p.laterUntil,
    steps: p.steps,
  );

  void _withdraw(bool Function(AgentProposal p) which) {
    for (final p in _proposals.values.where((p) => p.state == 'pending' && which(p)).toList()) {
      _proposals[p.id] = _as(p, 'withdrawn');
    }
  }

  /// Leaving `prepare` withdraws what waits.
  AgentSettings setLevel(String to) {
    level = to;
    chosen = true;
    if (to != 'prepare') _withdraw((_) => true);
    return settings();
  }

  /// Lets [kind] run without asking, or stops it: only a kind whose
  /// ceiling is `act`, and that the organization leaves at `act`.
  AgentSettings setAct(String kind, bool on) {
    if (on && agentCeilings[kind] != 'act') {
      throw const Failure(kind: FailureKind.rejected, code: 'above_ceiling');
    }
    if (on && _cap(kind) != 'act') {
      throw const Failure(kind: FailureKind.rejected, code: 'org_ceiling');
    }
    act = [...act.where((k) => k != kind), if (on) kind];
    return settings();
  }

  AgentSettings setPaused(bool on) {
    paused = on;
    return settings();
  }

  String _cap(String kind) =>
      orgCaps.where((c) => c.kind == kind).map((c) => c.level).firstOrNull ?? 'act';

  /// A look: asked ("Look now") at `suggest` or above, any kind the
  /// organization leaves on; unasked, only at `prepare` and not paused,
  /// and only kinds that reach `prepare`.
  AgentRun look(Iterable<AgentCandidate> found, {required bool asked}) {
    final looks = asked ? level != 'off' : !paused && level == 'prepare';
    if (!looks) return const AgentRun(proposed: 0, done: 0, expired: 0);
    _withdraw((p) => _cap(p.kind) == 'off');
    var proposed = 0;
    for (final c in found) {
      final ceiling = agentCeilings[c.kind];
      if (ceiling == null) continue;
      final top =
          _order[[
            _order.indexOf(ceiling),
            _order.indexOf(_cap(c.kind)),
          ].reduce((a, b) => a < b ? a : b)];
      final proposes = asked ? top != 'off' : _order.indexOf(top) >= _order.indexOf('prepare');
      if (!proposes) continue;
      if (muted.any((m) => m.action == c.action)) continue;
      final known = _keys[c.dedupe];
      if (known != null && _proposals[known]?.state != 'withdrawn') continue;
      final id = c.id ?? 'p-${++_ids}';
      _keys[c.dedupe] = id;
      _proposals[id] = AgentProposal(
        id: id,
        kind: c.kind,
        action: c.action,
        subject: c.subject,
        args: c.args,
        sources: c.subject,
        state: 'pending',
        createdAt: _now(),
        expiresAt: _now(),
        undoable: false,
        origin: asked ? 'asked' : 'look',
        steps: c.steps,
      );
      proposed++;
    }
    return AgentRun(proposed: proposed, done: 0, expired: 0);
  }

  /// Files one straight from a conversation, as the core's chat queue does:
  /// no look, and the organization's ceiling still decides whether it may
  /// be proposed at all.
  AgentProposal? fileFromChat(AgentCandidate c) {
    final ceiling = agentCeilings[c.kind];
    if (ceiling == null || _cap(c.kind) == 'off' || level == 'off') return null;
    final id = c.id ?? 'p-${++_ids}';
    _keys[c.dedupe] = id;
    return _proposals[id] = AgentProposal(
      id: id,
      kind: c.kind,
      action: c.action,
      subject: c.subject,
      args: c.args,
      sources: const [],
      state: 'pending',
      createdAt: _now(),
      expiresAt: _now(),
      undoable: false,
      origin: 'chat',
      steps: c.steps,
    );
  }

  /// What waits, oldest first; one set aside ("Later") stays out of
  /// sight until its day.
  List<AgentProposal> pending() => [
    for (final p in _proposals.values)
      if (p.state == 'pending' && (p.laterUntil == null || p.laterUntil!.compareTo(_now()) <= 0)) p,
  ];

  /// "Fewer like this": declined, and its kind no longer proposed.
  Future<AgentSettings> mute(String id) async {
    final p = await decline(id);
    if (!muted.any((m) => m.action == p.action)) {
      muted = [...muted, AgentStep(action: p.action, args: p.args)];
    }
    _withdraw((x) => x.action == p.action);
    return settings();
  }

  AgentSettings unmute(String action) {
    muted = [
      for (final m in muted)
        if (m.action != action) m,
    ];
    return settings();
  }

  AgentSettings setWeekly(int? day) {
    if (day != null && (day < 1 || day > 7)) {
      throw const Failure(kind: FailureKind.rejected, code: 'out_of_range');
    }
    weeklyDay = day;
    return settings();
  }

  /// "Later": three days out of sight, as the core's `LATER_DAYS`.
  AgentProposal later(String id) {
    final p = _pending(id);
    final until = DateTime.parse(_now()).add(const Duration(days: 3)).toUtc().toIso8601String();
    return _proposals[id] = _as(p, 'pending', laterUntil: until);
  }

  /// What became of each decided one, newest first.
  List<AgentProposal> log(int limit) =>
      _proposals.values.where((p) => p.state != 'pending').toList().reversed.take(limit).toList();

  AgentProposal _pending(String id) {
    final p = _proposals[id];
    if (p == null || p.state != 'pending') {
      throw const Failure(kind: FailureKind.rejected, code: 'not_pending');
    }
    if (_cap(p.kind) == 'off') {
      throw const Failure(kind: FailureKind.rejected, code: 'org_ceiling');
    }
    return p;
  }

  /// Applies it through [apply] (the app's own rules); a refusal leaves it
  /// `failed`, as the core keeps it. [undo] is the app's own way back, kept
  /// only when [canUndo] says this one can be taken back.
  Future<AgentProposal> approve(
    String id,
    Future<void> Function(AgentProposal p) apply, {
    Future<void> Function(AgentProposal p)? undo,
    bool Function(AgentProposal p)? canUndo,
    String by = 'person',
  }) async {
    final p = _pending(id);
    try {
      await apply(p);
    } on Failure {
      return _proposals[id] = _as(p, 'failed', by: by);
    }
    final back = undo ?? takeBack;
    final rule = canUndo ?? this.canUndo;
    final reversible = back != null && (rule?.call(p) ?? undo != null);
    if (reversible) _undo[id] = back;
    return _proposals[id] = _as(p, 'done', by: by, undoable: reversible);
  }

  /// Declines it: [hook] for what the app does on a no (a review-queue item
  /// is dismissed), then it is not proposed again.
  Future<AgentProposal> decline(String id, [Future<void> Function(AgentProposal p)? hook]) async {
    final p = _pending(id);
    await hook?.call(p);
    return _proposals[id] = _as(p, 'declined', by: 'person');
  }

  /// Takes back what [approve] kept a way back for, while the app's own
  /// rule ([canUndo] on the stand-in, when set) still allows it.
  Future<AgentProposal> undo(String id) async {
    final p = _proposals[id];
    if (p == null || p.state != 'done') {
      throw const Failure(kind: FailureKind.rejected, code: 'not_done');
    }
    final back = _undo[id];
    if (back == null || canUndo?.call(p) == false) {
      throw const Failure(kind: FailureKind.rejected, code: 'cannot_undo');
    }
    await back(p);
    _undo.remove(id);
    return _proposals[id] = _as(p, 'undone', by: p.decidedBy);
  }
}
