import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';

/// A status in its one fixed colour: a small outlined chip.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final c = t.status(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: c),
      ),
      child: Text(
        context.t(statusLabel(status)),
        style: TextStyle(color: c, fontSize: TypeScale.label, fontWeight: FontWeight.w600),
      ),
    );
  }
}
