// Signing in with an emailed code, then the organization door: a member in
// no organization names one and starts with an empty workspace (self-serve,
// ADR-0020 decision 6). No demo, no sample data (ADR-0019, decision 5).

import 'package:dutiva_design/door_bar.dart';

import 'dart:async';

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'adaptive.dart';
import 'app.dart';
import 'close.dart' show ClosingOrganizations;
import 'core_port.dart';
import 'screens.dart';
import 'workspace.dart';

/// A form page: a Lora title, its intro and its fields, in a narrow column.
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

/// An error line under a form, announced to screen readers.
class FormError extends StatelessWidget {
  const FormError(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.sm),
    child: Semantics(
      liveRegion: true,
      child: Text(text, style: TextStyle(color: DutivaTokens.of(context).neg)),
    ),
  );
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.workspace, this.prefs});
  final Workspace workspace;

  /// The device's choices; a sent code's email is kept in them briefly.
  final Prefs? prefs;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  String? _sentTo;
  Msg? _error;
  bool _busy = false;

  /// Leaving for the mail app: the keyboard goes down first, so the browser
  /// has no keyboard height to hand back stale on return.
  late final AppLifecycleListener _life = AppLifecycleListener(
    onHide: () => FocusManager.instance.primaryFocus?.unfocus(),
  );

  @override
  void initState() {
    super.initState();
    _life;
    // A code sent before the browser reloaded the tab: back to entering it.
    final pending = widget.prefs?.pendingCodeEmail;
    if (pending != null) {
      _sentTo = pending;
      _email.text = pending;
    }
  }

  @override
  void dispose() {
    _life.dispose();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Msg _failure(Failure f) => switch (f.kind) {
    FailureKind.offline => HrAccess.offline,
    FailureKind.rejected when f.code == 'rate_limited' => HrAccess.tooMany,
    FailureKind.rejected => _sentTo == null ? HrAccess.badEmail : HrAccess.badCode,
    _ => HrAccess.serverError,
  };

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = HrAccess.badEmail);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace.core.requestCode(email);
      unawaited(widget.prefs?.setPendingCode(email));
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
      unawaited(widget.prefs?.setPendingCode(null));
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
        title: context.t(HrAccess.signInTitle),
        intro: context.t(HrAccess.signInIntro),
        children: [
          TextField(
            key: const ValueKey('email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(labelText: context.t(HrAccess.email)),
          ),
          if (_error != null) FormError(context.t(_error!)),
          const SizedBox(height: Space.lg),
          FilledButton(
            key: const ValueKey('send-code'),
            onPressed: _busy ? null : _send,
            child: Text(context.t(HrAccess.sendCode)),
          ),
        ],
      );
    }
    return FormPage(
      title: context.t(HrAccess.codeTitle),
      intro: context.tf(HrAccess.codeIntro, {'email': _sentTo!}),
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
          decoration: InputDecoration(labelText: context.t(HrAccess.code)),
        ),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const ValueKey('verify'),
          onPressed: _busy ? null : _verify,
          child: Text(context.t(HrAccess.verify)),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  unawaited(widget.prefs?.setPendingCode(null));
                  _sentTo = null;
                  _error = null;
                }),
          child: Text(context.t(HrAccess.otherEmail)),
        ),
      ],
    );
  }
}

/// The door: name the organization, start with an empty workspace.
class OrganizationDoor extends StatefulWidget {
  const OrganizationDoor({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<OrganizationDoor> createState() => _OrganizationDoorState();
}

class _OrganizationDoorState extends State<OrganizationDoor> {
  final _name = TextEditingController();
  final _legal = TextEditingController();
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _legal.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final legal = _legal.text.trim();
      await widget.workspace.createOrganization(_name.text, legal.isEmpty ? null : legal);
      Feel.commit();
    } on Failure catch (f) {
      if (!mounted) return;
      setState(
        () => _error = switch (f) {
          Failure(kind: FailureKind.rejected, code: 'waitlist') => HrAccess.waitlist,
          Failure(kind: FailureKind.rejected, code: 'capacity_reached') => HrAccess.capacity,
          Failure(kind: FailureKind.offline) => HrAccess.offline,
          Failure(kind: FailureKind.invalidHr) => ruleMessage(f),
          _ => HrAccess.serverError,
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: context.t(HrAccess.doorTitle),
    intro: context.t(HrAccess.doorIntro),
    children: [
      // An organization this owner closed, still theirs to keep.
      ClosingOrganizations(workspace: widget.workspace),
      TextField(
        key: const ValueKey('org-name'),
        controller: _name,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: context.t(HrAccess.orgName)),
      ),
      const SizedBox(height: Space.md),
      TextField(
        key: const ValueKey('org-legal'),
        controller: _legal,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: context.t(HrAccess.legalName)),
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.lg),
      FilledButton(
        key: const ValueKey('create-org'),
        onPressed: _busy ? null : _create,
        child: Text(context.t(HrAccess.createOrg)),
      ),
      TextButton(
        onPressed: _busy ? null : widget.workspace.signOut,
        child: Text(context.t(HrAccess.signOut)),
      ),
    ],
  );
}
