// The assistant's rules for a build without the core: the testing builds'
// stand-ins (Ops, Press, Sentinel on the web) and the apps' test fakes.
// The real rules are the core's (`agent.rs`); this keeps the same levels,
// ceilings and states, as far as a build with no core needs them: a look
// proposes what the app found, each proposal waits for a person, and
// nothing here runs on its own.

import 'package:dutiva_bridge/dutiva_bridge.dart'
    show AgentCap, AgentProposal, AgentRun, AgentSettings, Failure, FailureKind;

/// What an app found that its assistant could propose.
class AgentCandidate {
  const AgentCandidate({
    required this.kind,
    required this.action,
    required this.dedupe,
    required this.subject,
    this.args = const [],
  });

  /// One of the core's kinds (`record`, `remind`, ...).
  final String kind;
  final String action;

  /// No second proposal while one with this key waits, is done or was
  /// declined.
  final String dedupe;
  final List<String> subject;
  final List<String> args;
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

  final _proposals = <String, AgentProposal>{};
  final _keys = <String, String>{};
  int _ids = 0;

  AgentSettings settings() => AgentSettings(
    level: level,
    chosen: chosen,
    paused: paused,
    act: const [],
    dailyMax: 25,
    orgCaps: orgCaps,
  );

  AgentProposal _as(AgentProposal p, String state, {String? by}) => AgentProposal(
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
    undoable: false,
  );

  void _withdraw(bool Function(AgentProposal p) which) {
    for (final p in pending().where(which)) {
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
      final known = _keys[c.dedupe];
      if (known != null && _proposals[known]?.state != 'withdrawn') continue;
      final id = 'p-${++_ids}';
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
      );
      proposed++;
    }
    return AgentRun(proposed: proposed, done: 0, expired: 0);
  }

  /// What waits, oldest first.
  List<AgentProposal> pending() => [
    for (final p in _proposals.values)
      if (p.state == 'pending') p,
  ];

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
  /// `failed`, as the core keeps it.
  Future<AgentProposal> approve(String id, Future<void> Function(AgentProposal p) apply) async {
    final p = _pending(id);
    try {
      await apply(p);
    } on Failure {
      return _proposals[id] = _as(p, 'failed', by: 'person');
    }
    return _proposals[id] = _as(p, 'done', by: 'person');
  }

  /// Declines it: [hook] for what the app does on a no (a review-queue item
  /// is dismissed), then it is not proposed again.
  Future<AgentProposal> decline(String id, [Future<void> Function(AgentProposal p)? hook]) async {
    final p = _pending(id);
    await hook?.call(p);
    return _proposals[id] = _as(p, 'declined', by: 'person');
  }

  /// Nothing the stand-in applies can be taken back.
  Future<AgentProposal> undo(String id) async =>
      throw const Failure(kind: FailureKind.rejected, code: 'cannot_undo');
}
