// One sentence per failure, in the member's language.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';

import 'strings.dart';

/// What the device reports reads from [S]; a refusal from the server reads
/// from Invest's ported error catalogue, by its stable code.
Msg failureMessage(Failure f) => switch (f.kind) {
  FailureKind.invalidAmount => S.errInvalidAmount,
  FailureKind.overdraft => S.errOverdraft,
  FailureKind.accountNotFound => S.errAccount,
  FailureKind.alreadySent => S.errAlreadySent,
  FailureKind.offline => S.errOffline,
  FailureKind.signedOut => S.errSignedOut,
  FailureKind.storeLocked || FailureKind.store => S.errStore,
  FailureKind.server => S.errServer,
  FailureKind.invalidMemory => S.errMemory,
  FailureKind.memoryNotFound => S.errMemoryGone,
  // Check-ins, Mira and the field guide are Wellness's; Invest never
  // reaches them.
  FailureKind.invalidCheckin ||
  FailureKind.invalidMessage ||
  FailureKind.invalidGuide ||
  FailureKind.invalidPractice ||
  FailureKind.invalidPost ||
  FailureKind.invalidPhoto ||
  FailureKind.invalidSpeech ||
  FailureKind.invalidTopic ||
  FailureKind.localVoice ||
  // HR's rules are HR's; Invest never reaches them.
  FailureKind.invalidHr ||
  FailureKind.invalidPress ||
  FailureKind.invalidOps => investGenericError,
  FailureKind.invalidSentinel => investGenericError,
  FailureKind.invalidCareers => investGenericError,
  FailureKind.invalidShelf => investGenericError,
  FailureKind.rejected when f.code == 'delete_incomplete' => ErasureText.serverFinishing,
  FailureKind.rejected => investErrorMessage(f.code),
};
