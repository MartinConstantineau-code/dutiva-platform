// The app's state over the core: who is signed in, which organization's desk
// they work in, and its book as the core holds it (ADR-0022). Reads come
// from the device's copy, so the app opens offline; a change is saved by the
// core at once and sent on the next sync. No rule lives here: the core
// decides, and its refusals come back as codes.

import 'dart:async';

import 'package:dutiva_assistant/dutiva_assistant.dart' show AssistantHost;
import 'package:dutiva_l10n/press.dart';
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

  /// At an organization's desk.
  ready,
}

/// Today as `YYYY-MM-DD`, from [now] or the device's clock.
String dayOf([DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// One person's view of the desk.
class Workspace extends ChangeNotifier implements AssistantHost {
  Workspace(this.core, {this.models = const PlatformDeviceModels()});

  final CorePort core;

  /// The models this device can run for Paige.
  final DeviceModels models;

  Stage stage = Stage.opening;
  String? email;
  PressMembership? active;
  List<PressMembership> memberships = const [];
  List<PressCampaign> campaigns = const [];
  List<PressContent> content = const [];
  List<PressRelease> releases = const [];
  List<PressOutlet> outlets = const [];
  List<PressContact> contacts = const [];
  List<PressPitch> pitches = const [];
  List<PressMention> mentions = const [];
  List<PressList> lists = const [];
  List<PressListMember> listMembers = const [];
  List<PressKeyword> keywords = const [];
  List<PressGeoPrompt> geoPrompts = const [];
  List<PressFeed> feeds = const [];
  List<PressBrief> briefs = const [];
  List<PressAsset> assets = const [];
  List<PressSuggestion> suggestions = const [];
  List<PressDeskRun> deskRuns = const [];

  /// How much Paige may do on the device (ADR-0034), and what it prepared.
  @override
  AgentSettings? agent;
  @override
  List<AgentProposal> proposals = const [];

  /// The last sync's problem, shown quietly; null when it went through.
  Msg? notice;
  bool syncing = false;
  bool _syncAgain = false;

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
    campaigns = await core.campaigns();
    content = await core.content();
    releases = await core.releases();
    outlets = await core.outlets();
    contacts = await core.contacts();
    pitches = await core.pitches();
    mentions = await core.mentions();
    lists = await core.lists();
    listMembers = [for (final l in lists) ...await core.listMembers(l.id)];
    keywords = await core.keywords();
    geoPrompts = await core.geoPrompts();
    feeds = await core.feeds();
    briefs = await core.briefs();
    assets = await core.assets();
    suggestions = await core.suggestions();
    deskRuns = await core.deskRuns();
    await _readAgent();
  }

  // ── Paige's suggestions (ADR-0034) ────────────────────────────────

  /// A look the member didn't ask for (the core does nothing below
  /// `prepare` or while paused), then what waits. A failure here never
  /// stops the desk.
  Future<void> _readAgent() async {
    if (active == null) return;
    try {
      await core.agentRun();
      agent = await core.agentSettings();
      proposals = await core.agentProposals();
    } on Object {
      // Kept for the next read.
    }
  }

  @override
  Future<void> setAgentLevel(String level) async {
    await core.agentSetLevel(level);
    await changed();
  }

  @override
  Future<void> setAgentPaused(bool paused) async {
    await core.agentSetPaused(paused);
    await changed();
  }

  /// The review queue's memories kept without asking, or not.
  @override
  Future<void> setAgentAct(bool on) async {
    await core.agentSetAct('organize', on);
    await changed();
  }

  @override
  Future<AgentRun> agentAsk() async {
    final run = await core.agentAsk();
    await changed();
    return run;
  }

  @override
  Future<AgentProposal> approve(String id) async {
    final p = await core.agentApprove(id);
    await changed();
    return p;
  }

  @override
  Future<void> decline(String id) async {
    await core.agentDecline(id);
    await changed();
  }

  @override
  Future<void> later(String id) async {
    await core.agentLater(id);
    await changed();
  }

  @override
  Future<void> mute(String id) async {
    await core.agentMute(id);
    await changed();
  }

  @override
  Future<void> unmute(String action) async {
    await core.agentUnmute(action);
    await changed();
  }

  @override
  Future<void> setWeekly(int? day) async {
    await core.agentSetWeekly(day);
    await changed();
  }

  @override
  Future<AgentProposal> undo(String id) async {
    final p = await core.agentUndo(id);
    await changed();
    return p;
  }

  @override
  Future<List<AgentProposal>> agentLog() => core.agentLog(200);

  /// Who is on [listId].
  List<PressListMember> membersOf(String listId) => [
    for (final m in listMembers)
      if (m.listId == listId) m,
  ];

  /// After the code is accepted: the door, then the desk.
  Future<void> signedIn(String signedInEmail) async {
    email = signedInEmail;
    final door = await core.door();
    await _readLocal();
    stage = door.needsOrganization ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    if (stage == Stage.ready) unawaited(sync());
  }

  /// Creates the member's organization's desk. Throws the core's [Failure].
  Future<void> createOrganization(String name) async {
    await core.createOrganization(name);
    await _afterDoor();
  }

  /// Leaves the active organization. Throws the core's [Failure].
  Future<void> leaveOrganization() async {
    await core.leaveOrganization();
    await _afterDoor();
  }

  /// Closes the active organization after its typed name. Throws the core's
  /// [Failure]; returns the server's purge day.
  Future<String> closeOrganization(String confirmName) async {
    final purgeAfter = await core.closeOrganization(confirmName);
    await _afterDoor();
    return purgeAfter;
  }

  /// Takes a closing organization back before its purge day.
  Future<void> cancelOrganizationClose(String organizationId) async {
    await core.cancelOrganizationClose(organizationId);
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

  /// Deletes the account online, then forgets it here. Throws the core's
  /// [Failure]; a pre-commit refusal leaves everything exactly where it was,
  /// while post-commit `delete_incomplete` has already closed the account
  /// and therefore also forgets the device.
  Future<void> deleteAccount() async {
    try {
      await core.deleteAccount();
    } on Failure catch (f) {
      if (f.code == 'delete_incomplete') _forgotAccount();
      rethrow;
    }
    _forgotAccount();
  }

  Future<void> signOut() async {
    await core.signOut();
    _forgotAccount();
  }

  void _forgotAccount() {
    email = null;
    active = null;
    memberships = const [];
    campaigns = const [];
    content = const [];
    releases = const [];
    outlets = const [];
    contacts = const [];
    pitches = const [];
    mentions = const [];
    lists = const [];
    listMembers = const [];
    keywords = const [];
    geoPrompts = const [];
    feeds = const [];
    briefs = const [];
    assets = const [];
    suggestions = const [];
    deskRuns = const [];
    agent = null;
    proposals = const [];
    notice = null;
    stage = Stage.signedOut;
    notifyListeners();
  }

  /// A change went through the core: the lists redraw, and it goes to the
  /// server on a sync.
  Future<void> changed() async {
    await _readLocal();
    notifyListeners();
    unawaited(sync());
  }

  /// Sends what is queued and reads the desk again. Offline keeps the
  /// device's copy as it is, with a quiet word.
  Future<void> sync() async {
    if (stage == Stage.signedOut) return;
    if (syncing) {
      _syncAgain = true;
      return;
    }
    syncing = true;
    notifyListeners();
    try {
      do {
        _syncAgain = false;
        try {
          await core.sync();
          notice = null;
        } on Failure catch (f) {
          notice = switch (f.kind) {
            FailureKind.offline => PressCommon.syncFailed,
            _ => PressCommon.syncFailed,
          };
          // A failed attempt settles the triggers that arrived during it;
          // the next connectivity, foreground, periodic or manual trigger tries.
          _syncAgain = false;
        }
      } while (_syncAgain && stage != Stage.signedOut);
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
