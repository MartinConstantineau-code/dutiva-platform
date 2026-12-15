// Media (SURFACES.md): pitches, contacts and outlets. A pitch is drafted
// here and sent from the person's own mail (the core writes the mailto
// link); the desk records that it went out, and what came of it.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core_port.dart';
import 'lists.dart';
import 'studio.dart' show CampaignChoice;
import 'paige.dart';
import 'ui.dart';
import 'workspace.dart';

/// Opens the person's own mail app on a link; a test swaps it.
Future<bool> Function(Uri) openLink = launchUrl;

/// Opens an external link, or says why nothing seemed to happen. A platform
/// without a handler answers false and some throw; neither is a desk error.
Future<void> openLinkOrTell(BuildContext context, Uri uri) async {
  var opened = false;
  try {
    opened = await openLink(uri);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.t(PressCommon.failed))));
  }
}

class MediaScreen extends StatelessWidget {
  const MediaScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    final fr = context.isFrench;
    String contactName(String? id) => w.contacts.where((c) => c.id == id).firstOrNull?.name ?? '';
    String outletName(String? id) => w.outlets.where((o) => o.id == id).firstOrNull?.name ?? '';
    Widget add(String key, Msg tip, Widget page) => IconButton(
      key: ValueKey(key),
      tooltip: context.t(tip),
      icon: const Icon(LucideIcons.plus),
      onPressed: () => open(context, page),
    );
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) => PressPage(
        title: context.t(PressCommon.media),
        actions: [PaigeButton(workspace: w)],
        children: [
          PressCard(
            title: context.t(PressMedia.pitches),
            trailing: add('new-pitch', PressMedia.newPitch, PitchForm(workspace: w)),
            children: [
              if (w.pitches.isEmpty) Quiet(context.t(PressMedia.noPitches)),
              for (final p in w.pitches)
                RecordTile(
                  key: ValueKey('pitch-${p.id}'),
                  title: inLang(context, p.subjectEn, p.subjectFr),
                  subtitle: [
                    context.t(PressMedia.statuses[p.status] ?? PressMedia.statuses['drafted']!),
                    if (contactName(p.contactId).isNotEmpty) contactName(p.contactId),
                    if (p.followUpOn != null) formatDay(p.followUpOn!, french: fr),
                  ].join(' · '),
                  pending: p.pendingSync,
                  error: p.syncError,
                  workspace: w,
                  kind: 'pitch',
                  id: p.id,
                  onTap: () => open(context, PitchForm(workspace: w, pitch: p)),
                ),
            ],
          ),
          PressCard(
            title: context.t(PressMedia.contacts),
            trailing: add('new-contact', PressMedia.newContact, ContactForm(workspace: w)),
            children: [
              if (w.contacts.isEmpty) Quiet(context.t(PressMedia.noContacts)),
              for (final c in w.contacts)
                RecordTile(
                  key: ValueKey('contact-${c.id}'),
                  title: c.name,
                  subtitle: [
                    if (outletName(c.outletId).isNotEmpty) outletName(c.outletId),
                    if (c.beat.isNotEmpty) c.beat,
                  ].join(' · '),
                  pending: c.pendingSync,
                  error: c.syncError,
                  workspace: w,
                  kind: 'contact',
                  id: c.id,
                  onTap: () => open(context, ContactForm(workspace: w, contact: c)),
                ),
            ],
          ),
          ListsCard(workspace: w),
          PressCard(
            title: context.t(PressMedia.outlets),
            trailing: add('new-outlet', PressMedia.newOutlet, OutletForm(workspace: w)),
            children: [
              if (w.outlets.isEmpty) Quiet(context.t(PressMedia.noOutlets)),
              for (final o in w.outlets)
                RecordTile(
                  key: ValueKey('outlet-${o.id}'),
                  title: o.name,
                  subtitle: context.t(PressMedia.kinds[o.kind] ?? PressMedia.kinds['other']!),
                  pending: o.pendingSync,
                  error: o.syncError,
                  workspace: w,
                  kind: 'outlet',
                  id: o.id,
                  onTap: () => open(context, OutletForm(workspace: w, outlet: o)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The save button and error line every Media form ends with.
List<Widget> _footer(BuildContext context, String key, Msg? error, VoidCallback onSave) => [
  if (error != null) FormError(context.t(error)),
  const SizedBox(height: Space.md),
  FilledButton(key: ValueKey(key), onPressed: onSave, child: Text(context.t(PressCommon.save))),
];

class OutletForm extends StatefulWidget {
  const OutletForm({super.key, required this.workspace, this.outlet});
  final Workspace workspace;
  final PressOutlet? outlet;

  @override
  State<OutletForm> createState() => _OutletFormState();
}

class _OutletFormState extends State<OutletForm> {
  late final o = widget.outlet;
  late final _name = TextEditingController(text: o?.name);
  late final _website = TextEditingController(text: o?.website);
  late final _note = TextEditingController(text: o?.note);
  late String _kind = o?.kind.isNotEmpty == true ? o!.kind : 'online';
  Msg? _error;

  @override
  void dispose() {
    for (final t in [_name, _website, _note]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveOutlet(
        PressOutlet(
          id: o?.id ?? '',
          name: _name.text,
          kind: _kind,
          market: o?.market ?? '',
          language: o?.language ?? '',
          website: _website.text,
          note: _note.text,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await widget.workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => PressScreen(
    title: o?.name ?? context.t(PressMedia.newOutlet),
    actions: [
      if (o case final x?) DeleteAction(workspace: widget.workspace, kind: 'outlet', id: x.id),
    ],
    children: [
      Field('outlet-name', PressMedia.name, _name),
      Choice(
        'outlet-kind',
        PressStudio.kind,
        _kind,
        PressMedia.kinds,
        (v) => setState(() => _kind = v ?? 'online'),
      ),
      Field('outlet-website', PressMedia.website, _website, type: TextInputType.url),
      Field('outlet-note', PressMedia.note, _note, lines: 3),
      ..._footer(context, 'outlet-save', _error, _save),
    ],
  );
}

class ContactForm extends StatefulWidget {
  const ContactForm({super.key, required this.workspace, this.contact});
  final Workspace workspace;
  final PressContact? contact;

  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  late final c = widget.contact;
  late final _name = TextEditingController(text: c?.name);
  late final _beat = TextEditingController(text: c?.beat);
  late final _email = TextEditingController(text: c?.email);
  late final _note = TextEditingController(text: c?.note);
  late String? _outlet = c?.outletId;
  Msg? _error;

  @override
  void dispose() {
    for (final t in [_name, _beat, _email, _note]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveContact(
        PressContact(
          id: c?.id ?? '',
          outletId: _outlet,
          name: _name.text,
          beat: _beat.text,
          email: _email.text,
          note: _note.text,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await widget.workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final outlets = {for (final o in widget.workspace.outlets) o.id: Msg(o.name, o.name)};
    return PressScreen(
      title: c?.name ?? context.t(PressMedia.newContact),
      actions: [
        if (c case final x?) DeleteAction(workspace: widget.workspace, kind: 'contact', id: x.id),
      ],
      children: [
        Field('contact-name', PressMedia.name, _name),
        Choice(
          'contact-outlet',
          PressMedia.outlet,
          outlets.containsKey(_outlet) ? _outlet : null,
          outlets,
          (v) => setState(() => _outlet = v),
          empty: PressCommon.none,
        ),
        Field('contact-beat', PressMedia.beat, _beat),
        Field('contact-email', PressMedia.email, _email, type: TextInputType.emailAddress),
        Field('contact-note', PressMedia.note, _note, lines: 3),
        ..._footer(context, 'contact-save', _error, _save),
      ],
    );
  }
}

/// The outcomes a sent pitch may have (the core's list).
const _outcomes = ['replied', 'coverage', 'declined', 'none'];

class PitchForm extends StatefulWidget {
  const PitchForm({super.key, required this.workspace, this.pitch});
  final Workspace workspace;
  final PressPitch? pitch;

  @override
  State<PitchForm> createState() => _PitchFormState();
}

class _PitchFormState extends State<PitchForm> {
  late PressPitch? p = widget.pitch;
  late final _subjectEn = TextEditingController(text: p?.subjectEn);
  late final _subjectFr = TextEditingController(text: p?.subjectFr);
  late final _bodyEn = TextEditingController(text: p?.bodyEn);
  late final _bodyFr = TextEditingController(text: p?.bodyFr);
  late final _followUp = TextEditingController(text: p?.followUpOn);
  late final _outcomeNote = TextEditingController(text: p?.outcomeNote);
  late String? _contact = p?.contactId;
  late String? _campaign = p?.campaignId;
  late String? _outcome = _outcomes.contains(p?.status) ? p!.status : null;
  Msg? _error;

  bool get _sent => p != null && p!.status != 'drafted';

  @override
  void dispose() {
    for (final t in [_subjectEn, _subjectFr, _bodyEn, _bodyFr, _followUp, _outcomeNote]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<String?> _store() async {
    final w = widget.workspace;
    final outlet = w.contacts.where((c) => c.id == _contact).firstOrNull?.outletId;
    try {
      final id = await w.core.savePitch(
        PressPitch(
          id: p?.id ?? '',
          contactId: _contact,
          outletId: outlet ?? p?.outletId,
          campaignId: _campaign,
          subjectEn: _subjectEn.text,
          subjectFr: _subjectFr.text,
          bodyEn: _bodyEn.text,
          bodyFr: _bodyFr.text,
          status: p?.status ?? 'drafted',
          sentAt: p?.sentAt,
          outcomeNote: p?.outcomeNote ?? '',
          followUpOn: orNull(_followUp),
          pendingSync: false,
        ),
      );
      // Kept now, so a later refusal leaves this the same pitch.
      if (mounted) setState(() => p = w.pitches.where((x) => x.id == id).firstOrNull ?? p);
      await w.changed();
      if (mounted) setState(() => p = w.pitches.where((x) => x.id == id).firstOrNull ?? p);
      return id;
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
      return null;
    }
  }

  Future<void> _refresh(String id) async {
    await widget.workspace.changed();
    if (!mounted) return;
    setState(() {
      _error = null;
      p = widget.workspace.pitches.where((x) => x.id == id).firstOrNull ?? p;
    });
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    if (await _store() == null) return;
    Feel.commit();
    await widget.workspace.changed();
    navigator.pop();
  }

  Future<void> _openInMail() async {
    final lang = context.isFrench ? 'fr' : 'en';
    final id = await _store();
    if (id == null) return;
    try {
      final link = await widget.workspace.core.pitchMailto(id, lang);
      if (!mounted) return;
      await openLinkOrTell(context, Uri.parse(link));
      await _refresh(id);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  Future<void> _markSent() async {
    final id = await _store();
    if (id == null) return;
    try {
      await widget.workspace.core.markPitchSent(id);
      Feel.commit();
      await _refresh(id);
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  Future<void> _record() async {
    final id = p?.id;
    final outcome = _outcome;
    if (id == null || outcome == null) return;
    try {
      await widget.workspace.core.pitchOutcome(id, outcome, _outcomeNote.text);
      Feel.commit();
      await _refresh(id);
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final contacts = {for (final c in w.contacts) c.id: Msg(c.name, c.name)};
    final fr = context.isFrench;
    return PressScreen(
      title: p == null
          ? context.t(PressMedia.newPitch)
          : inLang(context, p!.subjectEn, p!.subjectFr),
      actions: [
        if (p case final x?) DeleteAction(workspace: widget.workspace, kind: 'pitch', id: x.id),
      ],
      children: [
        if (p case final p?)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Quiet(
              [
                context.t(PressMedia.statuses[p.status] ?? PressMedia.statuses['drafted']!),
                if (p.sentAt != null) formatDay(p.sentAt!, french: fr),
              ].join(' · '),
            ),
          ),
        Choice(
          'pitch-contact',
          PressMedia.contact,
          contacts.containsKey(_contact) ? _contact : null,
          contacts,
          (v) => setState(() => _contact = v),
          empty: PressCommon.none,
        ),
        CampaignChoice(
          workspace: w,
          keyName: 'pitch-campaign',
          value: _campaign,
          onChanged: (v) => setState(() => _campaign = v),
        ),
        if (_contact case final contact? when p == null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('pitch-ask'),
              icon: const Icon(LucideIcons.sparkles),
              onPressed: () async {
                final lang = context.isFrench ? 'fr' : 'en';
                final ok = await withPaige(context, () async {
                  await w.core.proposePitch(contact, _subjectEn.text, lang);
                  return true;
                });
                if (ok == true && context.mounted) {
                  say(context, PressHelp.proposed);
                  await w.sync();
                }
              },
              label: Text(context.t(PressHelp.askPitch)),
            ),
          ),
        Field('pitch-subject-en', PressMedia.subjectEn, _subjectEn),
        Field('pitch-subject-fr', PressMedia.subjectFr, _subjectFr),
        Field('pitch-body-en', PressStudio.bodyEn, _bodyEn, lines: 5),
        Field('pitch-body-fr', PressStudio.bodyFr, _bodyFr, lines: 5),
        DateField('pitch-follow-up', PressMedia.followUp, _followUp),
        ..._footer(context, 'pitch-save', _error, _save),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          key: const ValueKey('pitch-open-mail'),
          icon: const Icon(LucideIcons.mail),
          onPressed: _openInMail,
          label: Text(context.t(PressMedia.openInMail)),
        ),
        if (!_sent) ...[
          const SizedBox(height: Space.sm),
          OutlinedButton(
            key: const ValueKey('pitch-mark-sent'),
            onPressed: _markSent,
            child: Text(context.t(PressMedia.markSent)),
          ),
        ],
        if (_sent) ...[
          const SizedBox(height: Space.lg),
          PressCard(
            title: context.t(PressMedia.outcome),
            children: [
              Choice('pitch-outcome', PressMedia.outcome, _outcome, {
                for (final o in _outcomes) o: PressMedia.statuses[o]!,
              }, (v) => setState(() => _outcome = v)),
              Field('pitch-outcome-note', PressMedia.note, _outcomeNote, lines: 2),
              FilledButton.tonal(
                key: const ValueKey('pitch-outcome-save'),
                onPressed: _outcome == null ? null : _record,
                child: Text(context.t(PressCommon.save)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
