/// Dutiva HR's catalogue (ADR-0019): the shell, the areas, the statutory
/// estimates and the standing notices.
///
/// Where the HR product's web catalogue (`src/i18n/messages` in
/// `dutiva-canada/hr`) already says it, the string is ported with its
/// authored French. The rest is marked `[FR self-authored]` where it is
/// defined and needs review before release. The HR fact sheet
/// (`docs/CANONICAL_FACTS.md` there) governs every claim: compliance-oriented,
/// never "compliant"; monitored is not covered; never legal advice.
library;

import 'src/msg.dart';

export 'src/msg.dart';

part 'src/hr/advisor.dart';
part 'src/hr/agent.dart';
part 'src/hr/calendar.dart';
part 'src/hr/care.dart';
part 'src/hr/close.dart';
part 'src/hr/stats.dart';
part 'src/hr/hiring.dart';
part 'src/hr/signing.dart';
part 'src/hr/actions.dart';
part 'src/hr/models.dart';
part 'src/hr/common.dart';
part 'src/hr/estimates.dart';
part 'src/hr/fields.dart';
part 'src/hr/flows.dart';
part 'src/hr/settings.dart';
part 'src/hr/compliance.dart';
part 'src/hr/documents.dart';
part 'src/hr/workspace.dart';
