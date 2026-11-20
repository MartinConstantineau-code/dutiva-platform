import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'book.dart';
import 'failures.dart';
import 'settings.dart';
import 'strings.dart';

/// Email → emailed code. Invite-only: the server sends codes only to
/// invited emails, and the copy says so without confirming who is invited.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.book});
  final Book book;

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

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on Failure catch (f) {
      setState(() => _error = failureMessage(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(() async {
    if (_email.text.trim().isEmpty) return;
    await widget.book.requestCode(_email.text.trim());
    setState(() => _codeSent = true);
  });

  Future<void> _verify() => _run(() async {
    if (_code.text.trim().length != 6) return;
    await widget.book.verifyCode(_email.text.trim(), _code.text.trim());
  });

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Scaffold(
      appBar: AppBar(actions: const [SettingsButton()]),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      context.t(S.appName),
                      style: TextStyle(color: t.signal, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: Space.sm),
                    Text(
                      context.t(S.signInTitle),
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      _codeSent
                          ? context.tf(S.codeSent, {'email': _email.text.trim()})
                          : context.t(S.signInBody),
                      style: TextStyle(color: t.text2, height: 1.4),
                    ),
                    const SizedBox(height: Space.xl),
                    if (!_codeSent) ...[
                      TextField(
                        controller: _email,
                        enabled: !_busy,
                        autofocus: true,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(labelText: context.t(S.email)),
                      ),
                      const SizedBox(height: Space.lg),
                      FilledButton(
                        onPressed: _busy ? null : _send,
                        child: Text(context.t(S.sendCode)),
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
                        style: dataStyle(size: TypeScale.input).copyWith(letterSpacing: 6),
                        decoration: InputDecoration(labelText: context.t(S.code)),
                      ),
                      const SizedBox(height: Space.lg),
                      FilledButton(
                        onPressed: _busy ? null : _verify,
                        child: Text(context.t(S.verify)),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _codeSent = false;
                                _code.clear();
                              }),
                        child: Text(context.t(S.otherEmail)),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: Space.lg),
                      Text(context.t(_error!), style: TextStyle(color: t.neg)),
                    ],
                    const SizedBox(height: Space.xxl),
                    Text(
                      context.t(S.disclaimer),
                      style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
