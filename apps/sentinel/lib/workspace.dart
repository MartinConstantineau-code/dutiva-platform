// The app's state over the core: who is signed in, which organization's
// estate they work in, and what the core holds of it (ADR-0024). Reads come
// from the device's copy, so the app opens offline; a change is saved by the
// core at once and sent on the next sync. No rule lives here: the core
// decides, the server writes every verdict, and refusals come back as codes.

import 'dart:async';

import 'package:dutiva_l10n/sentinel.dart';
import 'package:flutter/foundation.dart';

import 'core_port.dart';
import 'device_model.dart';

/// Where the person is.
enum Stage {
  /// Opening the device's copy.
  opening,

  /// Nobody signed in on this device.
  signedOut,

  /// Signed in, in no organization yet: the door asks them to name one.
  needsOrganization,

  /// At an organization's estate.
  ready,
}

/// Today as `YYYY-MM-DD`, from [now] or the device's clock.
String dayOf([DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// One person's view of the estate.
class Workspace extends ChangeNotifier {
  Workspace(
    this.core, {
    this.now,
    this.models = const PlatformDeviceModels(),
    this.standIn = false,
  });

  /// On the testing build's stand-in core: signing out opens a fresh,
  /// empty one instead of the sign-in screen.
  final bool standIn;

  final CorePort core;

  /// The models this device can run for Vigil.
  final DeviceModels models;

  /// The clock, for a test; the device's otherwise.
  final DateTime Function()? now;

  DateTime get clock => (now ?? DateTime.now)();

  Stage stage = Stage.opening;
  String? email;
  SentinelMembership? active;
  List<SentinelMembership> memberships = const [];
  List<SentinelAsset> assets = const [];
  List<SentinelCheck> checks = const [];
  List<SentinelWatchItem> watchItems = const [];
  List<SentinelFinding> findings = const [];
  List<SentinelRiskAccept> riskAccepts = const [];
  List<SentinelAttestation> attestations = const [];
  List<SentinelPostureMark> marks = const [];
  List<SentinelSweepRun> runs = const [];
  List<SentinelSuggestion> suggestions = const [];
  List<SentinelIntelItem> intel = const [];
  List<SentinelImport> imports = const [];
  List<SentinelMemory> memories = const [];

  /// The last sync's problem, shown quietly; null when it went through.
  Msg? notice;
  bool syncing = false;

  /// Whether this member is an owner or admin.
  bool get manages => active?.manages ?? false;

  /// Opens from the device's copy, then syncs in the background.
  Future<void> load() async {
    email = await core.signedInEmail();
    if (email == null) {
      stage = Stage.signedOut;
      notifyListeners();
      return;
    }
    await _readLocal();
    stage = active == null ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    unawaited(sync());
  }

  Future<void> _readLocal() async {
    memberships = await core.memberships();
    active = await core.activeMembership();
    assets = await core.assets(includeArchived: true);
    checks = await core.checks();
    watchItems = await core.watchItems();
    findings = await core.findings();
    riskAccepts = await core.riskAccepts();
    attestations = await core.attestations();
    marks = await core.postureMarks();
    runs = await core.sweepRuns();
    suggestions = await core.suggestions();
    intel = await core.intel();
    imports = await core.imports();
    memories = await core.memories();
  }

  /// The asset with [id], if it is here.
  SentinelAsset? asset(String? id) => assets.where((a) => a.id == id).firstOrNull;

  /// After the code is accepted: the door, then the estate.
  Future<void> signedIn(String signedInEmail) async {
    email = signedInEmail;
    final door = await core.door();
    await _readLocal();
    stage = door.needsOrganization ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    if (stage == Stage.ready) unawaited(sync());
  }

  /// Creates the member's organization. Throws the core's [Failure].
  Future<void> createOrganization(String name) async {
    await core.createOrganization(name);
    await _afterDoor();
  }

  /// Leaves the active organization. Throws the core's [Failure].
  Future<void> leaveOrganization() async {
    await core.leaveOrganization();
    await _afterDoor();
  }

  Future<void> switchTo(String organizationId) async {
    await core.setActiveOrganization(organizationId);
    await _readLocal();
    notifyListeners();
    unawaited(sync());
  }

  Future<void> _afterDoor() async {
    await _readLocal();
    stage = active == null ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    if (stage == Stage.ready) unawaited(sync());
  }

  /// The door read again (a role, the scan ceiling, a deletion asked).
  Future<void> refreshDoor() async {
    await core.door();
    await changed();
  }

  Future<void> signOut() async {
    await core.signOut();
    email = null;
    active = null;
    memberships = const [];
    assets = const [];
    checks = const [];
    watchItems = const [];
    findings = const [];
    riskAccepts = const [];
    attestations = const [];
    marks = const [];
    runs = const [];
    suggestions = const [];
    intel = const [];
    imports = const [];
    memories = const [];
    notice = null;
    stage = Stage.signedOut;
    notifyListeners();
    if (standIn) await load();
  }

  /// Deletes the member's own account, then this device's copy: they are
  /// signed out. Throws the core's [Failure] (`last_owner`).
  Future<void> deleteAccount() async {
    await core.deleteAccount();
    await signOut();
  }

  /// A change went through the core: the lists redraw, and it goes to the
  /// server on a sync.
  Future<void> changed() async {
    await _readLocal();
    notifyListeners();
    unawaited(sync());
  }

  /// Sends what is queued and reads the estate again. Offline keeps the
  /// device's copy as it is, with a quiet word.
  Future<void> sync() async {
    if (syncing || stage == Stage.signedOut) return;
    syncing = true;
    notifyListeners();
    try {
      await core.sync();
      notice = null;
    } on Failure {
      notice = SentinelCommon.syncFailed;
    } finally {
      syncing = false;
      try {
        await _readLocal();
        if (stage == Stage.ready && active == null) stage = Stage.needsOrganization;
        if (stage == Stage.needsOrganization && active != null) stage = Stage.ready;
      } on Failure {
        // The device's copy stays as it was shown.
      }
      notifyListeners();
    }
  }
}
