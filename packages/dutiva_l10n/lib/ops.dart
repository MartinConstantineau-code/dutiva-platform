/// Dutiva Ops's catalogue (ADR-0023): the shell, the door, the five
/// destinations, the team, the refusals, and Helm.
///
/// Ops has no web catalogue to port from: every French string here is
/// self-authored and marked so where it is defined. Ops's fact sheet
/// (`docs/FACTS.md` in `dutiva-canada/ops`) governs every claim: Ops keeps
/// the organization's records and points at its books, never replaces
/// them; a filing is filed when a member records it, a minute records a
/// decision and never certifies anything; correspondence is drafted and
/// logged here and sent from the member's own mail.
library;

import 'src/msg.dart';

export 'src/msg.dart';

part 'src/ops/common.dart';
part 'src/ops/home.dart';
part 'src/ops/relationships.dart';
part 'src/ops/work.dart';
part 'src/ops/records.dart';
part 'src/ops/entities.dart';
part 'src/ops/rules.dart';
part 'src/ops/helm.dart';
part 'src/ops/agent.dart';
