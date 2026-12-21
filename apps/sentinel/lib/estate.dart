// Estate (ADR-0024, decision 3): the register, proving ownership, probe
// policies, checks, the watch list and imported scans. The core puts every
// identifier in its canonical form and says who may widen a policy or turn
// on a probing check; the server alone writes `verified` and the address
// proofs, and its gate decides at run time.

import 'dart:typed_data';

import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'vigil.dart';
import 'workspace.dart';

final _emptyParams = SentinelCheckParams(
  assert_: '',
  expected: [],
  issuerChanged: false,
  requireHeaders: [],
  httpsRedirect: false,
  noServerLeak: false,
  forbiddenPaths: [],
  allowedPorts: Uint32List(0),
  minSeverity: '',
  kevOnly: false,
  ecosystems: [],
  claims: [],
);

class EstateScreen extends StatefulWidget {
  const EstateScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<EstateScreen> createState() => _EstateScreenState();
}

class _EstateScreenState extends State<EstateScreen> {
  bool _archived = false;

  Future<void> _import() async {
    final w = widget.workspace;
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'nmap XML', extensions: ['xml']),
      ],
    );
    if (file == null || !mounted) return;
    final text = await file.readAsString();
    if (!mounted) return;
    try {
      final r = await w.core.importReport(file.name, text);
      Feel.commit();
      await w.changed();
      if (!mounted) return;
      final m = r.status == 'ok' ? SentinelEstate.imported : SentinelEstate.importFailed;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tf(m, {
              'hosts': '${r.hosts}',
              'ports': '${r.ports}',
              'findings': '${r.findings}',
              'why': r.errors.join('; '),
            }),
          ),
        ),
      );
    } on Failure catch (f) {
      if (mounted) say(context, failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final w = widget.workspace;
      final assets = [
        for (final a in w.assets)
          if (_archived || a.archivedAt == null) a,
      ];
      return SentinelPage(
        actions: [VigilButton(workspace: widget.workspace)],
        title: context.t(SentinelCommon.estate),
        children: [
          Quiet(context.t(SentinelEstate.intro)),
          const SizedBox(height: Space.md),
          SentinelCard(
            title: context.t(SentinelEstate.assets),
            trailing: IconButton(
              key: const ValueKey('add-asset'),
              tooltip: context.t(SentinelEstate.addAsset),
              icon: const Icon(LucideIcons.plus),
              onPressed: () => open(context, AssetForm(workspace: w)),
            ),
            children: [
              if (w.assets.isEmpty)
                Quiet(context.t(SentinelEstate.empty))
              else ...[
                for (final a in assets) _AssetTile(workspace: w, asset: a),
                if (w.assets.any((a) => a.archivedAt != null))
                  Toggle(
                    'show-archived',
                    SentinelEstate.showArchived,
                    _archived,
                    (v) => setState(() => _archived = v),
                  ),
              ],
            ],
          ),
          SentinelCard(
            title: context.t(SentinelEstate.checks),
            trailing: IconButton(
              key: const ValueKey('add-check'),
              tooltip: context.t(SentinelEstate.addCheck),
              icon: const Icon(LucideIcons.plus),
              onPressed: () => open(context, CheckForm(workspace: w)),
            ),
            children: [
              if (w.checks.isEmpty) Quiet(context.t(SentinelEstate.checksEmpty)),
              for (final c in w.checks)
                RecordTile(
                  key: ValueKey('check-${c.id}'),
                  title: c.title,
                  subtitle: [
                    context.t(SentinelEstate.checkKinds[c.kind] ?? SentinelCommon.none),
                    context.t(c.enabled ? SentinelEstate.enabled : SentinelEstate.off),
                    if (c.lastEvaluatedAt case final at?)
                      context.tf(SentinelEstate.lastRun, {'when': when(context, at)})
                    else
                      context.t(SentinelEstate.neverRun),
                  ].join(' · '),
                  pending: c.pendingSync,
                  error: c.syncError,
                  workspace: w,
                  kind: 'check',
                  id: c.id,
                  onTap: () => open(context, CheckForm(workspace: w, check: c)),
                ),
            ],
          ),
          SentinelCard(
            title: context.t(SentinelEstate.watchList),
            trailing: IconButton(
              key: const ValueKey('add-watch'),
              tooltip: context.t(SentinelEstate.addWatch),
              icon: const Icon(LucideIcons.plus),
              onPressed: () => open(context, _WatchForm(workspace: w)),
            ),
            children: [
              if (w.watchItems.isEmpty) Quiet(context.t(SentinelEstate.watchEmpty)),
              for (final i in w.watchItems)
                RecordTile(
                  key: ValueKey('watch-${i.id}'),
                  title: i.value,
                  subtitle: context.t(SentinelEstate.watchKinds[i.kind] ?? SentinelCommon.none),
                  pending: i.pendingSync,
                  error: i.syncError,
                  workspace: w,
                  kind: 'watch',
                  id: i.id,
                  trailing: DeleteButton(
                    onDelete: () => attempt(context, w, () => w.core.deleteWatchItem(i.id)),
                  ),
                  onTap: () {},
                ),
            ],
          ),
          SentinelCard(
            title: context.t(SentinelEstate.imports),
            children: [
              Quiet(context.t(SentinelEstate.importIntro)),
              const SizedBox(height: Space.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('import-scan'),
                  onPressed: _import,
                  icon: const Icon(LucideIcons.fileUp),
                  label: Text(context.t(SentinelEstate.importScan)),
                ),
              ),
              for (final i in w.imports)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(i.fileName),
                  subtitle: Text(
                    i.status == 'ok'
                        ? context.tf(SentinelEstate.imported, {
                            'hosts': '${i.hosts}',
                            'ports': '${i.ports}',
                            'findings': '${i.findings}',
                          })
                        : context.tf(SentinelEstate.importFailed, {'why': i.errors.join('; ')}),
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}

class _AssetTile extends StatelessWidget {
  const _AssetTile({required this.workspace, required this.asset});
  final Workspace workspace;
  final SentinelAsset asset;

  @override
  Widget build(BuildContext context) {
    final a = asset;
    return RecordTile(
      key: ValueKey('asset-${a.id}'),
      title: a.identifier,
      subtitle: [
        context.t(SentinelEstate.kinds[a.kind] ?? SentinelCommon.none),
        if (a.archivedAt != null) context.t(SentinelEstate.archived),
      ].join(' · '),
      leading: a.internal
          ? null
          : StatusChip(a.verification, SentinelEstate.verification[a.verification]!),
      pending: a.pendingSync,
      error: a.syncError,
      workspace: workspace,
      kind: 'asset',
      id: a.id,
      onTap: () => open(context, AssetScreen(workspace: workspace, id: a.id)),
    );
  }
}

class AssetScreen extends StatefulWidget {
  const AssetScreen({super.key, required this.workspace, required this.id});
  final Workspace workspace;
  final String id;

  @override
  State<AssetScreen> createState() => _AssetScreenState();
}

class _AssetScreenState extends State<AssetScreen> {
  SentinelChallenge? _challenge;
  List<SentinelAddressProof> _proofs = const [];
  List<SentinelProbeRun> _probes = const [];
  SentinelManagedEnrollmentStatus? _managed;
  SentinelManagedInvitation? _managedToken;
  Msg? _managedError;
  List<SentinelManagedPlan> _managedPlans = const [];
  Msg? _managedPlanError;
  int? _managedPlanCursorEpoch;
  String? _managedPlanCursorId;
  bool _managedPlansHaveMore = false;
  Msg? _result;
  bool _busy = false;
  bool _managedBusy = false;
  bool _managedPlanBusy = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final core = widget.workspace.core;
    final proofs = await core.addressProofs(widget.id);
    final probes = await core.probeRuns(assetId: widget.id);
    final open = (await core.verifications(widget.id)).where((v) => v.verifiedAt == null);
    SentinelManagedEnrollmentStatus? managed;
    Msg? managedError;
    SentinelManagedPlanPage? planPage;
    Msg? managedPlanError;
    if (_showsManaged) {
      try {
        managed = await core.managedEnrollmentStatus(widget.id);
      } on Failure catch (f) {
        managedError = failureWords(f);
      }
      try {
        planPage = await core.managedPlanPage(widget.id);
      } on Failure catch (f) {
        managedPlanError = failureWords(f);
      }
    }
    final token = _managedToken;
    final tokenSpent =
        token != null &&
        managed != null &&
        (managed.invitationState != 'outstanding' || managed.invitationId != token.id);
    if (!mounted) return;
    setState(() {
      _proofs = proofs;
      _probes = probes;
      _managed = managed;
      _managedError = managedError;
      _managedPlans = planPage?.rows ?? const [];
      _managedPlanError = managedPlanError;
      _managedPlanCursorEpoch = planPage?.nextBeforeCreatedAtEpochMicroseconds;
      _managedPlanCursorId = planPage?.nextBeforeId;
      _managedPlansHaveMore = planPage?.hasMore ?? false;
      if (tokenSpent) _managedToken = null;
      final v = open.firstOrNull;
      if (_challenge == null && v != null) {
        _challenge = SentinelChallenge(
          verificationId: v.id,
          token: v.token,
          recordName: v.method == 'dns_txt' ? '_sentinel-verify.${_asset?.identifier}' : null,
          recordValue: v.method == 'dns_txt' ? 'sentinel-verification=${v.token}' : null,
          filePath: v.method == 'file_challenge' ? '/.well-known/sentinel-verify.txt' : null,
          expiresAt: v.expiresAt,
        );
      }
    });
  }

  bool get _managedCapable {
    final kind = _asset?.kind;
    return widget.workspace.manages && (kind == 'host' || kind == 'device');
  }

  bool get _showsManaged {
    final asset = _asset;
    return _managedCapable && asset != null && !asset.pendingSync;
  }

  bool _archiveControlHidden(SentinelAsset asset) {
    if (!_managedCapable) return false;
    if (_managed?.offboarded ?? false) return true;
    // Unknown terminal state must not fail open into unarchive.
    return asset.archivedAt != null && _managed == null;
  }

  Future<void> _refreshManaged() async {
    if (_managedBusy) return;
    setState(() => _managedBusy = true);
    try {
      await _read();
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  Future<void> _startManaged() async {
    final core = widget.workspace.core;
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    if (!await confirm(
      context,
      SentinelEstate.managedStart,
      SentinelEstate.managedStartBody,
      SentinelEstate.managedStart,
      destructive: false,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _managedBusy = true);
    try {
      final invitation = await core.managedInvite(widget.id);
      Feel.commit();
      if (mounted) setState(() => _managedToken = invitation);
      await _read();
    } on Failure catch (f) {
      await _read();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  Future<void> _withdrawManaged() async {
    final core = widget.workspace.core;
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    final invitationId = _managed?.invitationId;
    if (invitationId == null ||
        !await confirm(
          context,
          SentinelEstate.managedCancel,
          SentinelEstate.managedCancelBody,
          SentinelEstate.managedCancel,
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _managedBusy = true);
    try {
      await core.withdrawManagedInvitation(widget.id, invitationId);
      Feel.commit();
      if (_managedToken?.id == invitationId && mounted) {
        setState(() => _managedToken = null);
      }
      await _read();
    } on Failure catch (f) {
      await _read();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  Future<void> _revokeManaged() async {
    final core = widget.workspace.core;
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    final enrollmentId = _managed?.enrollmentId;
    if (enrollmentId == null ||
        !await confirm(
          context,
          SentinelEstate.managedRevoke,
          SentinelEstate.managedRevokeBody,
          SentinelEstate.managedRevoke,
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _managedBusy = true);
    try {
      await core.revokeManagedEnrollment(widget.id, enrollmentId);
      Feel.commit();
      await _read();
    } on Failure catch (f) {
      await _read();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  Future<void> _offboardManaged() async {
    final w = widget.workspace;
    final core = w.core;
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    if (!await confirm(
      context,
      SentinelEstate.managedOffboard,
      SentinelEstate.managedOffboardBody,
      SentinelEstate.managedOffboard,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _managedBusy = true);
    try {
      await core.offboardManagedAsset(widget.id);
      Feel.commit();
      await w.changed();
      await _read();
    } on Failure catch (f) {
      await _read();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  Widget _managedStatusLine(Msg label, String state, String? expiresAt, Map<String, Msg> states) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(context.t(label))),
              StatusChip(state, states[state] ?? SentinelCommon.none),
            ],
          ),
          if (expiresAt case final at?)
            Quiet(context.tf(SentinelEstate.expires, {'when': whenExact(context, at)})),
        ],
      );

  Widget _managedCard() {
    final status = _managed;
    return SentinelCard(
      title: context.t(SentinelEstate.managedProtection),
      children: [
        Quiet(context.t(SentinelEstate.managedIntro)),
        if (_managedToken case final invitation?) ...[
          const SizedBox(height: Space.sm),
          Quiet(context.t(SentinelEstate.managedTokenOnce)),
          _copyRow('managed-token', SentinelEstate.managedInvitationSecret, invitation.token),
          if (status?.invitationId == invitation.id && status?.invitationExpiresAt != null)
            Quiet(
              context.tf(SentinelEstate.managedTokenExpires, {
                'when': whenExact(context, status!.invitationExpiresAt),
              }),
            ),
        ],
        if (_managedError case final error?) ...[
          const SizedBox(height: Space.sm),
          FormError(context.t(error)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('managed-check-again'),
              onPressed: _managedBusy ? null : _refreshManaged,
              child: Text(context.t(SentinelEstate.managedCheckAgain)),
            ),
          ),
        ] else if (status != null) ...[
          if (status.offboarded) ...[
            const SizedBox(height: Space.sm),
            Quiet(context.t(SentinelEstate.managedOffboarded)),
          ],
          const SizedBox(height: Space.sm),
          _managedStatusLine(
            SentinelEstate.managedEnrollment,
            status.enrollmentState,
            status.enrollmentExpiresAt,
            SentinelEstate.managedEnrollmentStates,
          ),
          const SizedBox(height: Space.sm),
          _managedStatusLine(
            SentinelEstate.managedInvitation,
            status.invitationState,
            status.invitationExpiresAt,
            SentinelEstate.managedInvitationStates,
          ),
          if (!status.enrollable) ...[
            const SizedBox(height: Space.sm),
            Quiet(context.t(SentinelEstate.managedNotEnrollable)),
          ],
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (status.enrollable &&
                  status.enrollmentState != 'active' &&
                  status.invitationState != 'outstanding')
                FilledButton.tonal(
                  key: const ValueKey('managed-start'),
                  onPressed: _managedBusy ? null : _startManaged,
                  child: Text(context.t(SentinelEstate.managedStart)),
                ),
              if (status.invitationId != null)
                OutlinedButton(
                  key: const ValueKey('managed-cancel'),
                  onPressed: _managedBusy ? null : _withdrawManaged,
                  child: Text(context.t(SentinelEstate.managedCancel)),
                ),
              if (status.enrollmentId != null)
                OutlinedButton(
                  key: const ValueKey('managed-revoke'),
                  onPressed: _managedBusy ? null : _revokeManaged,
                  child: Text(context.t(SentinelEstate.managedRevoke)),
                ),
              if (!status.offboarded || _asset?.archivedAt == null)
                OutlinedButton(
                  key: const ValueKey('managed-offboard'),
                  onPressed: _managedBusy ? null : _offboardManaged,
                  child: Text(context.t(SentinelEstate.managedOffboard)),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _loadEarlierManagedPlans() async {
    final epoch = _managedPlanCursorEpoch;
    final id = _managedPlanCursorId;
    if (_managedPlanBusy || epoch == null || id == null) return;
    final core = widget.workspace.core;
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    setState(() => _managedPlanBusy = true);
    try {
      final page = await core.managedPlanPage(widget.id, beforeEpoch: epoch, beforeId: id);
      if (!mounted) return;
      setState(() {
        final seen = _managedPlans.map((row) => row.planId).toSet();
        _managedPlans = [
          ..._managedPlans,
          for (final row in page.rows)
            if (!seen.contains(row.planId)) row,
        ];
        _managedPlanError = null;
        _managedPlanCursorEpoch = page.nextBeforeCreatedAtEpochMicroseconds;
        _managedPlanCursorId = page.nextBeforeId;
        _managedPlansHaveMore = page.hasMore;
      });
    } on Failure catch (f) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } finally {
      if (mounted) setState(() => _managedPlanBusy = false);
    }
  }

  String _epochWhen(int epoch) {
    final at = DateTime.fromMicrosecondsSinceEpoch(epoch, isUtc: true).toIso8601String();
    return whenExact(context, at);
  }

  Future<void> _approveManagedPlan(SentinelManagedPlan row) async {
    final core = widget.workspace.core;
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    if (!await confirm(
      context,
      SentinelEstate.managedPlanApprove,
      SentinelEstate.managedPlanApproveBody,
      SentinelEstate.managedPlanApprove,
      destructive: false,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _managedBusy = true);
    try {
      await core.approveManagedPlan(row);
      Feel.commit();
      await _read();
    } on Failure catch (f) {
      await _read();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  Future<void> _reserveManagedPlanReview(SentinelManagedPlan row) async {
    final core = widget.workspace.core;
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    if (!await confirm(
      context,
      SentinelEstate.managedPlanReserve,
      SentinelEstate.managedPlanReserveBody,
      SentinelEstate.managedPlanReserve,
      destructive: false,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _managedBusy = true);
    try {
      await core.reserveManagedPlanReview(row);
      Feel.commit();
      await _read();
    } on Failure catch (f) {
      await _read();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  Future<void> _withdrawManagedPlanApproval(SentinelManagedPlan row) async {
    final core = widget.workspace.core;
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    if (!await confirm(
      context,
      SentinelEstate.managedPlanWithdraw,
      SentinelEstate.managedPlanWithdrawBody,
      SentinelEstate.managedPlanWithdraw,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _managedBusy = true);
    try {
      await core.withdrawManagedPlanApproval(row);
      Feel.commit();
      await _read();
    } on Failure catch (f) {
      await _read();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  Widget _managedPlanTile(SentinelManagedPlan row) {
    final state = row.approvalWithdrawnAtEpochMicroseconds != null
        ? 'withdrawn'
        : row.approvalId != null
        ? 'approved'
        : 'pending';
    return Padding(
      key: ValueKey('managed-plan-${row.planId}'),
      padding: const EdgeInsets.only(top: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  context.tf(
                    row.operation == 'loopback_service_drop_rollback'
                        ? SentinelEstate.managedPlanFirewallRollbackOperation
                        : SentinelEstate.managedPlanFirewallOperation,
                    {'service': '${row.servicePort}', 'management': '${row.managementPort}'},
                  ),
                ),
              ),
              StatusChip(state, SentinelEstate.managedPlanStates[state]!),
            ],
          ),
          const SizedBox(height: Space.xs),
          Quiet(
            context.tf(SentinelEstate.managedPlanPolicy, {
              'capability': row.capability,
              'version': '${row.policyVersion}',
            }),
          ),
          Quiet('${context.t(SentinelEstate.managedPlanParameterFormat)}: ${row.parameterFormat}'),
          Quiet(
            context.tf(SentinelEstate.managedPlanCreated, {
              'when': _epochWhen(row.createdAtEpochMicroseconds),
            }),
          ),
          Quiet(
            context.tf(SentinelEstate.managedPlanExpires, {
              'when': _epochWhen(row.expiresAtEpochMicroseconds),
            }),
          ),
          Quiet(
            context.tf(SentinelEstate.managedPlanEnrollmentExpires, {
              'when': _epochWhen(row.enrollmentExpiresAtEpochMicroseconds),
            }),
          ),
          Quiet(
            context.tf(SentinelEstate.managedPlanGrantExpires, {
              'when': _epochWhen(row.grantExpiresAtEpochMicroseconds),
            }),
          ),
          if (row.approvalExpiresAtEpochMicroseconds case final at?)
            Quiet(context.tf(SentinelEstate.managedPlanApprovalExpires, {'when': _epochWhen(at)})),
          if (row.approvalWithdrawnAtEpochMicroseconds case final at?)
            Quiet(context.tf(SentinelEstate.managedPlanWithdrawnAt, {'when': _epochWhen(at)})),
          if (row.reviewReservedAtEpochMicroseconds case final at?)
            Quiet(context.tf(SentinelEstate.managedPlanReservedAt, {'when': _epochWhen(at)})),
          if (row.enrollmentRevokedAtEpochMicroseconds case final at?)
            Quiet(
              context.tf(SentinelEstate.managedPlanEnrollmentRevoked, {'when': _epochWhen(at)}),
            ),
          if (row.grantRevokedAtEpochMicroseconds case final at?)
            Quiet(context.tf(SentinelEstate.managedPlanGrantRevoked, {'when': _epochWhen(at)})),
          const SizedBox(height: Space.xs),
          if (state == 'pending')
            OutlinedButton(
              key: ValueKey('managed-plan-approve-${row.planId}'),
              onPressed: _managedBusy ? null : () => _approveManagedPlan(row),
              child: Text(context.t(SentinelEstate.managedPlanApprove)),
            )
          else if (state == 'approved') ...[
            if (row.reviewReservedAtEpochMicroseconds == null) ...[
              OutlinedButton(
                key: ValueKey('managed-plan-reserve-${row.planId}'),
                onPressed: _managedBusy ? null : () => _reserveManagedPlanReview(row),
                child: Text(context.t(SentinelEstate.managedPlanReserve)),
              ),
              const SizedBox(height: Space.xs),
            ],
            OutlinedButton(
              key: ValueKey('managed-plan-withdraw-${row.planId}'),
              onPressed: _managedBusy ? null : () => _withdrawManagedPlanApproval(row),
              child: Text(context.t(SentinelEstate.managedPlanWithdraw)),
            ),
          ],
          if (state != 'withdrawn') const SizedBox(height: Space.xs),
          Text(context.t(SentinelEstate.managedPlanId)),
          CopyableText(row.planId, style: Theme.of(context).textTheme.bodySmall),
          Text(context.t(SentinelEstate.managedPlanDigest)),
          CopyableText(row.parametersDigest, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _managedPlanCard() => SentinelCard(
    title: context.t(SentinelEstate.managedPlanReview),
    children: [
      Quiet(context.t(SentinelEstate.managedPlanReviewIntro)),
      if (_managedPlanError case final error?) ...[
        const SizedBox(height: Space.sm),
        FormError(context.t(error)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey('managed-plans-check-again'),
            onPressed: _managedBusy ? null : _refreshManaged,
            child: Text(context.t(SentinelEstate.managedCheckAgain)),
          ),
        ),
      ] else ...[
        if (_managedPlans.isEmpty) ...[
          const SizedBox(height: Space.sm),
          Quiet(context.t(SentinelEstate.managedPlanNone)),
        ],
        for (final row in _managedPlans) _managedPlanTile(row),
        if (_managedPlansHaveMore) ...[
          const SizedBox(height: Space.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: const ValueKey('managed-plans-more'),
              onPressed: _managedPlanBusy ? null : _loadEarlierManagedPlans,
              child: Text(context.t(SentinelEstate.managedPlanMore)),
            ),
          ),
        ],
      ],
    ],
  );

  SentinelAsset? get _asset => widget.workspace.asset(widget.id);

  Future<void> _start(String method) async {
    final w = widget.workspace;
    setState(() => _busy = true);
    try {
      final ch = await w.core.startVerification(widget.id, method);
      Feel.commit();
      await w.changed();
      if (mounted) setState(() => _challenge = ch);
    } on Failure catch (f) {
      if (mounted) say(context, failureWords(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    final w = widget.workspace;
    setState(() => _busy = true);
    try {
      final out = await w.core.checkVerification(widget.id);
      await w.changed();
      await _read();
      if (!mounted) return;
      setState(() {
        _result = out.verified
            ? SentinelEstate.proven
            : SentinelEstate.results[out.result] ?? SentinelCommon.failed;
      });
      if (out.verified) Feel.commit();
    } on Failure catch (f) {
      if (mounted) setState(() => _result = failureWords(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _copyRow(String key, Msg label, String value) => ListTile(
    key: ValueKey(key),
    contentPadding: EdgeInsets.zero,
    title: Text(context.t(label)),
    subtitle: CopyableText(value),
    trailing: IconButton(
      key: ValueKey('$key-copy'),
      icon: const Icon(LucideIcons.copy),
      tooltip: context.tf(SentinelCommon.copyWhat, {'what': context.t(label)}),
      onPressed: () async {
        try {
          await Clipboard.setData(ClipboardData(text: value));
        } on Object {
          if (mounted) say(context, SentinelCommon.failed);
          return;
        }
        if (!mounted) return;
        Feel.selection();
        say(context, SentinelCommon.copied);
      },
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final w = widget.workspace;
      final a = _asset;
      if (a == null) {
        return SentinelScreen(
          title: context.t(SentinelEstate.asset),
          children: [Quiet(context.t(SentinelRules.codes['not_found']!))],
        );
      }
      final method = a.kind == 'domain'
          ? 'dns_txt'
          : const {'host', 'service', 'deploy'}.contains(a.kind)
          ? 'file_challenge'
          : null;
      final ch = _challenge;
      final reprove = a.kind == 'host' && a.verification == 'verified';
      return SentinelScreen(
        title: a.identifier,
        actions: [
          IconButton(
            key: const ValueKey('edit-asset'),
            tooltip: context.t(SentinelCommon.save),
            icon: const Icon(LucideIcons.pencil),
            onPressed: () => open(context, AssetForm(workspace: w, asset: a)),
          ),
          if (w.manages)
            DeleteButton(
              onDelete: () async {
                final navigator = Navigator.of(context);
                if (await attempt(context, w, () => w.core.deleteAsset(a.id))) navigator.pop();
              },
            ),
        ],
        children: [
          Quiet(context.t(SentinelEstate.kinds[a.kind] ?? SentinelCommon.none)),
          SyncLine(
            pending: a.pendingSync,
            error: a.syncError,
            useServerKey: ValueKey('use-server-asset-${a.id}'),
            tryDeviceKey: ValueKey('try-device-asset-${a.id}'),
            onUseServer: () async {
              await attempt(context, w, () => w.core.useServerRow('asset', a.id));
            },
            onTryDevice: () async {
              await attempt(context, w, () => w.core.keepLocalRow('asset', a.id));
            },
          ),
          const SizedBox(height: Space.md),
          SentinelCard(
            title: context.t(SentinelEstate.prove),
            trailing: a.internal
                ? null
                : StatusChip(a.verification, SentinelEstate.verification[a.verification]!),
            children: [
              if (a.internal)
                Quiet(context.t(SentinelEstate.internal))
              else if (method == null)
                Quiet(context.t(SentinelRules.codes['bad_method']!))
              else ...[
                if (a.verification != 'verified' || reprove) ...[
                  if (ch == null || ch.token.isEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonal(
                        key: const ValueKey('start-proof'),
                        onPressed: _busy || a.pendingSync ? null : () => _start(method),
                        child: Text(context.t(SentinelEstate.prove)),
                      ),
                    )
                  else ...[
                    Quiet(
                      context.t(
                        method == 'dns_txt' ? SentinelEstate.proveDns : SentinelEstate.proveFile,
                      ),
                    ),
                    if (ch.recordName case final n?)
                      _copyRow('record-name', SentinelEstate.recordName, n),
                    if (ch.recordValue case final v?)
                      _copyRow('record-value', SentinelEstate.recordValue, v),
                    if (ch.filePath case final p?) ...[
                      _copyRow('file-path', SentinelEstate.filePath, p),
                      _copyRow('file-token', SentinelEstate.token, ch.token),
                    ],
                    if (ch.expiresAt case final e?)
                      Quiet(context.tf(SentinelEstate.expires, {'when': when(context, e)})),
                    const SizedBox(height: Space.sm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton(
                        key: const ValueKey('check-proof'),
                        onPressed: _busy ? null : _check,
                        child: Text(context.t(SentinelEstate.checkNow)),
                      ),
                    ),
                  ],
                ],
                if (_result case final r?) ...[
                  const SizedBox(height: Space.sm),
                  Semantics(
                    liveRegion: true,
                    child: Text(context.t(r), key: const ValueKey('proof-result')),
                  ),
                ],
              ],
              if (_proofs.isNotEmpty) ...[
                const SizedBox(height: Space.md),
                Text(
                  context.t(SentinelEstate.proofs),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final p in _proofs)
                  Quiet(
                    context.tf(SentinelEstate.proofUntil, {
                      'address': p.address,
                      'when': when(context, p.expiresAt),
                    }),
                  ),
              ],
            ],
          ),
          if (_showsManaged) ...[_managedCard(), _managedPlanCard()],
          SentinelCard(
            title: context.t(SentinelEstate.policy),
            children: [
              Quiet(context.t(SentinelEstate.policyIntro)),
              const SizedBox(height: Space.sm),
              Text(context.t(SentinelSettings.tiers[a.probeMaxTier] ?? SentinelCommon.none)),
              if (a.probePorts.isNotEmpty) Quiet(a.probePorts.join(', ')),
              const SizedBox(height: Space.md),
              Text(
                context.t(SentinelEstate.probeLog),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (_probes.isEmpty) Quiet(context.t(SentinelEstate.probeNone)),
              for (final p in _probes.take(20))
                Quiet(
                  [
                    when(context, p.ranAt),
                    context.t(SentinelEstate.probeStatus[p.status] ?? SentinelCommon.none),
                    if (p.reason case final r?)
                      context.t(SentinelEstate.gate[r] ?? SentinelCommon.none),
                  ].join(' · '),
                ),
            ],
          ),
          if (!_archiveControlHidden(a))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('archive'),
                onPressed: () =>
                    attempt(context, w, () => w.core.archiveAsset(a.id, a.archivedAt == null)),
                child: Text(
                  context.t(
                    a.archivedAt == null ? SentinelEstate.archive : SentinelEstate.unarchive,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Registers or edits an asset. The identifier is fixed once registered;
/// the probe policy shows only for an owner or admin.
class AssetForm extends StatefulWidget {
  const AssetForm({super.key, required this.workspace, this.asset});
  final Workspace workspace;
  final SentinelAsset? asset;

  @override
  State<AssetForm> createState() => _AssetFormState();
}

class _AssetFormState extends State<AssetForm> {
  late String _kind = widget.asset?.kind ?? 'domain';
  late String _criticality = widget.asset?.criticality ?? 'standard';
  late int _tier = widget.asset?.probeMaxTier ?? 0;
  late bool _internal = widget.asset?.internal ?? false;
  late final _identifier = TextEditingController(text: widget.asset?.identifier ?? '');
  late final _tags = TextEditingController(text: widget.asset?.tags.join(', ') ?? '');
  late final _note = TextEditingController(text: widget.asset?.note ?? '');
  late final _ports = TextEditingController(text: widget.asset?.probePorts.join(', ') ?? '');
  late final _stack = TextEditingController(
    text: [
      for (final s in widget.asset?.stack ?? const <SentinelStackItem>[])
        [s.ecosystem, s.name, ?s.version].join(' '),
    ].join('\n'),
  );
  Msg? _error;

  @override
  void dispose() {
    for (final c in [_identifier, _tags, _note, _ports, _stack]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    final before = widget.asset;
    final stack = <SentinelStackItem>[];
    for (final line in _stack.text.split('\n')) {
      final p = line.trim().split(RegExp(r'\s+'));
      if (p.length == 1 && p.first.isEmpty) continue;
      stack.add(
        SentinelStackItem(
          ecosystem: p.first,
          name: p.length > 1 ? p[1] : '',
          version: p.length > 2 ? p.sublist(2).join(' ') : null,
        ),
      );
    }
    final ports = <int>[];
    for (final s in words(_ports.text)) {
      final n = int.tryParse(s);
      if (n == null) {
        setState(() => _error = SentinelRules.codes['bad_port']);
        return;
      }
      ports.add(n);
    }
    try {
      await w.core.saveAsset(
        SentinelAsset(
          id: before?.id ?? '',
          kind: _kind,
          identifier: _identifier.text,
          verification: before?.verification ?? 'unverified',
          criticality: _criticality,
          stack: stack,
          probeMaxTier: _internal ? 0 : _tier,
          probePorts: Uint32List.fromList(ports),
          internal: _internal,
          tags: words(_tags.text),
          note: _note.text,
          source: before?.source ?? 'manual',
          archivedAt: before?.archivedAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await w.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final editing = widget.asset != null;
    return SentinelScreen(
      title: context.t(editing ? SentinelEstate.asset : SentinelEstate.addAsset),
      children: [
        Choice<String>(
          'asset-kind',
          SentinelEstate.kind,
          _kind,
          SentinelEstate.kinds,
          editing ? null : (v) => setState(() => _kind = v ?? _kind),
        ),
        if (editing)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Text(widget.asset!.identifier, style: Theme.of(context).textTheme.titleMedium),
          )
        else
          Field(
            'asset-identifier',
            SentinelEstate.identifier,
            _identifier,
            help: SentinelEstate.identifierHelp[_kind],
            type: TextInputType.url,
          ),
        Choice<String>(
          'asset-criticality',
          SentinelEstate.criticality,
          _criticality,
          SentinelEstate.criticalities,
          (v) => setState(() => _criticality = v ?? _criticality),
        ),
        Field('asset-tags', SentinelEstate.tags, _tags),
        Field(
          'asset-stack',
          SentinelEstate.stack,
          _stack,
          lines: 3,
          help: SentinelEstate.stackIntro,
        ),
        Field('asset-note', SentinelEstate.note, _note, lines: 2),
        Text(context.t(SentinelEstate.policy), style: Theme.of(context).textTheme.titleSmall),
        Quiet(context.t(w.manages ? SentinelEstate.policyIntro : SentinelCommon.adminOnly)),
        const SizedBox(height: Space.sm),
        Toggle(
          'asset-internal',
          SentinelEstate.markInternal,
          _internal,
          w.manages ? (v) => setState(() => _internal = v) : null,
        ),
        if (!_internal) ...[
          Choice<int>(
            'asset-tier',
            SentinelSettings.ceiling,
            _tier,
            SentinelSettings.tiers,
            // Anyone narrows; only an owner or admin raises (the core says so).
            (v) => setState(() => _tier = v ?? _tier),
          ),
          if (_tier == 2)
            Field('asset-ports', SentinelEstate.ports, _ports, help: SentinelEstate.portsHelp),
        ],
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.md),
        FilledButton(
          key: const ValueKey('asset-save'),
          onPressed: _save,
          child: Text(context.t(SentinelCommon.save)),
        ),
      ],
    );
  }
}

/// Writes a check: its kind's own settings, what it looks at, how often.
class CheckForm extends StatefulWidget {
  const CheckForm({super.key, required this.workspace, this.check});
  final Workspace workspace;
  final SentinelCheck? check;

  @override
  State<CheckForm> createState() => _CheckFormState();
}

class _CheckFormState extends State<CheckForm> {
  late String _kind = widget.check?.kind ?? 'dns_record';
  late String _cadence = widget.check?.cadence ?? 'daily';
  late bool _enabled = widget.check?.enabled ?? false;
  late SentinelCheckParams _p = widget.check?.params ?? _emptyParams;
  late final Set<String> _kinds = {...?widget.check?.scope.kinds};
  late final Set<String> _assets = {...?widget.check?.scope.assetIds};
  late final _title = TextEditingController(text: widget.check?.title ?? '');
  late final _list = TextEditingController(
    text: switch (widget.check?.kind) {
      'dns_record' => _p.expected.join(', '),
      'port_surface' => _p.allowedPorts.join(', '),
      _ => '',
    },
  );
  late final _days = TextEditingController(text: '${widget.check?.params.daysToExpiry ?? 30}');
  int _targets = 0;
  Msg? _error;

  @override
  void initState() {
    super.initState();
    if (widget.check case final c?) {
      widget.workspace.core.checkTargets(c.id).then((t) {
        if (mounted) setState(() => _targets = t.length);
      });
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _list.dispose();
    _days.dispose();
    super.dispose();
  }

  SentinelCheckParams _params() {
    final list = words(_list.text);
    return SentinelCheckParams(
      assert_: _p.assert_,
      expected: _kind == 'dns_record' ? list : const [],
      daysToExpiry: int.tryParse(_days.text.trim()),
      issuerChanged: _p.issuerChanged,
      requireHeaders: _p.requireHeaders,
      httpsRedirect: _p.httpsRedirect,
      noServerLeak: _p.noServerLeak,
      forbiddenPaths: _p.forbiddenPaths,
      allowedPorts: Uint32List.fromList(
        _kind == 'port_surface' ? [for (final s in list) int.tryParse(s) ?? 0] : const [],
      ),
      minSeverity: _p.minSeverity,
      kevOnly: _p.kevOnly,
      ecosystems: _p.ecosystems,
      maxPatchAgeDays: _p.maxPatchAgeDays,
      claims: _p.claims,
      warnDays: _p.warnDays,
    );
  }

  void _set(SentinelCheckParams Function(SentinelCheckParams p) f) => setState(() => _p = f(_p));

  Future<void> _save() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    try {
      await w.core.saveCheck(
        SentinelCheck(
          id: widget.check?.id ?? '',
          kind: _kind,
          title: _title.text,
          scope: SentinelScope(assetIds: [..._assets], kinds: [..._kinds], tags: const []),
          params: _params(),
          severity: widget.check?.severity,
          enabled: _enabled,
          cadence: _cadence,
          template: widget.check?.template ?? '',
          pendingSync: false,
        ),
      );
      Feel.commit();
      await w.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  SentinelCheckParams _with({
    String? assert_,
    List<String>? requireHeaders,
    bool? httpsRedirect,
    bool? noServerLeak,
    String? minSeverity,
    bool? kevOnly,
    List<String>? claims,
  }) => SentinelCheckParams(
    assert_: assert_ ?? _p.assert_,
    expected: _p.expected,
    daysToExpiry: _p.daysToExpiry,
    issuerChanged: _p.issuerChanged,
    requireHeaders: requireHeaders ?? _p.requireHeaders,
    httpsRedirect: httpsRedirect ?? _p.httpsRedirect,
    noServerLeak: noServerLeak ?? _p.noServerLeak,
    forbiddenPaths: _p.forbiddenPaths,
    allowedPorts: _p.allowedPorts,
    minSeverity: minSeverity ?? _p.minSeverity,
    kevOnly: kevOnly ?? _p.kevOnly,
    ecosystems: _p.ecosystems,
    maxPatchAgeDays: _p.maxPatchAgeDays,
    claims: claims ?? _p.claims,
    warnDays: _p.warnDays,
  );

  List<Widget> _kindSettings() {
    const dnsAsserts = [
      'spf_present',
      'dmarc_present',
      'dkim_present',
      'dnssec',
      'expected_mx',
      'expected_ns',
      'no_dangling_cname',
    ];
    const hygiene = ['mfa', 'patch_window', 'disk_encrypted', 'screen_lock', 'firewall'];
    const headers = [
      'content-security-policy',
      'strict-transport-security',
      'x-content-type-options',
      'frame-ancestors',
      'referrer-policy',
      'permissions-policy',
    ];
    Map<String, Msg> of(List<String> codes) => {
      for (final c in codes) c: SentinelEstate.asserts[c]!,
    };
    return switch (_kind) {
      'dns_record' => [
        Choice<String>(
          'param-assert',
          SentinelEstate.assert_,
          dnsAsserts.contains(_p.assert_) ? _p.assert_ : null,
          of(dnsAsserts),
          (v) => _set((_) => _with(assert_: v)),
        ),
        if (_p.assert_ == 'expected_mx' || _p.assert_ == 'expected_ns')
          Field('param-list', SentinelEstate.expected, _list),
      ],
      'tls_cert' => [
        Field('param-days', SentinelEstate.daysToExpiry, _days, type: TextInputType.number),
      ],
      'http_surface' => [
        Text(context.t(SentinelEstate.requireHeaders)),
        Wrap(
          spacing: Space.sm,
          children: [
            for (final h in headers)
              FilterChip(
                label: Text(h),
                selected: _p.requireHeaders.contains(h),
                onSelected: (on) => _set(
                  (p) => _with(
                    requireHeaders: on
                        ? [...p.requireHeaders, h]
                        : [
                            for (final x in p.requireHeaders)
                              if (x != h) x,
                          ],
                  ),
                ),
              ),
          ],
        ),
        Toggle(
          'param-redirect',
          SentinelEstate.httpsRedirect,
          _p.httpsRedirect,
          (v) => _set((_) => _with(httpsRedirect: v)),
        ),
        Toggle(
          'param-leak',
          SentinelEstate.noServerLeak,
          _p.noServerLeak,
          (v) => _set((_) => _with(noServerLeak: v)),
        ),
      ],
      'port_surface' => [Field('param-list', SentinelEstate.allowedPorts, _list)],
      'vuln_match' => [
        Choice<String>(
          'param-min',
          SentinelEstate.minSeverity,
          _p.minSeverity.isEmpty ? 'medium' : _p.minSeverity,
          SentinelFindings.severities,
          (v) => _set((_) => _with(minSeverity: v)),
        ),
        Toggle(
          'param-kev',
          SentinelEstate.kevOnly,
          _p.kevOnly,
          (v) => _set((_) => _with(kevOnly: v)),
        ),
      ],
      'hygiene' => [
        Choice<String>(
          'param-assert',
          SentinelEstate.assert_,
          hygiene.contains(_p.assert_) ? _p.assert_ : null,
          of(hygiene),
          (v) => _set((_) => _with(assert_: v)),
        ),
      ],
      'attestation_due' => [
        Text(context.t(SentinelEstate.claims)),
        Wrap(
          spacing: Space.sm,
          children: [
            for (final MapEntry(:key, :value) in SentinelStanding.claims.entries)
              FilterChip(
                label: Text(context.t(value)),
                selected: _p.claims.contains(key),
                onSelected: (on) => _set(
                  (p) => _with(
                    claims: on
                        ? [...p.claims, key]
                        : [
                            for (final x in p.claims)
                              if (x != key) x,
                          ],
                  ),
                ),
              ),
          ],
        ),
      ],
      _ => const [],
    };
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final editing = widget.check != null;
    final probing = const {'http_surface', 'port_surface'}.contains(_kind);
    return SentinelScreen(
      title: context.t(editing ? SentinelEstate.check : SentinelEstate.addCheck),
      actions: [
        if (editing && w.manages)
          DeleteButton(
            onDelete: () async {
              final navigator = Navigator.of(context);
              if (await attempt(context, w, () => w.core.deleteCheck(widget.check!.id))) {
                navigator.pop();
              }
            },
          ),
      ],
      children: [
        Choice<String>(
          'check-kind',
          SentinelEstate.kind,
          _kind,
          SentinelEstate.checkKinds,
          editing ? null : (v) => setState(() => _kind = v ?? _kind),
        ),
        Field('check-title', SentinelEstate.checkTitle, _title),
        ..._kindSettings(),
        const SizedBox(height: Space.sm),
        Text(context.t(SentinelEstate.scopeKinds)),
        Wrap(
          spacing: Space.sm,
          children: [
            for (final MapEntry(:key, :value) in SentinelEstate.kinds.entries)
              FilterChip(
                key: ValueKey('scope-kind-$key'),
                label: Text(context.t(value)),
                selected: _kinds.contains(key),
                onSelected: (on) => setState(() => on ? _kinds.add(key) : _kinds.remove(key)),
              ),
          ],
        ),
        if (w.assets.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Text(context.t(SentinelEstate.scopeAssets)),
          Wrap(
            spacing: Space.sm,
            children: [
              for (final a in w.assets)
                if (a.archivedAt == null)
                  FilterChip(
                    key: ValueKey('scope-asset-${a.id}'),
                    label: Text(a.identifier),
                    selected: _assets.contains(a.id),
                    onSelected: (on) =>
                        setState(() => on ? _assets.add(a.id) : _assets.remove(a.id)),
                  ),
            ],
          ),
        ],
        if (editing)
          Quiet(
            _targets == 0
                ? context.t(SentinelEstate.idle)
                : context.tf(SentinelEstate.targets, {'n': '$_targets'}),
          ),
        const SizedBox(height: Space.md),
        Choice<String>(
          'check-cadence',
          SentinelEstate.cadence,
          _cadence,
          SentinelEstate.cadences,
          (v) => setState(() => _cadence = v ?? _cadence),
        ),
        Toggle(
          'check-enabled',
          SentinelEstate.enabled,
          _enabled,
          (v) => setState(() => _enabled = v),
        ),
        if (probing) Quiet(context.t(SentinelEstate.probing)),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.md),
        FilledButton(
          key: const ValueKey('check-save'),
          onPressed: _save,
          child: Text(context.t(SentinelCommon.save)),
        ),
      ],
    );
  }
}

class _WatchForm extends StatefulWidget {
  const _WatchForm({required this.workspace});
  final Workspace workspace;

  @override
  State<_WatchForm> createState() => _WatchFormState();
}

class _WatchFormState extends State<_WatchForm> {
  String _kind = 'product';
  String _min = 'medium';
  final _value = TextEditingController();
  Msg? _error;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    try {
      await w.core.saveWatchItem(
        SentinelWatchItem(
          id: '',
          kind: _kind,
          value: _value.text,
          minSeverity: _min,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await w.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => SentinelScreen(
    title: context.t(SentinelEstate.addWatch),
    children: [
      Choice<String>(
        'watch-kind',
        SentinelEstate.kind,
        _kind,
        SentinelEstate.watchKinds,
        (v) => setState(() => _kind = v ?? _kind),
      ),
      Field('watch-value', SentinelEstate.watchValue, _value),
      Choice<String>(
        'watch-min',
        SentinelEstate.minSeverity,
        _min,
        SentinelFindings.severities,
        (v) => setState(() => _min = v ?? _min),
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('watch-save'),
        onPressed: _save,
        child: Text(context.t(SentinelCommon.save)),
      ),
    ],
  );
}
