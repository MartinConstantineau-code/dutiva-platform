// Member-owned AI endpoint and consent controls. These controls disclose what
// may leave the device; they never expose or re-display endpoint credentials.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'ui.dart';
import 'workspace.dart';

class AiSettingsPanel extends StatefulWidget {
  const AiSettingsPanel({super.key, required this.workspace});

  final Workspace workspace;

  @override
  State<AiSettingsPanel> createState() => _AiSettingsPanelState();
}

class _AiSettingsPanelState extends State<AiSettingsPanel> {
  late final TextEditingController _url;
  late final TextEditingController _model;
  late final TextEditingController _key;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final endpoint = widget.workspace.aiSettings?.endpoint;
    _url = TextEditingController(text: endpoint?.url ?? '');
    _model = TextEditingController(text: endpoint?.model ?? '');
    _key = TextEditingController();
  }

  @override
  void dispose() {
    _url.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _saveEndpoint() async {
    final key = _key.text.trim();
    final savedText = context.t(EconomieCommon.endpointSaved);
    final failedText = context.t(EconomieCommon.endpointSaveFailed);
    try {
      setState(() => _busy = true);
      await widget.workspace.core.aiSetEndpoint(
        AiEndpointInput(
          url: _url.text.trim(),
          model: _model.text.trim(),
          key: key.isEmpty ? null : key,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      _key.clear();
      await widget.workspace.reload();
      _notice(savedText);
    } on Object {
      _notice(failedText);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearEndpoint() async {
    final clearedText = context.t(EconomieCommon.endpointCleared);
    final failedText = context.t(EconomieCommon.endpointClearFailed);
    final confirmed = await showAdaptiveDialog<bool>(
      animationStyle: motionStyle(context),
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: Text(dialogContext.t(EconomieCommon.clearEndpoint)),
        content: Text(dialogContext.t(EconomieCommon.clearEndpointConfirm)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.t(EconomieCommon.cancel)),
          ),
          FilledButton(
            key: const ValueKey('confirm-clear-ai-endpoint'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.t(EconomieCommon.clearEndpoint)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      setState(() => _busy = true);
      await widget.workspace.core.aiClearEndpoint(DateTime.now().millisecondsSinceEpoch);
      _url.clear();
      _model.clear();
      _key.clear();
      await widget.workspace.reload();
      _notice(clearedText);
    } on Object {
      _notice(failedText);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setConsent(bool allow, AiEndpointReport endpoint) async {
    final consentFailedText = context.t(EconomieCommon.aiConsentFailed);
    if (!allow) {
      try {
        setState(() => _busy = true);
        await widget.workspace.core.aiSetConsent(
          AiConsentInput(
            mode: AiExecutionMode.ownEndpoint,
            consented: false,
            nowMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        await widget.workspace.reload();
      } on Object {
        _notice(consentFailedText);
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
    final accepted = await showAdaptiveDialog<bool>(
      animationStyle: motionStyle(context),
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: Text(dialogContext.t(EconomieCommon.aiDataDisclosureTitle)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                dialogContext.tf(EconomieCommon.aiDataDisclosureBody, {'endpoint': endpoint.host}),
              ),
              const SizedBox(height: Space.sm),
              Quiet(dialogContext.t(EconomieCommon.aiNoAutomaticUse)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.t(EconomieCommon.cancel)),
          ),
          FilledButton(
            key: const ValueKey('accept-ai-endpoint-consent'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.t(EconomieCommon.understandAiConsent)),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    try {
      setState(() => _busy = true);
      await widget.workspace.core.aiSetConsent(
        AiConsentInput(
          mode: AiExecutionMode.ownEndpoint,
          consented: true,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await widget.workspace.reload();
    } on Object {
      _notice(consentFailedText);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.workspace.aiSettings;
    final endpoint = settings?.endpoint;
    final consent = settings?.ownEndpointConsent == AiConsentState.given;
    return EconomieCard(
      title: context.t(EconomieCommon.aiInsights),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Quiet(context.t(EconomieCommon.aiInsightsBody)),
          const SizedBox(height: Space.md),
          Row(
            children: [
              Icon(LucideIcons.cpu, size: 18, color: EconomieTokens.of(context).text2),
              const SizedBox(width: Space.xs),
              Expanded(child: Quiet(context.t(EconomieCommon.aiDeviceUnavailable))),
            ],
          ),
          const SizedBox(height: Space.lg),
          Text(
            context.t(EconomieCommon.aiEndpointMode),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: Space.xs),
          Quiet(context.t(EconomieCommon.aiEndpointBody)),
          const SizedBox(height: Space.md),
          TextField(
            key: const ValueKey('ai-endpoint-url'),
            controller: _url,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(labelText: context.t(EconomieCommon.endpointAddress)),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            key: const ValueKey('ai-endpoint-model'),
            controller: _model,
            enabled: !_busy,
            autocorrect: false,
            decoration: InputDecoration(labelText: context.t(EconomieCommon.endpointModel)),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            key: const ValueKey('ai-endpoint-key'),
            controller: _key,
            enabled: !_busy,
            obscureText: true,
            autocorrect: false,
            decoration: InputDecoration(labelText: context.t(EconomieCommon.endpointKey)),
          ),
          const SizedBox(height: Space.xs),
          Quiet(context.t(EconomieCommon.endpointKeyHelp)),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              FilledButton.tonal(
                key: const ValueKey('save-ai-endpoint'),
                onPressed: _busy ? null : _saveEndpoint,
                child: Text(context.t(EconomieCommon.saveEndpoint)),
              ),
              if (endpoint != null)
                TextButton(
                  key: const ValueKey('clear-ai-endpoint'),
                  onPressed: _busy ? null : _clearEndpoint,
                  child: Text(context.t(EconomieCommon.clearEndpoint)),
                ),
            ],
          ),
          if (endpoint != null) ...[
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                Chip(
                  label: Text(
                    endpoint.network == AiEndpointNetwork.cloud
                        ? context.t(EconomieCommon.endpointCloudLabel)
                        : context.t(EconomieCommon.endpointPrivateLabel),
                  ),
                ),
                Chip(label: Text(endpoint.host)),
                Chip(label: Text(endpoint.model)),
              ],
            ),
            const SizedBox(height: Space.xs),
            Quiet(
              endpoint.credentialState == AiCredentialState.present
                  ? context.t(EconomieCommon.endpointCredentialSaved)
                  : context.t(EconomieCommon.endpointNoCredential),
            ),
            const SizedBox(height: Space.sm),
            SwitchListTile.adaptive(
              key: const ValueKey('ai-endpoint-consent'),
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(EconomieCommon.consentEndpoint)),
              subtitle: Text(
                consent
                    ? context.t(EconomieCommon.aiConsentGiven)
                    : context.t(EconomieCommon.aiConsentOff),
              ),
              value: consent,
              onChanged: _busy ? null : (value) => _setConsent(value, endpoint),
            ),
            if (consent)
              TextButton(
                key: const ValueKey('revoke-ai-consent'),
                onPressed: _busy ? null : () => _setConsent(false, endpoint),
                child: Text(context.t(EconomieCommon.revokeAiConsent)),
              ),
          ] else ...[
            const SizedBox(height: Space.sm),
            Quiet(context.t(EconomieCommon.aiConsentOff)),
          ],
          if (settings != null) ...[
            const SizedBox(height: Space.sm),
            Quiet(
              context.tf(EconomieCommon.aiAuditCount, {
                'count': sensitiveCount(context, settings.validatedGenerationCount),
              }),
            ),
          ],
        ],
      ),
    );
  }
}
