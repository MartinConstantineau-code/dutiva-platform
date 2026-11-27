/// Dutiva Wellness's shared catalogue, ported from the web app: the brand,
/// the standing notices, sign-in and the shell ([WellnessCommon]), what the
/// web says about Mira's memories ([WellnessMemoryText]), the copy rule's
/// words that never appear ([wellnessBannedIn]), and the sentence for a
/// sign-in failure ([wellnessSignInError]).
///
/// Wellness's French is self-authored on the web too, so all of it needs
/// review before release. Screen-specific catalogues (today, the guide,
/// the community, Mira's practices) move over with their screens.
library;

import 'src/access.dart';
import 'src/msg.dart';

export 'src/msg.dart';

part 'src/wellness/agent.dart';
part 'src/wellness/common.dart';
part 'src/wellness/access.dart';
part 'src/wellness/community.dart';
part 'src/wellness/guide.dart';
part 'src/wellness/memories.dart';
part 'src/wellness/june.dart';
part 'src/wellness/mind.dart';
part 'src/wellness/mira.dart';
part 'src/wellness/own_voice.dart';
part 'src/wellness/phone_mind.dart';
part 'src/wellness/practice.dart';
part 'src/wellness/record.dart';
part 'src/wellness/reminders.dart';
part 'src/wellness/story.dart';
part 'src/wellness/today.dart';
part 'src/wellness/vocabulary.dart';
part 'src/wellness/voice.dart';

/// The sentence for a failed sign-in step, from the GoTrue `error_code` the
/// core passes on; an unknown code reads as that step failing ([verifying]
/// the code, or sending it). Raw server text never shows.
Msg wellnessSignInError(String? code, {required bool verifying}) => switch (code?.trim()) {
  'otp_expired' || 'invalid_credentials' || 'code_invalid' => WellnessCommon.codeFailed,
  'otp_disabled' ||
  'signup_disabled' ||
  'user_not_found' ||
  'invite_only' => WellnessCommon.inviteBody,
  'email_address_invalid' || 'validation_failed' => WellnessCommon.invalidEmail,
  _ => verifying ? WellnessCommon.codeFailed : WellnessCommon.sendFailed,
};
