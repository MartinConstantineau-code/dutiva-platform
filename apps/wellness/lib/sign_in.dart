import 'dart:async';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'restart.dart';
import 'settings.dart';
import 'vault.dart';

/// Email, then the emailed code. Drawn as the web portal drew
/// its sign-in (the Wellness repo's AuthPanel in its GateFrame): a bar
/// with the leaf mark, the theme switch and the language switch, then
/// one soft card on the page colour. Open sign-up: the same emailed code
/// signs in or makes the account, after the adult declaration below.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.vault, this.prefs});
  final Vault vault;

  /// The device's choices; a sent code's email is kept in them briefly.
  final Prefs? prefs;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _codeSent = false;
  bool _adult = false;
  bool _busy = false;
  Msg? _error;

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
      _codeSent = true;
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
    if (!_adult) return;
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = WellnessCommon.invalidEmail);
      return;
    }
    await widget.vault.requestCode(email);
    unawaited(widget.prefs?.setPendingCode(email));
    setState(() => _codeSent = true);
  }, verifying: false);

  Future<void> _verify() => _run(() async {
    if (_code.text.trim().length != 6) return;
    await widget.vault.verifyCode(_email.text.trim(), _code.text.trim());
    unawaited(widget.prefs?.setPendingCode(null));
  }, verifying: true);

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    // The keyboard's room, at most half the screen: a mobile browser can
    // report a keyboard nearly the screen's height after the person comes
    // back from another app (Chrome on Android, 2026-11-25). The page never
    // shrinks for it, so the card can't collapse to nothing under the bar.
    final screen = MediaQuery.sizeOf(context).height;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom.clamp(0.0, screen / 2);
    return Scaffold(
      backgroundColor: t.bg,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            const _GateBar(),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    WellnessSpace.lg,
                    0,
                    WellnessSpace.lg,
                    WellnessSpace.xxl * 2 + keyboard,
                  ),
                  child: _card(context, t),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(BuildContext context, WellnessTokens t) {
    final body = TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.6);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: t.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(WellnessRadii.panel),
          border: Border.all(color: t.border.withValues(alpha: 0.7)),
          boxShadow: [
            BoxShadow(
              color: t.shadow.withValues(alpha: 0.03),
              offset: const Offset(0, 1),
              blurRadius: 2,
            ),
            BoxShadow(
              color: t.shadow.withValues(alpha: 0.2),
              offset: const Offset(0, 18),
              blurRadius: 40,
              spreadRadius: -24,
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(WellnessSpace.xxl),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: _Mark(size: wellnessMinTarget, radius: WellnessRadii.control, icon: 20),
                ),
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text(
                    context.t(WellnessCommon.signInTitle),
                    style: wellnessDisplay(
                      size: WellnessTypeScale.titleLarge,
                      color: t.text,
                    ).copyWith(letterSpacing: -0.6),
                  ),
                ),
                const SizedBox(height: WellnessSpace.sm),
                if (!_codeSent)
                  Text(context.t(WellnessCommon.signInIntro), style: body)
                else
                  Text.rich(
                    TextSpan(
                      style: body,
                      children: [
                        TextSpan(text: '${context.t(WellnessCommon.codeSentTo)} '),
                        TextSpan(
                          text: _email.text.trim(),
                          style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: WellnessSpace.xl),
                if (!_codeSent) ...[
                  _Field(
                    key: const ValueKey('sign-in-email'),
                    controller: _email,
                    label: context.t(WellnessCommon.emailLabel),
                    hint: context.t(WellnessCommon.emailPlaceholder),
                    enabled: !_busy,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.send,
                    onSubmitted: _send,
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: CheckboxListTile.adaptive(
                      key: const ValueKey('sign-in-adult-check'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _adult,
                      title: Text(context.t(WellnessCommunity.adultCheck)),
                      onChanged: _busy ? null : (v) => setState(() => _adult = v ?? false),
                    ),
                  ),
                  const SizedBox(height: WellnessSpace.xs),
                  _PrimaryButton(
                    onPressed: _busy || !_adult ? null : _send,
                    busy: _busy,
                    label: context.t(_busy ? WellnessCommon.sending : WellnessCommon.sendCode),
                    trailing: LucideIcons.arrowRight,
                  ),
                ] else ...[
                  _Field(
                    key: const ValueKey('sign-in-code'),
                    controller: _code,
                    label: context.t(WellnessCommon.codeLabel),
                    hint: '000000',
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    textInputAction: TextInputAction.done,
                    onSubmitted: _verify,
                    code: true,
                  ),
                  const SizedBox(height: WellnessSpace.md - 2),
                  ValueListenableBuilder(
                    valueListenable: _code,
                    builder: (context, code, _) => _PrimaryButton(
                      onPressed: _busy ? null : _verify,
                      // Dimmed until the code is whole, as on the web; a
                      // tap before then does nothing (_verify checks).
                      dimmed: code.text.length != 6,
                      busy: _busy,
                      label: context.t(_busy ? WellnessCommon.verifying : WellnessCommon.verify),
                    ),
                  ),
                  const SizedBox(height: WellnessSpace.xs),
                  _TextAction(
                    label: context.t(WellnessCommon.differentEmail),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            unawaited(widget.prefs?.setPendingCode(null));
                            _codeSent = false;
                            _code.clear();
                            _error = null;
                          }),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: WellnessSpace.md),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      context.t(_error!),
                      style: TextStyle(
                        color: t.clay,
                        fontSize: WellnessTypeScale.bodySmall,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                const _OwnServerLine(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Which server the member signs in to, when it is their own (ADR-0012):
/// one quiet line, and the way back to Dutiva's. Nothing for Dutiva's.
class _OwnServerLine extends StatelessWidget {
  const _OwnServerLine();

  @override
  Widget build(BuildContext context) {
    final prefs = PrefsScope.maybeOf(context);
    final own = prefs?.ownServer;
    if (prefs == null || own == null) return const SizedBox.shrink();
    final t = WellnessTokens.of(context);
    return Padding(
      key: const ValueKey('sign-in-own-server'),
      padding: const EdgeInsets.only(top: WellnessSpace.lg),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: WellnessSpace.xs,
        children: [
          Icon(LucideIcons.server, size: 14, color: t.text3),
          Text(
            context.tf(WellnessMind.signInOwn, {'host': own.host}),
            style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
          ),
          TextButton(
            key: const ValueKey('sign-in-use-dutiva'),
            onPressed: () async {
              final restart = AppRestart.maybeOf(context);
              Feel.selection();
              await prefs.setOwnServer(null);
              restart?.call();
            },
            child: Text(context.t(WellnessMind.useDutiva)),
          ),
        ],
      ),
    );
  }
}

/// The bar above the card: the leaf mark (on the web, the way back to the
/// home page), the theme switch and the language switch.
class _GateBar extends StatelessWidget {
  const _GateBar();

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final fr = Localizations.localeOf(context).languageCode == 'fr';
    final wide = MediaQuery.sizeOf(context).width >= 640;
    final prefs = PrefsScope.maybeOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final mark = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Mark(size: 36, radius: WellnessRadii.mark, icon: 18),
        if (wide) ...[
          const SizedBox(width: 10),
          Text(
            context.t(WellnessCommon.appName),
            style: TextStyle(
              color: t.text,
              fontSize: WellnessTypeScale.body,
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
            padding: EdgeInsets.symmetric(horizontal: wide ? WellnessSpace.xl : WellnessSpace.lg),
            child: Row(
              children: [
                if (kIsWeb)
                  Semantics(
                    link: true,
                    label: context.t(WellnessCommon.backHome),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(WellnessRadii.mark),
                      onTap: () =>
                          launchUrl(Uri.base.resolve(fr ? '/fr' : '/'), webOnlyWindowName: '_self'),
                      child: ExcludeSemantics(child: mark),
                    ),
                  )
                else
                  ExcludeSemantics(child: mark),
                const Spacer(),
                if (prefs != null) ...[
                  _RoundControl(
                    label: context.t(WellnessCommon.themeToggle),
                    selected: dark,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      prefs.setTheme(dark ? ThemeMode.light : ThemeMode.dark);
                    },
                    child: Icon(dark ? LucideIcons.sun : LucideIcons.moon, size: 15),
                  ),
                  _RoundControl(
                    label: context.t(WellnessCommon.langSwitchLabel),
                    wide: true,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      prefs.setLanguage(fr ? 'en' : 'fr');
                    },
                    child: Text(
                      context.t(WellnessCommon.langSwitch),
                      style: const TextStyle(
                        fontSize: WellnessTypeScale.label,
                        fontWeight: FontWeight.w700,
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

/// The leaf on the accent: the brand's mark.
class _Mark extends StatelessWidget {
  const _Mark({required this.size, required this.radius, required this.icon});
  final double size;
  final double radius;
  final double icon;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(radius)),
      child: Icon(LucideIcons.leaf, size: icon, color: t.accentFg),
    );
  }
}

/// A round, outlined control in the bar: 36 drawn, 44 to touch.
class _RoundControl extends StatefulWidget {
  const _RoundControl({
    required this.label,
    required this.onPressed,
    required this.child,
    this.selected,
    this.wide = false,
  });
  final String label;
  final VoidCallback onPressed;
  final Widget child;
  final bool? selected;
  final bool wide;

  @override
  State<_RoundControl> createState() => _RoundControlState();
}

class _RoundControlState extends State<_RoundControl> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final fg = _hover || _focus ? t.text : t.text2;
    return Semantics(
      button: true,
      label: widget.label,
      toggled: widget.selected,
      excludeSemantics: true,
      child: _Pressable(
        onPressed: widget.onPressed,
        onHover: (v) => setState(() => _hover = v),
        onFocus: (v) => setState(() => _focus = v),
        child: Tooltip(
          message: widget.label,
          child: SizedBox(
            height: wellnessMinTarget,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: WellnessSpace.xs),
              child: Center(
                child: AnimatedContainer(
                  duration: motionDuration(context, WellnessMotion.fast),
                  height: 36,
                  width: widget.wide ? null : 36,
                  padding: widget.wide
                      ? const EdgeInsets.symmetric(horizontal: WellnessSpace.md)
                      : EdgeInsets.zero,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(WellnessRadii.pill),
                    // The keyboard's focus: the accent's edge, drawn
                    // thicker.
                    border: Border.all(
                      color: _hover || _focus ? t.accent : t.border,
                      width: _focus ? 2 : 1,
                    ),
                  ),
                  child: IconTheme.merge(
                    data: IconThemeData(color: fg),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(color: fg),
                      child: widget.child,
                    ),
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

/// The web's `.input-field`: a rounded field on the field fill, its
/// label for screen readers only, a placeholder in the muted text, and
/// the accent's edge and soft ring when focused.
class _Field extends StatefulWidget {
  const _Field({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.enabled,
    required this.keyboardType,
    required this.autofillHints,
    required this.textInputAction,
    required this.onSubmitted,
    this.inputFormatters,
    this.code = false,
  });
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool enabled;
  final TextInputType keyboardType;
  final List<String> autofillHints;
  final TextInputAction textInputAction;
  final VoidCallback onSubmitted;
  final List<TextInputFormatter>? inputFormatters;
  final bool code;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    OutlineInputBorder edge(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(WellnessRadii.control),
      borderSide: BorderSide(color: c),
    );
    final style = widget.code
        ? TextStyle(
            color: t.text,
            fontSize: 18,
            letterSpacing: 7.2,
            fontFeatures: const [FontFeature.tabularFigures()],
          )
        : TextStyle(color: t.text, fontSize: WellnessTypeScale.body);
    return AnimatedContainer(
      duration: motionDuration(context, WellnessMotion.fast),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(WellnessRadii.control),
        boxShadow: [
          if (_focus.hasFocus) BoxShadow(color: t.accent.withValues(alpha: 0.3), spreadRadius: 2),
        ],
      ),
      // The label is for screen readers only, as on the web.
      child: Semantics(
        label: widget.label,
        child: TextField(
          controller: widget.controller,
          focusNode: _focus,
          enabled: widget.enabled,
          autofocus: true,
          keyboardType: widget.keyboardType,
          autofillHints: widget.autofillHints,
          inputFormatters: widget.inputFormatters,
          textInputAction: widget.textInputAction,
          textAlign: widget.code ? TextAlign.center : TextAlign.start,
          onSubmitted: (_) => widget.onSubmitted(),
          style: style,
          cursorColor: t.accent,
          decoration: InputDecoration(
            semanticCounterText: '',
            hintText: widget.hint,
            hintStyle: style.copyWith(color: t.text3),
            filled: true,
            fillColor: t.field,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: WellnessSpace.lg,
              vertical: WellnessSpace.md + 2,
            ),
            border: edge(t.borderStrong),
            enabledBorder: edge(t.borderStrong),
            disabledBorder: edge(t.borderStrong),
            focusedBorder: edge(t.accent),
          ),
        ),
      ),
    );
  }
}

/// The web's `.btn-primary`, full width: a pill on the accent, its label
/// and an arrow; the spinner while busy. 40 drawn, 44 to touch.
class _PrimaryButton extends StatefulWidget {
  const _PrimaryButton({
    required this.onPressed,
    required this.busy,
    required this.label,
    this.trailing,
    this.dimmed = false,
  });
  final VoidCallback? onPressed;
  final bool dimmed;
  final bool busy;
  final String label;
  final IconData? trailing;

  @override
  State<_PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<_PrimaryButton> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final enabled = widget.onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      child: _Pressable(
        disabledCursor: SystemMouseCursors.forbidden,
        onHover: (v) => setState(() => _hover = v),
        onFocus: (v) => setState(() => _focus = v),
        onPressed: enabled
            ? () {
                HapticFeedback.lightImpact();
                widget.onPressed!();
              }
            : null,
        child: SizedBox(
          height: wellnessMinTarget,
          child: Center(
            child: AnimatedOpacity(
              duration: motionDuration(context, WellnessMotion.fast),
              opacity: (enabled && !widget.dimmed) || widget.busy ? 1 : 0.6,
              child: AnimatedContainer(
                duration: motionDuration(context, WellnessMotion.fast),
                height: 40,
                decoration: BoxDecoration(
                  color: _hover && enabled && !widget.dimmed ? t.accentStrong : t.accent,
                  borderRadius: BorderRadius.circular(WellnessRadii.pill),
                ),
                // The keyboard's focus: a ring inside the pill, in the
                // label's colour.
                foregroundDecoration: _focus
                    ? BoxDecoration(
                        border: Border.all(color: t.accentFg, width: 2),
                        borderRadius: BorderRadius.circular(WellnessRadii.pill),
                      )
                    : null,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (widget.busy) ...[
                      SizedBox.square(
                        dimension: 15,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(t.accentFg),
                        ),
                      ),
                      const SizedBox(width: WellnessSpace.sm),
                    ],
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.accentFg,
                          fontSize: WellnessTypeScale.bodySmall,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!widget.busy && widget.trailing != null) ...[
                      const SizedBox(width: WellnessSpace.sm),
                      Icon(widget.trailing, size: 15, color: t.accentFg),
                    ],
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

/// "Use a different email": a quiet text action with its arrow back.
class _TextAction extends StatefulWidget {
  const _TextAction({required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  State<_TextAction> createState() => _TextActionState();
}

class _TextActionState extends State<_TextAction> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final c = _hover || _focus ? t.text : t.text2;
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: _Pressable(
        onPressed: widget.onPressed,
        onHover: (v) => setState(() => _hover = v),
        onFocus: (v) => setState(() => _focus = v),
        child: SizedBox(
          height: wellnessMinTarget,
          child: Center(
            // The keyboard's focus: the accent's ring around the words.
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border.all(color: _focus ? t.accent : Colors.transparent, width: 2),
                borderRadius: BorderRadius.circular(WellnessRadii.pill),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: WellnessSpace.sm,
                  vertical: WellnessSpace.xs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.arrowLeft, size: 14, color: c),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        widget.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: c,
                          fontSize: WellnessTypeScale.bodySmall,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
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

/// The sign-in's own controls, reachable by keyboard as by touch: Tab
/// reaches them, Enter or Space presses them, and each says when the
/// keyboard's focus or the mouse is on it.
class _Pressable extends StatelessWidget {
  const _Pressable({
    required this.onPressed,
    required this.onHover,
    required this.onFocus,
    required this.child,
    this.disabledCursor = SystemMouseCursors.basic,
  });
  final VoidCallback? onPressed;
  final ValueChanged<bool> onHover;
  final ValueChanged<bool> onFocus;
  final MouseCursor disabledCursor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final press = onPressed;
    Object? run(Intent _) {
      press?.call();
      return null;
    }

    return FocusableActionDetector(
      enabled: press != null,
      mouseCursor: press != null ? SystemMouseCursors.click : disabledCursor,
      onShowHoverHighlight: onHover,
      onShowFocusHighlight: onFocus,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: run),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: run),
      },
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: press, child: child),
    );
  }
}
