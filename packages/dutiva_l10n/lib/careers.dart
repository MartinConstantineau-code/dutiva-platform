/// Dutiva Careers' catalogue (ADR-0026): the candidate's app. Its words are
/// the web portal's, ported from `dutiva-canada/hr`
/// (`src/i18n/messages/careers`), where it says them; new French is marked
/// `[FR self-authored]` where it is defined. Dutiva Web's fact sheet
/// (`docs/CANONICAL_FACTS.md` in `dutiva-canada/hr`) governs every claim:
/// the AI tools draft and coach, they never invent experience, and nothing
/// here promises a hiring outcome.
library;

import 'src/msg.dart';

export 'src/msg.dart';

part 'src/careers/common.dart';
part 'src/careers/board.dart';
part 'src/careers/profile.dart';
part 'src/careers/claire.dart';
part 'src/careers/agent.dart';
part 'src/careers/assistant.dart';
part 'src/careers/rules.dart';
