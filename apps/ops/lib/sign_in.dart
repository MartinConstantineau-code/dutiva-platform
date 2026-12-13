// Signing in with an email code, then the door: name the organization and
// open its records (self-serve, ADR-0023). Nothing to sign up for separately.

import 'package:dutiva_design/door_bar.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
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
        (FailureKind.rejected, 'link_expired') => OpsCommon.linkExpired,
        (FailureKind.rejected, 'bad_link') || (FailureKind.signedOut, _) => OpsCommon.badLink,
        (FailureKind.offline, _) => OpsCommon.offline,
        _ => OpsCommon.serverError,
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
    FailureKind.offline => OpsCommon.offline,
    FailureKind.rejected when f.code == 'rate_limited' => OpsCommon.tooMany,
    FailureKind.rejected => _sentTo == null ? OpsCommon.badEmail : OpsCommon.badCode,
    _ => OpsCommon.serverError,
  };

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = OpsCommon.badEmail);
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
        title: context.t(OpsCommon.signInTitle),
        intro: context.t(OpsCommon.signInIntro),
        children: [
          TextField(
            key: const ValueKey('email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(labelText: context.t(OpsCommon.email)),
          ),
          if (_error != null) FormError(context.t(_error!)),
          const SizedBox(height: Space.lg),
          FilledButton(
            key: const ValueKey('send-code'),
            onPressed: _busy ? null : _send,
            child: Text(context.t(OpsCommon.sendCode)),
          ),
        ],
      );
    }
    return FormPage(
      title: context.t(OpsCommon.codeTitle),
      intro: context.tf(OpsCommon.codeIntro, {'email': _sentTo!}),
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
          decoration: InputDecoration(labelText: context.t(OpsCommon.code)),
        ),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const ValueKey('verify'),
          onPressed: _busy ? null : _verify,
          child: Text(context.t(OpsCommon.verify)),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _sentTo = null;
                  _error = null;
                }),
          child: Text(context.t(OpsCommon.otherEmail)),
        ),
      ],
    );
  }
}

/// The door: name the organization, open its records.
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
    title: context.t(OpsCommon.doorTitle),
    intro: context.t(OpsCommon.doorIntro),
    children: [
      TextField(
        key: const ValueKey('org-name'),
        controller: _name,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (_) => _create(),
        decoration: InputDecoration(labelText: context.t(OpsCommon.orgName)),
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.lg),
      FilledButton(
        key: const ValueKey('create-org'),
        onPressed: _busy ? null : _create,
        child: Text(context.t(OpsCommon.createOrg)),
      ),
      TextButton(
        onPressed: _busy ? null : widget.workspace.signOut,
        child: Text(context.t(OpsCommon.signOut)),
      ),
    ],
  );
}

/// An organization that is closing (Ops's 0005): said plainly, with its
/// purge day. An owner may keep it until then; anyone may work in another
/// of their organizations or sign out.
class ClosingDoor extends StatefulWidget {
  const ClosingDoor({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<ClosingDoor> createState() => _ClosingDoorState();
}

class _ClosingDoorState extends State<ClosingDoor> {
  Msg? _error;
  bool _busy = false;

  Future<void> _run(Future<void> Function() act) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await act();
      Feel.commit();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final m = w.active;
    final owner = m?.role == 'owner';
    final purge = dayPart(m?.purgeAfter);
    return FormPage(
      title: context.tf(OpsLeaving.closingTitle, {'name': m?.name ?? ''}),
      intro: [
        if (purge != null)
          context.tf(OpsLeaving.closingBody, {'day': formatDay(purge, french: context.isFrench)}),
        context.t(owner ? OpsLeaving.closingOwner : OpsLeaving.closingOther),
      ].join(' '),
      children: [
        for (final other in w.memberships)
          if (other.organizationId != m?.organizationId && !other.expired && !other.closing)
            ListTile(
              key: ValueKey('switch-${other.organizationId}'),
              contentPadding: EdgeInsets.zero,
              title: Text(other.name),
              subtitle: Text(context.t(OpsCommon.switchOrg)),
              onTap: _busy ? null : () => _run(() => w.switchTo(other.organizationId)),
            ),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.lg),
        if (owner)
          FilledButton(
            key: const ValueKey('keep-org'),
            onPressed: _busy ? null : () => _run(w.cancelClose),
            child: Text(context.t(OpsLeaving.keepIt)),
          )
        else
          FilledButton(
            key: const ValueKey('closing-check'),
            onPressed: _busy ? null : () => _run(w.checkDoor),
            child: Text(context.t(OpsCommon.checkAgain)),
          ),
        TextButton(
          key: const ValueKey('closing-sign-out'),
          onPressed: _busy ? null : w.signOut,
          child: Text(context.t(OpsCommon.signOut)),
        ),
      ],
    );
  }
}

/// An access window that has passed (ADR-0023, decision 1): said plainly,
/// with the way out. The member can check again (an owner may have
/// extended it), work in another of their organizations, or leave.
class ExpiredDoor extends StatefulWidget {
  const ExpiredDoor({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<ExpiredDoor> createState() => _ExpiredDoorState();
}

class _ExpiredDoorState extends State<ExpiredDoor> {
  Msg? _error;
  bool _busy = false;

  Future<void> _run(Future<void> Function() act) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await act();
      Feel.commit();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final m = w.active;
    final name = m?.name ?? '';
    final ended = dayPart(m?.accessExpiresAt);
    return FormPage(
      title: context.t(OpsCommon.expiredTitle),
      intro: ended == null
          ? context.tf(OpsCommon.expiredBodyNoDay, {'name': name})
          : context.tf(OpsCommon.expiredBody, {
              'name': name,
              'day': formatDay(ended, french: context.isFrench),
            }),
      children: [
        for (final other in w.memberships)
          if (other.organizationId != m?.organizationId && !other.expired)
            ListTile(
              key: ValueKey('switch-${other.organizationId}'),
              contentPadding: EdgeInsets.zero,
              title: Text(other.name),
              subtitle: Text(context.t(OpsCommon.switchOrg)),
              onTap: _busy ? null : () => _run(() => w.switchTo(other.organizationId)),
            ),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const ValueKey('check-again'),
          onPressed: _busy ? null : () => _run(w.checkDoor),
          child: Text(context.t(OpsCommon.checkAgain)),
        ),
        const SizedBox(height: Space.sm),
        OutlinedButton(
          key: const ValueKey('expired-leave'),
          onPressed: _busy ? null : () => _run(w.leaveOrganization),
          child: Text(context.t(OpsCommon.leave)),
        ),
        TextButton(
          key: const ValueKey('expired-sign-out'),
          onPressed: _busy ? null : w.signOut,
          child: Text(context.t(OpsCommon.signOut)),
        ),
      ],
    );
  }
}
