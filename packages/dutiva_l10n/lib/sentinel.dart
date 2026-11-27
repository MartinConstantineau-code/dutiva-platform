/// Dutiva Sentinel's catalogue (ADR-0024): the shell, the door, the five
/// destinations, settings and the core's refusals.
///
/// Sentinel has no web catalogue to port from: every French string here is
/// self-authored and marked so where it is defined. Sentinel's fact sheet
/// (`docs/FACTS.md` in `dutiva-canada/cyber-security`) governs every claim:
/// informational tooling; a clean board means nothing detected, never that
/// anything is safe; nothing is fixed, blocked or changed outside Sentinel.
library;

import 'src/msg.dart';

export 'src/msg.dart';

part 'src/sentinel/common.dart';
part 'src/sentinel/estate.dart';
part 'src/sentinel/findings.dart';
part 'src/sentinel/standing.dart';
part 'src/sentinel/rules.dart';
part 'src/sentinel/vigil.dart';
part 'src/sentinel/agent.dart';
