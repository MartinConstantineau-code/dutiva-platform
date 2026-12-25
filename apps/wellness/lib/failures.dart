// One sentence per failure, in the member's language.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart' show WellnessVoice;
import 'package:material_ui/material_ui.dart';

import 'strings.dart';

/// What went wrong, as the member reads it. A refusal during sign-in reads
/// through `wellnessSignInError` instead, which knows the step.
Msg failureMessage(Failure f) => switch (f.kind) {
  FailureKind.offline => S.errOffline,
  FailureKind.signedOut => S.errSignedOut,
  FailureKind.storeLocked || FailureKind.store => S.errStore,
  FailureKind.server => S.errServer,
  FailureKind.invalidMemory => S.errMemory,
  FailureKind.memoryNotFound => S.errMemoryGone,
  // The card only offers Save once something is said.
  FailureKind.invalidCheckin => WellnessToday.saveFailed,
  FailureKind.invalidMessage => WellnessMira.error,
  FailureKind.invalidGuide => WellnessGuide.loadingError,
  FailureKind.invalidPractice || FailureKind.invalidPost => WellnessCommunity.errGeneric,
  FailureKind.invalidPhoto => WellnessCommunity.photoErrType,
  FailureKind.invalidSpeech || FailureKind.localVoice => WellnessVoice.noVoice,
  // HR's rules are HR's; Wellness never reaches them.
  FailureKind.invalidHr ||
  FailureKind.invalidPress ||
  FailureKind.invalidOps => WellnessCommon.loadFailed,
  FailureKind.invalidSentinel => WellnessCommon.loadFailed,
  FailureKind.invalidCareers => WellnessCommon.loadFailed,
  FailureKind.invalidShelf => WellnessCommon.loadFailed,
  // A topic key outside the server's fixed list; the app only ever sends listed ones.
  FailureKind.invalidTopic => WellnessCommon.loadFailed,
  // Ledger failures cannot happen here: Wellness has no ledger.
  FailureKind.invalidAmount ||
  FailureKind.overdraft ||
  FailureKind.accountNotFound ||
  FailureKind.alreadySent => WellnessCommon.loadFailed,
  FailureKind.rejected when f.code == 'delete_incomplete' => ErasureText.serverFinishing,
  FailureKind.rejected => WellnessCommon.loadFailed,
};

/// Says what went wrong in a snack bar.
void showFailure(BuildContext context, Failure f) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
