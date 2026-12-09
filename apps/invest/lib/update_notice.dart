// A newer build on the server, told once per session (ADR-0008's web app):
// one quiet line at Today's top, a tap reloads. The running copy reads its
// own stamp from the page's meta and asks the server for the page fresh;
// only a real difference shows the line, a failed fetch never does.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'build_stamp.dart';
import 'strings.dart';

class UpdateNotice extends StatefulWidget {
  const UpdateNotice({super.key});

  @override
  State<UpdateNotice> createState() => _UpdateNoticeState();
}

class _UpdateNoticeState extends State<UpdateNotice> {
  /// Checked once per session: the stamp does not move while the app runs.
  static bool _checked = false;
  bool _newer = false;

  @override
  void initState() {
    super.initState();
    if (_checked) return;
    _checked = true;
    final own = ownBuildStamp();
    if (own == null) return;
    serverBuildStamp().then((server) {
      if (mounted && server != null && server != own) {
        setState(() => _newer = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_newer) return const SizedBox.shrink();
    final t = DutivaTokens.of(context);
    return Padding(
      key: const ValueKey('update-notice'),
      padding: const EdgeInsets.only(bottom: Space.md),
      child: InkWell(
        onTap: () {
          Feel.commit();
          reloadForUpdate();
        },
        borderRadius: BorderRadius.circular(Radii.panel),
        child: Container(
          padding: const EdgeInsets.all(Space.md),
          decoration: BoxDecoration(
            color: t.signalSoft,
            borderRadius: BorderRadius.circular(Radii.panel),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.refreshCw, size: 16, color: t.signal),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  context.t(S.updateReady),
                  style: TextStyle(color: t.text1, fontSize: TypeScale.bodySmall),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
