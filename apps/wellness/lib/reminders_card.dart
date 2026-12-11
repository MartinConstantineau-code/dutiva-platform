// Reminders on You, as the web has them (the Wellness repo,
// PortalYouPage's reminders): the member sets the rhythm of one quiet
// daily push, never about something already done. The rules are the
// core's (reminders.rs); the push itself carries no words.
//
// - A switch turned on subscribes this browser when it has no
//   subscription yet (permission asked then, never before): the first
//   one on, or any change made in a second browser while reminders are
//   already on; both off unsubscribe it and forget its address on the
//   server.
// - While on: the time, the days (at least one stays chosen) and a quiet
//   week that pauses without losing the rest.
// - Offered where pushes can arrive: a browser that supports them, or a
//   native Android/iOS build carrying its Firebase registration details. On
//   iPhone or iPad the browser's line still asks for the installed app.

import 'dart:async';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'calendar.dart';
import 'core_port.dart';
import 'native_push.dart';
import 'push_offer.dart';

class RemindersCard extends StatefulWidget {
  const RemindersCard({
    super.key,
    required this.core,
    this.offer = const PushOffer(),
    this.inBrowser = kIsWeb,
    this.nativePush,
    this.today,
  });
  final CorePort core;
  final PushOffer offer;

  /// In a browser, an unsupported one says why; a device shows nothing.
  final bool inBrowser;

  /// Native token registration on Android/iOS (`Vault`'s in the app; a
  /// test gives its own). Null falls back to the browser offer alone.
  final NativePushPort? nativePush;

  /// The clock, for tests.
  final DateTime Function()? today;

  @override
  State<RemindersCard> createState() => _RemindersCardState();
}

