// Signing in with an email code, then the door: name the organization and
// open its estate (self-serve, ADR-0024). Nothing to sign up for separately.

import 'package:dutiva_design/door_bar.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

/// A centred form page: title, intro, then its fields.
class FormPage extends StatelessWidget {
  const FormPage({super.key, required this.title, required this.intro, required this.children});

  final String title;
  final String intro;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // The keyboard's room, at most half the screen: a mobile browser can
    // report a keyboard nearly the screen's height after the person comes
    // back from another app (Chrome on Android, 2026-11-25). The page never
    // shrinks for it, so the form can't collapse to nothing.
    final screen = MediaQuery.sizeOf(context).height;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom.clamp(0.0, screen / 2);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            if (DoorBarScope.maybeOf(context) case final door?) door.bar(context),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ListView(
                    shrinkWrap: true,
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.lg + keyboard),
                    children: [
                      Semantics(
                        header: true,
                        child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
                      ),
                      const SizedBox(height: Space.sm),
                      Quiet(intro),
                      const SizedBox(height: Space.lg),
                      ...children,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  String? _sentTo;
  Msg? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final f = widget.workspace.linkFailure;
    if (f != null) {
      _error = switch ((f.kind, f.code)) {
        (FailureKind.rejected, 'link_expired') => SentinelCommon.linkExpired,
        (FailureKind.rejected, 'bad_link') || (FailureKind.signedOut, _) => SentinelCommon.badLink,
        _ => SentinelCommon.serverError,
      };
      widget.workspace.linkFailure = null;
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Msg _failure(Failure f) => switch (f.kind) {
    FailureKind.offline => SentinelCommon.offline,
    FailureKind.rejected when f.code == 'rate_limited' => SentinelCommon.tooMany,
    FailureKind.rejected => _sentTo == null ? SentinelCommon.badEmail : SentinelCommon.badCode,
    _ => SentinelCommon.serverError,
  };

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = SentinelCommon.badEmail);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace.core.requestCode(email);
      setState(() => _sentTo = email);
    } on Failure catch (f) {
      setState(() => _error = _failure(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final email = _sentTo!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace.core.verifyCode(email, _code.text.trim());
      Feel.commit();
      await widget.workspace.signedIn(email);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = _failure(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_sentTo == null) {
      return FormPage(
        title: context.t(SentinelCommon.signInTitle),
        intro: context.t(SentinelCommon.signInIntro),
        children: [
          TextField(
            key: const ValueKey('email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(labelText: context.t(SentinelCommon.email)),
          ),
          if (_error != null) FormError(context.t(_error!)),
          const SizedBox(height: Space.lg),
          FilledButton(
            key: const ValueKey('send-code'),
            onPressed: _busy ? null : _send,
            child: Text(context.t(SentinelCommon.sendCode)),
          ),
        ],
      );
    }
    return FormPage(
      title: context.t(SentinelCommon.codeTitle),
      intro: context.tf(SentinelCommon.codeIntro, {'email': _sentTo!}),
      children: [
        TextField(
          key: const ValueKey('code'),
          controller: _code,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _verify(),
          decoration: InputDecoration(labelText: context.t(SentinelCommon.code)),
        ),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const ValueKey('verify'),
          onPressed: _busy ? null : _verify,
          child: Text(context.t(SentinelCommon.verify)),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _sentTo = null;
                  _error = null;
                }),
          child: Text(context.t(SentinelCommon.otherEmail)),
        ),
      ],
    );
  }
}

/// The door: name the organization, open its estate.
class OrganizationDoor extends StatefulWidget {
  const OrganizationDoor({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<OrganizationDoor> createState() => _OrganizationDoorState();
}

class _OrganizationDoorState extends State<OrganizationDoor> {
  final _name = TextEditingController();
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace.createOrganization(_name.text);
      Feel.commit();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: context.t(SentinelCommon.doorTitle),
    intro: context.t(SentinelCommon.doorIntro),
    children: [
      TextField(
        key: const ValueKey('org-name'),
        controller: _name,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (_) => _create(),
        decoration: InputDecoration(labelText: context.t(SentinelCommon.orgName)),
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.lg),
      FilledButton(
        key: const ValueKey('create-org'),
        onPressed: _busy ? null : _create,
        child: Text(context.t(SentinelCommon.createOrg)),
      ),
      TextButton(
        onPressed: _busy ? null : widget.workspace.signOut,
        child: Text(context.t(SentinelCommon.signOut)),
      ),
    ],
  );
}
