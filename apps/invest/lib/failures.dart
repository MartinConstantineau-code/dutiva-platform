// One sentence per failure, in the member's language.

import 'package:dutiva_bridge/dutiva_bridge.dart';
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
  // No memory screens yet; they bring their own sentences.
  FailureKind.invalidMemory || FailureKind.memoryNotFound => investGenericError,
  FailureKind.rejected => investErrorMessage(f.code),
};
