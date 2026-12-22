// The honest synchronization state of one member-owned row. The server's
// refusal code is transport state, never member-facing copy; the member sees
// the same bilingual explanation in every place the row appears.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

/// One row's pending/refused/conflicted synchronization explanation.
class SyncStateLine extends StatelessWidget {
  const SyncStateLine({
    super.key,
    required this.stateKey,
    required this.pendingSync,
    required this.syncError,
    this.pendingMessage = WellnessToday.syncPending,
    this.conflictMessage = WellnessToday.syncConflict,
    this.refusedMessage = WellnessToday.syncRefused,
  });

  /// The key on the explanation text, for accessibility and tests.
  final Key stateKey;

  /// Whether this device still holds an unadmitted version.
  final bool pendingSync;

  /// The core's durable refusal code, never shown itself.
  final String? syncError;

  /// The member-facing words for each synchronization state.
  final Msg pendingMessage;

  /// The conflict explanation.
  final Msg conflictMessage;

  /// The other-refusal explanation.
  final Msg refusedMessage;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final error = syncError;
    final Msg? message;
    final Color color;
    if (error != null) {
      message = switch (error) {
        'sync_conflict' => conflictMessage,
        _ => refusedMessage,
      };
      color = t.neg;
    } else if (pendingSync) {
      message = pendingMessage;
      color = t.text3;
    } else {
      message = null;
      color = t.text3;
    }
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.xs),
      child: Text(
        context.t(message),
        key: stateKey,
        style: TextStyle(color: color, fontSize: WellnessTypeScale.label, height: 1.5),
      ),
    );
  }
}
