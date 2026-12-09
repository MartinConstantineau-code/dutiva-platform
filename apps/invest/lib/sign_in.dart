import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'book.dart';
import 'failures.dart';
import 'settings.dart';
import 'strings.dart';

/// Email → emailed sign-in link. Invite-only: the server sends links only
/// to invited emails, and the copy says so without confirming who is
/// invited. The link opens this app on a phone or tablet (App Links,
/// Universal Links) and the web app elsewhere; either signs in from it.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.book});
  final Book book;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  Msg? _note;
  Msg? _error;

  @override
  void initState() {
    super.initState();
    // The link this build opened with did not sign in: say why, once.
    final f = widget.book.linkFailure;
    widget.book.linkFailure = null;
    if (f != null) _error = _messageFor(f);
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  static Msg _messageFor(Failure f) => switch ((f.kind, f.code)) {
    (FailureKind.rejected, 'link_expired') => S.linkExpired,
    (FailureKind.rejected, 'bad_link') || (FailureKind.signedOut, _) => S.badLink,
    (FailureKind.rejected, 'rate_limited') => S.linkRateLimited,
    _ => failureMessage(f),
  };

  Future<void> _send({bool again = false}) async {
    final email = _email.text.trim();
    if (email.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      await widget.book.requestLink(email);
      Feel.commit();
      setState(() {
        _sent = true;
        _note = again ? S.linkResent : null;
      });
    } on Failure catch (f) {
      setState(() => _error = _messageFor(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6 || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      await widget.book.signInWithCode(_email.text.trim(), code);
      Feel.commit();
    } on Failure catch (f) {
      setState(
        () => _error = switch ((f.kind, f.code)) {
          (FailureKind.rejected, 'rate_limited') => S.linkRateLimited,
          (FailureKind.rejected, _) || (FailureKind.signedOut, _) => S.wrongCode,
          _ => failureMessage(f),
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
                      context.t(_sent ? S.checkEmail : S.signInTitle),
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      _sent
                          ? context.tf(S.linkSent, {'email': _email.text.trim()})
                          : context.t(S.signInBody),
                      style: TextStyle(color: t.text2, height: 1.4),
                    ),
                    const SizedBox(height: Space.xl),
                    if (!_sent) ...[
                      TextField(
                        key: const ValueKey('sign-in-email'),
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
                        child: Text(context.t(S.sendLink)),
                      ),
                    ] else ...[
                      Text(
                        context.t(S.linkSentHint),
                        style: TextStyle(color: t.text3, height: 1.4),
                      ),
                      const SizedBox(height: Space.lg),
                      // The code cannot be burnt by an email app's prefetch,
                      // which a single-use link can.
                      TextField(
                        key: const ValueKey('sign-in-code'),
                        controller: _code,
                        enabled: !_busy,
                        keyboardType: TextInputType.number,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        maxLength: 6,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _verify(),
                        decoration: InputDecoration(
                          labelText: context.t(S.signInCode),
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      FilledButton(
                        key: const ValueKey('sign-in-verify'),
                        onPressed: _busy ? null : _verify,
                        child: Text(context.t(S.signInWithCode)),
                      ),
                      const SizedBox(height: Space.lg),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _send(again: true),
                        child: Text(context.t(S.resendLink)),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _sent = false;
                                _note = null;
                                _error = null;
                              }),
                        child: Text(context.t(S.otherEmail)),
                      ),
                    ],
                    if (_note != null) ...[
                      const SizedBox(height: Space.lg),
                      Text(context.t(_note!), style: TextStyle(color: t.text2)),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: Space.lg),
                      Text(
                        context.t(_error!),
                        key: const ValueKey('sign-in-error'),
                        style: TextStyle(color: t.neg),
                      ),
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