class _RemindersCardState extends State<RemindersCard> {
  ReminderPrefs? _prefs;
  Msg? _problem;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_native || widget.offer.supported) _load();
    if (_native) unawaited(widget.nativePush!.syncRegistered());
  }

  Future<void> _load() async {
    try {
      final p = await widget.core.reminderPrefs();
      if (mounted) setState(() => _prefs = p);
    } on Failure {
      if (mounted) setState(() => _problem = WellnessReminders.saveError);
    }
  }

  ReminderPrefs _with({bool? checkin, bool? habits, String? time, int? days, String? quiet}) {
    final p = _prefs!;
    return ReminderPrefs(
      checkin: checkin ?? p.checkin,
      habits: habits ?? p.habits,
      timeLocal: time ?? p.timeLocal,
      days: days ?? p.days,
      quietUntil: quiet == null ? p.quietUntil : (quiet.isEmpty ? null : quiet),
    );
  }

  bool get _native => widget.nativePush?.supported ?? false;

  Future<void> _save(ReminderPrefs next) async {
    final before = _prefs!;
    final wasOn = before.checkin || before.habits;
    final isOn = next.checkin || next.habits;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      if (_native) {
        final push = widget.nativePush!;
        if (isOn && !await push.registered()) {
          final yes = await push.subscribe();
          if (!yes) {
            final denied = await push.denied();
            if (mounted) {
              setState(() => _problem = denied ? WellnessReminders.denied : null);
            }
            return;
          }
        }
        await widget.core.saveReminderPrefs(next);
        if (!isOn && wasOn) await push.unsubscribe();
      } else {
        if (isOn && !await widget.offer.subscribed()) {
          final sub = await widget.offer.subscribe();
          if (sub == null) {
            if (mounted) {
              setState(() => _problem = widget.offer.denied ? WellnessReminders.denied : null);
            }
            return;
          }
          await widget.core.savePushEndpoint(sub.$1, sub.$2, sub.$3);
        }
        await widget.core.saveReminderPrefs(next);
        if (!isOn && wasOn) {
          final endpoint = await widget.offer.unsubscribe();
          if (endpoint != null) await widget.core.dropPushEndpoint(endpoint);
        }
      }
      Feel.selection();
      if (mounted) setState(() => _prefs = next);
    } on Object catch (e) {
      // The core's refusal, or the browser's (a push service that
      // rejected the subscription): the same line either way.
      if (e is! Failure) debugPrint('wellness: reminders not saved: ${e.runtimeType}');
      if (mounted) setState(() => _problem = WellnessReminders.saveError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    if (!_native && !widget.offer.supported) {
      if (!widget.inBrowser || !widget.offer.configured) return const SizedBox.shrink();
      return _frame(context, [
        Text(
          context.t(WellnessReminders.unsupported),
          key: const ValueKey('reminders-unsupported'),
          style: TextStyle(color: t.text3, height: 1.5),
        ),
      ]);
    }
    final p = _prefs;
    final on = p != null && (p.checkin || p.habits);
    final labels = context.t(WellnessReminders.weekdays).split(' ');
    return _frame(context, [
      if (_problem case final m?)
        Padding(
          padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
          child: Text(
            context.t(m),
            key: const ValueKey('reminders-problem'),
            style: TextStyle(color: m == WellnessReminders.denied ? t.text3 : t.clay),
          ),
        ),
      if (p == null && _problem == null)
        const Padding(
          padding: EdgeInsets.all(WellnessSpace.md),
          child: Center(child: CircularProgressIndicator.adaptive()),
        ),
      if (p != null) ...[
        SwitchListTile.adaptive(
          key: const ValueKey('reminders-checkin'),
          contentPadding: EdgeInsets.zero,
          title: Text(context.t(WellnessReminders.checkin)),
          subtitle: Text(context.t(WellnessReminders.checkinHint)),
          value: p.checkin,
          onChanged: _busy ? null : (v) => _save(_with(checkin: v)),
        ),
        SwitchListTile.adaptive(
          key: const ValueKey('reminders-habits'),
          contentPadding: EdgeInsets.zero,
          title: Text(context.t(WellnessReminders.habits)),
          subtitle: Text(context.t(WellnessReminders.habitsHint)),
          value: p.habits,
          onChanged: _busy ? null : (v) => _save(_with(habits: v)),
        ),
        if (on) ...[
          ListTile(
            key: const ValueKey('reminders-time'),
            contentPadding: EdgeInsets.zero,
            title: Text(context.t(WellnessReminders.time)),
            trailing: Text(
              p.timeLocal,
              style: text.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            onTap: _busy
                ? null
                : () async {
                    final parts = p.timeLocal.split(':');
                    final picked = await showAccessibleTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: int.parse(parts[0]),
                        minute: int.parse(parts[1]),
                      ),
                    );
                    if (picked == null) return;
                    final hh = picked.hour.toString().padLeft(2, '0');
                    final mm = picked.minute.toString().padLeft(2, '0');
                    await _save(_with(time: '$hh:$mm'));
                  },
          ),
          const SizedBox(height: WellnessSpace.xs),
          Text(context.t(WellnessReminders.days), style: TextStyle(color: t.text2)),
          const SizedBox(height: WellnessSpace.xs),
          Semantics(
            label: context.t(WellnessReminders.days),
            child: Wrap(
              spacing: WellnessSpace.xs,
              runSpacing: WellnessSpace.xs,
              children: [
                for (var i = 0; i < 7; i++)
                  FilterChip(
                    key: ValueKey('reminders-day-$i'),
                    label: Text(i < labels.length ? labels[i] : '$i'),
                    selected: p.days & (1 << i) != 0,
                    showCheckmark: false,
                    onSelected: _busy
                        ? null
                        : (on) {
                            final next = on ? p.days | (1 << i) : p.days & ~(1 << i);
                            // At least one day while a reminder is on.
                            if (next == 0) return;
                            _save(_with(days: next));
                          },
                  ),
              ],
            ),
          ),
          const SizedBox(height: WellnessSpace.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('reminders-quiet'),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: _busy
                  ? null
                  : () {
                      if (p.quietUntil != null) {
                        _save(_with(quiet: ''));
                        return;
                      }
                      final now = (widget.today ?? DateTime.now)();
                      _save(_with(quiet: _date(addCalendarDays(now, 7))));
                    },
              child: Text(
                p.quietUntil == null
                    ? context.t(WellnessReminders.quiet)
                    : context.tf(WellnessReminders.quietUntil, {'date': p.quietUntil!}),
              ),
            ),
          ),
          if (p.quietUntil != null)
            Text(
              context.t(WellnessReminders.quietHint),
              style: TextStyle(color: t.text3, height: 1.5),
            ),
        ],
      ],
    ]);
  }

  Widget _frame(BuildContext context, List<Widget> children) {
    final t = WellnessTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.lg),
      child: Card(
        key: const ValueKey('reminders'),
        child: Padding(
          padding: const EdgeInsets.all(WellnessSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.t(WellnessReminders.title),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: WellnessSpace.xs),
              Text(
                context.t(WellnessReminders.intro),
                style: TextStyle(color: t.text2, height: 1.5),
              ),
              const SizedBox(height: WellnessSpace.md),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
