import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'atmosphere.dart';
import 'failures.dart';
import 'settings.dart';
import 'vault.dart';

/// Invited email, then the emailed code, in the web's words. Invite-only:
/// the server sends codes only to invited emails.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  Msg? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, {required bool verifying}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on Failure catch (f) {
      setState(
        () => _error = f.kind == FailureKind.rejected
            ? wellnessSignInError(f.code, verifying: verifying)
            : failureMessage(f),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(() async {
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = WellnessCommon.invalidEmail);
      return;
    }
    await widget.vault.requestCode(email);
    setState(() => _codeSent = true);
  }, verifying: false);

  Future<void> _verify() => _run(() async {
    if (_code.text.trim().length != 6) return;
    await widget.vault.verifyCode(_email.text.trim(), _code.text.trim());
  }, verifying: true);

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    return Atmosphere(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(actions: const [SettingsButton()]),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(WellnessSpace.xl),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        context.t(WellnessCommon.appName),
                        style: TextStyle(color: t.accentStrong, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: WellnessSpace.sm),
                      Text(context.t(WellnessCommon.signInTitle), style: text.headlineLarge),
                      const SizedBox(height: WellnessSpace.md),
                      Text(
                        _codeSent
                            ? '${context.t(WellnessCommon.codeSentTo)} ${_email.text.trim()}'
                            : context.t(WellnessCommon.signInIntro),
                        style: text.bodyLarge?.copyWith(color: t.text2),
                      ),
                      const SizedBox(height: WellnessSpace.xl),
                      if (!_codeSent) ...[
                        TextField(
                          controller: _email,
                          enabled: !_busy,
                          autofocus: true,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            labelText: context.t(WellnessCommon.emailLabel),
                          ),
                        ),
                        const SizedBox(height: WellnessSpace.lg),
                        FilledButton(
                          onPressed: _busy ? null : _send,
                          child: Text(
                            context.t(_busy ? WellnessCommon.sending : WellnessCommon.sendCode),
                          ),
                        ),
                      ] else ...[
                        TextField(
                          controller: _code,
                          enabled: !_busy,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _verify(),
                          style: const TextStyle(
                            fontSize: WellnessTypeScale.title,
                            letterSpacing: 6,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                          decoration: InputDecoration(
                            labelText: context.t(WellnessCommon.codeLabel),
                          ),
                        ),
                        const SizedBox(height: WellnessSpace.lg),
                        FilledButton(
                          onPressed: _busy ? null : _verify,
                          child: Text(
                            context.t(_busy ? WellnessCommon.verifying : WellnessCommon.verify),
                          ),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                  _codeSent = false;
                                  _code.clear();
                                  _error = null;
                                }),
                          child: Text(context.t(WellnessCommon.differentEmail)),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: WellnessSpace.lg),
                        Text(
                          context.t(_error!),
                          style: TextStyle(color: t.clay, fontWeight: FontWeight.w500),
                        ),
                      ],
                      const SizedBox(height: WellnessSpace.xxl),
                      Text(
                        context.t(WellnessCommon.disclaimer),
                        style: TextStyle(
                          color: t.text3,
                          fontSize: WellnessTypeScale.label,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
