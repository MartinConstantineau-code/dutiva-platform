// Signing in with an email code (self-serve, ADR-0026): a new email makes
// the candidate's account. Nothing to sign up for separately, no password.
// Drawn as Wellness draws its sign-in (the founder's direction, 2026-11-24):
// a bar with the mark and the switches, then one soft card on the page.

import 'dart:async';

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app.dart';
import 'brand.dart';
import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.workspace, this.prefs});
  final Workspace workspace;

  /// The device's choices, for the bar's theme and language switches.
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

  @override
  void initState() {
    super.initState();
    final linkFailure = widget.workspace.linkFailure;
    widget.workspace.linkFailure = null;
    _error = switch ((linkFailure?.kind, linkFailure?.code)) {
      (FailureKind.rejected, 'link_expired') => CareersCommon.linkExpired,
      (FailureKind.rejected, _) ||
      (FailureKind.signedOut, _) when linkFailure != null => CareersCommon.badLink,
      (FailureKind.offline, _) => CareersCommon.offline,
      (null, _) => null,
      _ when linkFailure != null => CareersCommon.failed,
      _ => null,
    };
    // A code sent before the browser reloaded the tab: back to entering it.
    final pending = widget.prefs?.pendingCodeEmail;
    if (pending != null) {
      _sentTo = pending;
      _email.text = pending;
    }
    _code.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Msg _failure(Failure f) => switch (f.kind) {
    FailureKind.offline => CareersCommon.offline,
    FailureKind.rejected when f.code == 'rate_limited' => CareersCommon.tooMany,
    FailureKind.rejected => _sentTo == null ? CareersCommon.badEmail : CareersCommon.badCode,
    _ => CareersCommon.failed,
  };

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = CareersCommon.badEmail);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace.core.requestCode(email);
      unawaited(widget.prefs?.setPendingCode(email));
      if (mounted) {
        setState(() {
          _sentTo = email;
          _code.clear();
        });
      }
    } on Failure catch (f) {
      if (mounted) setState(() => _error = _failure(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final email = _sentTo!;
    if (_code.text.trim().length != 6) {
      setState(() => _error = CareersCommon.badCode);
      return;
    }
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
    final t = DutivaTokens.of(context);
    final sent = _sentTo != null;
    final body = TextStyle(color: t.text2, fontSize: TypeScale.body, height: 1.6);
    final card = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: DecoratedBox(
        decoration: softCard(context),
        child: Padding(
          padding: const EdgeInsets.all(Space.xxl),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Align(alignment: Alignment.centerLeft, child: CareersMark(size: 44)),
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text(
                    context.t(sent ? CareersCommon.codeTitle : CareersCommon.signInTitle),
                    style: hrDisplay(
                      size: TypeScale.title + 4,
                      color: t.text1,
                    ).copyWith(letterSpacing: -0.6),
                  ),
                ),
                const SizedBox(height: Space.sm),
                Text(
                  sent
                      ? context.tf(CareersCommon.codeIntro, {'email': _sentTo!})
                      : context.t(CareersCommon.signInIntro),
                  style: body,
                ),
                const SizedBox(height: Space.xl),
                if (!sent)
                  TextField(
                    key: const ValueKey('email'),
                    controller: _email,
                    enabled: !_busy,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(labelText: context.t(CareersCommon.email)),
                  )
                else
                  TextField(
                    key: const ValueKey('code'),
                    controller: _code,
                    enabled: !_busy,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: t.text1,
                      fontSize: 18,
                      letterSpacing: 7.2,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) {
                      if (_code.text.trim().length == 6) _verify();
                    },
                    decoration: InputDecoration(
                      labelText: context.t(CareersCommon.code),
                      hintText: '000000',
                    ),
                  ),
                if (_error != null) FormError(context.t(_error!)),
                const SizedBox(height: Space.md),
                FilledButton(
                  key: ValueKey(sent ? 'verify' : 'send-code'),
                  onPressed: _busy || (sent && _code.text.trim().length != 6)
                      ? null
                      : (sent ? _verify : _send),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_busy) ...[
                        SizedBox.square(
                          dimension: 15,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(t.text3),
                          ),
                        ),
                        const SizedBox(width: Space.sm),
                      ],
                      Flexible(
                        child: Text(
                          context.t(switch ((sent, _busy)) {
                            (false, false) => CareersCommon.sendCode,
                            (false, true) => CareersCommon.sending,
                            (true, false) => CareersCommon.verify,
                            (true, true) => CareersCommon.verifying,
                          }),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (!_busy && !sent) ...[
                        const SizedBox(width: Space.sm),
                        const Icon(LucideIcons.arrowRight, size: 15),
                      ],
                    ],
                  ),
                ),
                if (sent) ...[
                  const SizedBox(height: Space.xs),
                  TextButton.icon(
                    key: const ValueKey('resend-code'),
                    onPressed: _busy ? null : _send,
                    icon: const Icon(LucideIcons.refreshCw, size: 14),
                    label: Text(context.t(CareersCommon.resendCode)),
                  ),
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            unawaited(widget.prefs?.setPendingCode(null));
                            _sentTo = null;
                            _code.clear();
                            _error = null;
                          }),
                    icon: const Icon(LucideIcons.arrowLeft, size: 14),
                    label: Text(context.t(CareersCommon.otherEmail)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    // The keyboard's room, at most half the screen: a mobile browser can
    // report a keyboard nearly the screen's height after the person comes
    // back from another app (Chrome on Android, 2026-11-25). The page never
    // shrinks for it, so the card can't collapse to nothing under the bar.
    final screen = MediaQuery.sizeOf(context).height;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom.clamp(0.0, screen / 2);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            _GateBar(prefs: widget.prefs),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xxl * 2 + keyboard),
                  child: card,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The bar above the card, as Wellness draws it: the mark and the name
