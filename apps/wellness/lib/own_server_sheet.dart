// "Your own server" (ADR-0012, decision 4): a sheet on phones, a dialog on
// wide windows. The member pastes the connect link their server's setup
// gave them (`https://…/app/?server=…&key=…`) and the app reads the
// address and public key out of it, so nobody types a key; both fields
// sit under "Advanced" for whoever wants to see or change them. Only an
// `https` server is accepted. Nothing is kept here: the caller keeps the
// server and opens the app again against it.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';

import 'own_server.dart';

/// Asks for a server of the member's own; null when they leave it.
Future<OwnServer?> showOwnServerSheet(BuildContext context, {OwnServer? current}) {
  final form = OwnServerForm(current: current);
  if (MediaQuery.sizeOf(context).width >= wellnessWideBreakpoint) {
    return showDialog<OwnServer>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(child: form),
        ),
      ),
    );
  }
  return showModalBottomSheet<OwnServer>(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    // Clear of the keyboard, as a form in a sheet must be.
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: SingleChildScrollView(child: form),
    ),
  );
}

class OwnServerForm extends StatefulWidget {
  const OwnServerForm({super.key, this.current});
  final OwnServer? current;

  @override
  State<OwnServerForm> createState() => _OwnServerFormState();
}

class _OwnServerFormState extends State<OwnServerForm> {
  final _link = TextEditingController();
  late final _url = TextEditingController(text: widget.current?.url ?? '');
  late final _key = TextEditingController(text: widget.current?.key ?? '');

  /// The link pasted could not be read.
  bool _linkBad = false;

  /// The server the link named, said under the field.
  String? _linkHost;

  @override
  void dispose() {
    _link.dispose();
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  void _linkChanged(String text) {
    final server = text.trim().isEmpty ? null : parseConnectLink(text);
    setState(() {
      _linkBad = text.trim().isNotEmpty && server == null;
      _linkHost = server?.host;
      if (server != null) {
        _url.text = server.url;
        _key.text = server.key;
      }
    });
  }

  OwnServer? get _server {
    final url = ownServerAddress(_url.text);
    final key = _key.text.trim();
    if (url == null || key.isEmpty || key.contains(RegExp(r'\s'))) return null;
    return OwnServer(url: url, key: key);
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final urlBad = _url.text.trim().isNotEmpty && ownServerAddress(_url.text) == null;
    final server = _server;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          WellnessSpace.xl,
          WellnessSpace.sm,
          WellnessSpace.xl,
          WellnessSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(LucideIcons.server, color: t.accentStrong),
                const SizedBox(width: WellnessSpace.sm),
                Expanded(
                  child: Text(
                    context.t(WellnessMind.ownTitle),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: WellnessSpace.sm),
            Text(
              '${context.t(WellnessMind.ownLine)} ${context.t(WellnessMind.ownSheetIntro)}',
              style: TextStyle(color: t.text2, height: 1.5),
            ),
            const SizedBox(height: WellnessSpace.lg),
            TextField(
              key: const ValueKey('server-link'),
              controller: _link,
              keyboardType: TextInputType.url,
              autocorrect: false,
              onChanged: _linkChanged,
              decoration: InputDecoration(
                labelText: context.t(WellnessMind.connectLink),
                prefixIcon: const Icon(LucideIcons.link, size: 18),
                errorText: _linkBad ? context.t(WellnessMind.connectLinkBad) : null,
                errorMaxLines: 2,
                helperText: _linkHost == null
                    ? null
                    : context.tf(WellnessMind.linkReads, {'host': _linkHost!}),
              ),
            ),
            const SizedBox(height: WellnessSpace.sm),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                expansionAnimationStyle: motionStyle(context),
                key: const ValueKey('server-advanced'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: WellnessSpace.sm),
                leading: Icon(LucideIcons.settings2, color: t.text2),
                title: Text(context.t(WellnessMind.advanced)),
                // The fields stay filled while folded: the link fills them.
                maintainState: true,
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const ValueKey('server-url'),
                    controller: _url,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: context.t(WellnessMind.serverUrl),
                      hintText: 'https://',
                      errorText: urlBad ? context.t(WellnessMind.serverUrlBad) : null,
                      errorMaxLines: 2,
                    ),
                  ),
                  const SizedBox(height: WellnessSpace.md),
                  TextField(
                    key: const ValueKey('server-key'),
                    controller: _key,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: context.t(WellnessMind.serverKey)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: WellnessSpace.sm),
            Text(
              context.t(WellnessMind.ownSignInNote),
              style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.5),
            ),
            const SizedBox(height: WellnessSpace.lg),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: WellnessSpace.sm,
              runSpacing: WellnessSpace.sm,
              children: [
                TextButton(
                  key: const ValueKey('server-cancel'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.t(WellnessCommon.cancel)),
                ),
                FilledButton.icon(
                  key: const ValueKey('server-save'),
                  onPressed: server == null ? null : () => Navigator.of(context).pop(server),
                  icon: const Icon(LucideIcons.plug, size: 16),
                  label: Text(context.t(WellnessMind.connect)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
