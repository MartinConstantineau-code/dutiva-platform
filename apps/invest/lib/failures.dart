// One sentence per failure, in the member's language.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';

import 'strings.dart';

Msg failureMessage(Failure f) => switch (f.kind) {
  FailureKind.invalidAmount => S.errInvalidAmount,
  FailureKind.overdraft => S.errOverdraft,
  FailureKind.accountNotFound => S.errAccount,
  FailureKind.alreadySent => S.errAlreadySent,
  FailureKind.offline => S.errOffline,
  FailureKind.signedOut => S.errSignedOut,
  FailureKind.storeLocked || FailureKind.store => S.errStore,
  FailureKind.server => S.errServer,
  FailureKind.rejected => rejectedMessage(f.code),
};

/// A server refusal code (from the sync queue or sign-in) as a sentence.
Msg rejectedMessage(String code) => switch (code) {
  'overdraft' => S.errOverdraft,
  'account_not_found' => S.errAccount,
  'amount_nonpositive' || 'invalid_kind' => S.errInvalidAmount,
  'otp_expired' || 'otp_disabled' || 'invalid_credentials' => S.errCode,
  'rate_limited' || 'over_email_send_rate_limit' || 'over_request_rate_limit' => S.errRateLimited,
  _ => S.errServer,
};
