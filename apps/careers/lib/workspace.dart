// The app's state over the core: who is signed in and what the core holds
// of their own records (ADR-0026). Reads come from the device's copy, so the
// app opens offline; a change is saved by the core at once and sent on the
// next sync. No rule lives here: the core decides, the server writes every
// verdict, and refusals come back as codes.

import 'dart:async';

import 'package:dutiva_assistant/dutiva_assistant.dart' show AssistantHost;
import 'package:dutiva_l10n/careers.dart';
import 'package:flutter/foundation.dart';

import 'core_port.dart';
import 'device_model.dart';

/// Where the person is.
enum Stage {
  /// Opening the device's copy.
  opening,

  /// Nobody signed in on this device.
  signedOut,

  /// Signed in: the board, their applications, Claire and their profile.
  ready,
}

/// Today as `YYYY-MM-DD`, from [now] or the device's clock.
String dayOf([DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// A link into the app from the web board (ADR-0026, decision 6):
/// `careers.dutiva.ca/app/jobs/<id>` opens that posting, and `…/apply` goes
/// on to applying (ADR-0027; the board's old `dutiva.ca/careers/portal/…`
/// links redirect there with their path). Any other path opens the app as
/// usual.
({String postingId, bool apply})? portalLink(Uri uri) {
  final m = RegExp(r'^/app/jobs/([^/?#]+)(/apply)?/?$').firstMatch(uri.path);
  if (m == null) return null;
  return (postingId: Uri.decodeComponent(m.group(1)!), apply: m.group(2) != null);
}

/// One candidate's view of their records.
class Workspace extends ChangeNotifier implements AssistantHost {
  Workspace(this.core, {this.now, this.models = const PlatformDeviceModels()});

  final CorePort core;

  /// The models this device can run for Claire.
  final DeviceModels models;

  /// The clock, for a test; the device's otherwise.
  final DateTime Function()? now;

  DateTime get clock => (now ?? DateTime.now)();

  /// Today, as the core reads it.
  String get today => dayOf(clock);

  /// A posting the app was opened at, kept through signing in; the shell
  /// takes it once.
  ({String postingId, bool apply})? link;

  /// Bumped when a posting link arrives while the app runs; the shell
  /// consumes the link once.
  int linkVersion = 0;

  /// Opens a posting link, whether the app is already signed in or must
  /// keep it through signing in.
  void openPortalLink(({String postingId, bool apply}) value) {
    link = value;
    linkVersion++;
    notifyListeners();
  }

  /// Takes the link the app was opened at, once.
  ({String postingId, bool apply})? takeLink() {
    final l = link;
    link = null;
    return l;
  }

  Stage stage = Stage.opening;
  String? email;

  /// Why the emailed link this build opened with did not sign in, shown
  /// once on the sign-in screen.
  Failure? linkFailure;

  /// Bumped each time an emailed link was refused, so a sign-in screen
  /// already showing reads [linkFailure] again.
  int linkRefusals = 0;
  CareersProfile? profile;
  List<CareersApplication> applications = const [];

  /// How much Claire may do (ADR-0034), and what waits for the candidate.
  @override
  AgentSettings? agent;
  @override
  List<AgentProposal> proposals = const [];

  /// The last sync's problem, shown quietly; null when it went through.
  Msg? notice;
  bool syncing = false;

  /// A profile they can apply with: saved, with a résumé.
  bool get canApply =>
      (profile?.id.isNotEmpty ?? false) && (profile?.resumeText.trim().isNotEmpty ?? false);

  /// Opens from the device's copy, then syncs in the background.
  Future<void> load() async {
    email = await core.signedInEmail();
    if (email == null) {
      stage = Stage.signedOut;
      notifyListeners();
      return;
    }
    await _readLocal();
    stage = Stage.ready;
    notifyListeners();
    unawaited(sync());
  }

  Future<void> _readLocal() async {
    profile = await core.profile();
    applications = await core.applications();
    try {
      await core.assistantRun();
      agent = await core.assistantSettings();
      proposals = await core.assistantProposals();
    } on Object {
      // Kept for the next read.
    }
  }

  // ── Claire's suggestions (ADR-0034) ───────────────────────────────

  Future<void> _afterAssistant() async {
    await _readLocal();
    notifyListeners();
  }

  @override
  Future<void> setAgentLevel(String level) async {
    await core.assistantSetLevel(level);
    await _afterAssistant();
  }

  @override
  Future<void> setAgentPaused(bool paused) async {
    await core.assistantSetPaused(paused);
    await _afterAssistant();
  }

  /// Sending never runs alone, so the switch is never shown.
  @override
  Future<void> setAgentAct(bool on) async {}

  @override
  Future<AgentRun> agentAsk() async {
    final run = await core.assistantAsk();
    await _afterAssistant();
    return run;
  }

  @override
  Future<AgentProposal> approve(String id) async {
    try {
      return await core.assistantApprove(id);
    } finally {
      await _afterAssistant();
      unawaited(sync());
    }
  }

  @override
  Future<void> decline(String id) async {
    await core.assistantDecline(id);
    await _afterAssistant();
    unawaited(sync());
  }

  @override
  Future<void> later(String id) async {
    try {
      await core.assistantLater(id);
    } finally {
      await _afterAssistant();
    }
  }

  @override
  Future<void> mute(String id) async {
    try {
      await core.assistantMute(id);
    } finally {
      await _afterAssistant();
    }
  }

  @override
  Future<void> unmute(String action) async {
    try {
      await core.assistantUnmute(action);
    } finally {
      await _afterAssistant();
    }
  }

  @override
  Future<void> setWeekly(int? day) async {
    try {
      await core.assistantSetWeekly(day);
    } finally {
      await _afterAssistant();
    }
  }

  @override
  Future<AgentProposal> undo(String id) async {
    try {
      return await core.assistantUndo(id);
    } finally {
      await _afterAssistant();
    }
  }

  @override
  Future<List<AgentProposal>> agentLog() => core.assistantLog(200);

  /// Signs in from the emailed link, then reads and syncs as a code does.
  Future<void> acceptLink(String url) async {
    await core.acceptLink(url);
    final signedInEmail = await core.signedInEmail();
    if (signedInEmail == null) throw const Failure(kind: FailureKind.signedOut, code: '');
    await signedIn(signedInEmail);
  }

  /// [acceptLink] for a link that may arrive while the app runs.
  Future<void> acceptIncomingLink(String url) async {
    try {
      await acceptLink(url);
    } on Failure catch (f) {
      linkFailure = f;
      linkRefusals++;
      notifyListeners();
    }
  }

  /// After the code is accepted.
  Future<void> signedIn(String signedInEmail) async {
    email = signedInEmail;
    await _readLocal();
    stage = Stage.ready;
    notifyListeners();
    unawaited(sync());
  }

  Future<void> signOut() async {
    await core.signOut();
    email = null;
    profile = null;
    applications = const [];
    notice = null;
    stage = Stage.signedOut;
    notifyListeners();
  }

  /// Deletes the profile and its applications on the server, then this
  /// device's copy of them. Throws the core's [Failure].
  Future<void> deleteProfile() async {
    await core.deleteProfile();
    await changed();
  }

  /// Deletes the account online, then wipes this device. Throws the core's
  /// [Failure] (`last_owner` while one open HR organization has no other
  /// active owner); post-commit `delete_incomplete` wipes too because the
  /// account is already closed.
  Future<void> deleteAccount() async {
    try {
      await core.deleteAccount();
    } on Failure catch (f) {
      if (f.code == 'delete_incomplete') _forgotAccount();
      rethrow;
    }
    _forgotAccount();
  }

  void _forgotAccount() {
    email = null;
    profile = null;
    applications = const [];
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

  /// A sync asked for while one runs follows it once, so a change or
  /// connectivity return meanwhile is never lost.
  bool _again = false;

  /// Sends what is queued and reads everything again. Offline keeps the
  /// device's copy as it is, with a quiet word.
  Future<void> sync() async {
    if (stage == Stage.signedOut) return;
    if (syncing) {
      _again = true;
      return;
    }
    syncing = true;
    notifyListeners();
    try {
      do {
        _again = false;
        try {
          await core.sync();
          notice = null;
        } on Failure {
          notice = CareersCommon.syncFailed;
          // A failed attempt settles the triggers that arrived during it;
          // the next connectivity, foreground, periodic or manual trigger tries.
          _again = false;
        }
      } while (_again && stage != Stage.signedOut);
    } finally {
      syncing = false;
      await _readLocal();
      notifyListeners();
    }
  }
}
