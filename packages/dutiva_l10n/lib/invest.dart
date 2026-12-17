/// Dutiva Invest's shared catalogue, ported from the web app: chrome and
/// sign-in copy ([InvestCommon]), status words ([investStatus]), the
/// sentence for each server error code ([investErrorMessage]), what the web
/// says about memories ([InvestMemoryText]), what Today and Portfolio say
/// about the portfolio's value ([InvestPortfolio]), what the headline
/// screens say ([InvestNews]), the words that never reach the
/// screen ([bannedIn]), and the native apps' own cash-ledger strings
/// ([InvestLedger], self-authored).
///
/// Screen-specific catalogues (check-ups and their structure,
/// [InvestThesis]; Tally; trades) move over with their screens.
library;

import 'src/msg.dart';

export 'src/msg.dart';

part 'src/invest/calls.dart';
part 'src/invest/charter.dart';
part 'src/invest/charter_builder.dart';
part 'src/invest/checkups.dart';
part 'src/invest/common.dart';
part 'src/invest/errors.dart';
part 'src/invest/expectations.dart';
part 'src/invest/ledger.dart';
part 'src/invest/memories.dart';
part 'src/invest/news.dart';
part 'src/invest/portfolio.dart';
part 'src/invest/status.dart';
part 'src/invest/tally.dart';
part 'src/invest/thesis.dart';
part 'src/invest/trades.dart';
part 'src/invest/vocabulary.dart';
part 'src/invest/agent.dart';

/// Synonyms folded onto one message: the web app's own, then the codes the
/// native core receives straight from GoTrue (the web app matches those by
/// their English text instead).
const _aliases = <String, String>{
  'model_unreachable': 'model_unavailable',
  'no_provider': 'model_unavailable',
  'no_suggestion': 'suggestion_not_found',
  'missing_strategy': 'strategy_not_found',
  '42501': 'no_access',
  'PGRST301': 'unauthorized',
  'PGRST116': 'not_found',
  '23505': 'duplicate',
  // GoTrue error_code values.
  'otp_expired': 'code_invalid',
  'invalid_credentials': 'code_invalid',
  'otp_disabled': 'invite_only',
  'signup_disabled': 'invite_only',
  'user_not_found': 'invite_only',
  'over_email_send_rate_limit': 'rate_limited',
  'over_request_rate_limit': 'rate_limited',
  'session_expired': 'unauthorized',
  'session_not_found': 'unauthorized',
};

/// The holder-facing sentence for a stable server error code; the generic
/// sentence for an unknown or empty one. Raw server text never shows.
Msg investErrorMessage(String? code) {
  final k = code?.trim() ?? '';
  if (k.isEmpty) return investGenericError;
  final known = investErrors[k] ?? investErrors[_aliases[k]];
  if (known != null) return known;
  if (k.startsWith('incomplete_')) return investErrors['incomplete']!;
  return investGenericError;
}

/// The holder-facing sentence for one of Tally's stable warning codes.
/// Codes can carry diagnostic detail after `:`; that detail never shows.
Msg investWarningMessage(String? warning) {
  final k = warning?.trim() ?? '';
  if (k.isEmpty) return InvestTally.genericWarning;
  final code = k.split(':').first;
  return InvestTally.warnings[code] ?? InvestTally.genericWarning;
}
