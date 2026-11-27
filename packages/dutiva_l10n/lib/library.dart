/// Dutiva Library's catalogue (ADR-0028): a private, encrypted vault for a
/// person's own files. There is no web catalogue to port from, so all of
/// its French is self-authored and marked `[FR self-authored]` where it is
/// defined. Library keeps files people already own; nothing here offers
/// content, and nothing says Dutiva can open what is kept.
library;

import 'src/msg.dart';

export 'src/msg.dart';

part 'src/library/common.dart';
part 'src/library/shelf.dart';
part 'src/library/rules.dart';
part 'src/library/agent.dart';