/// (on the web, the way back to the job board), then the light-or-dark
/// switch and the language switch.
class _GateBar extends StatelessWidget {
  const _GateBar({required this.prefs});
  final Prefs? prefs;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final fr = Localizations.localeOf(context).languageCode == 'fr';
    final wide = MediaQuery.sizeOf(context).width >= 640;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final prefs = this.prefs;
    final mark = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CareersMark(size: 36),
        if (wide) ...[
          const SizedBox(width: 10),
          Text(
            context.t(CareersCommon.appName),
            style: TextStyle(
              color: t.text1,
              fontSize: TypeScale.body,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.4,
            ),
          ),
        ],
      ],
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: wide ? Space.xl : Space.lg),
            child: Row(
              children: [
                if (kIsWeb)
                  Semantics(
                    link: true,
                    label: context.t(CareersCommon.backToBoard),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Radii.control),
                      onTap: () => launchUrl(
                        // The board is on the site, not the app's host (ADR-0027).
                        Uri.parse(
                          fr ? 'https://dutiva.ca/fr/carrieres' : 'https://dutiva.ca/careers',
                        ),
                        webOnlyWindowName: '_self',
                      ),
                      child: ExcludeSemantics(child: mark),
                    ),
                  )
                else
                  ExcludeSemantics(child: mark),
                const Spacer(),
                if (prefs != null) ...[
                  IconButton.outlined(
                    key: const ValueKey('gate-theme'),
                    tooltip: context.t(CareersCommon.switchTheme),
                    onPressed: () {
                      Feel.selection();
                      prefs.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark);
                    },
                    icon: Icon(dark ? LucideIcons.sun : LucideIcons.moon, size: 15),
                  ),
                  const SizedBox(width: Space.xs),
                  Tooltip(
                    message: context.t(CareersCommon.languageSwitchLabel),
                    child: OutlinedButton(
                      key: const ValueKey('gate-language'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: Space.md),
                      ),
                      onPressed: () {
                        Feel.selection();
                        prefs.setLocale(fr ? supportedLocales.first : supportedLocales.last);
                      },
                      child: Text(
                        context.t(CareersCommon.languageSwitch),
                        style: const TextStyle(
                          fontSize: TypeScale.label,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
