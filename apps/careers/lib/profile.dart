// The candidate's profile (ADR-0026): who they are and their résumé, saved
// on the device and sent on the next sync. A résumé file is read on this
// device by the core (PDF, Word or text) and fills only the fields left
// empty, so nothing typed is lost. From here: the agent, the AI tools and
// settings.

import 'dart:typed_data';

import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:file_selector/file_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'agent.dart';
import 'app.dart';
import 'core_port.dart';
import 'settings.dart';
import 'tools.dart';
import 'ui.dart';
import 'workspace.dart';

/// A résumé file the candidate picked: its name and bytes.
typedef PickedFile = ({String name, Uint8List bytes});

/// The system's picker, for a résumé: PDF, Word or text.
Future<PickedFile?> pickResume() async {
  const group = XTypeGroup(
    label: 'resume',
    extensions: ['pdf', 'docx', 'txt', 'md'],
    mimeTypes: [
      'application/pdf',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'text/plain',
      'text/markdown',
    ],
    uniformTypeIdentifiers: [
      'com.adobe.pdf',
      'org.openxmlformats.wordprocessingml.document',
      'public.plain-text',
      'net.daringfireball.markdown',
    ],
  );
  final f = await openFile(acceptedTypeGroups: const [group]);
  if (f == null) return null;
  return (name: f.name, bytes: await f.readAsBytes());
}

/// The picker the form uses; a test swaps it.
@visibleForTesting
Future<PickedFile?> Function() resumePicker = pickResume;

/// An empty profile, for a candidate's first.
CareersProfile blankProfile(String email) => CareersProfile(
  id: '',
  name: '',
  email: email,
  location: '',
  headline: '',
  summary: '',
  resumeText: '',
  workAuthorization: 'unknown',
  pendingSync: false,
);

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.workspace, required this.prefs});
  final Workspace workspace;
  final Prefs prefs;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final p = workspace.profile;
      return CareersPage(
        title: context.t(CareersProfileText.title),
        actions: [
          IconButton(
            key: const ValueKey('open-settings'),
            tooltip: context.t(CareersCommon.settings),
            icon: const Icon(LucideIcons.settings),
            onPressed: () => open(context, SettingsScreen(workspace: workspace, prefs: prefs)),
          ),
        ],
        children: [
          CareersCard(
            children: [
              if (p == null) ...[
                Quiet(context.t(CareersProfileText.intro)),
              ] else ...[
                Text(p.name, style: Theme.of(context).textTheme.titleMedium),
                if (p.headline.isNotEmpty) Text(p.headline),
                Quiet([p.email, p.location].where((s) => s.isNotEmpty).join(' · ')),
                SyncLine(
                  pending: p.pendingSync,
                  error: p.syncError,
                  onUseServer: () async {
                    await attempt(
                      context,
                      workspace,
                      () => workspace.core.useServerRow('profile', p.id),
                    );
                  },
                  onKeepLocal: () async {
                    await attempt(
                      context,
                      workspace,
                      () => workspace.core.keepLocalRow('profile', p.id),
                    );
                  },
                ),
              ],
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonal(
                  key: const ValueKey('edit-profile'),
                  onPressed: () => open(context, ProfileForm(workspace: workspace)),
                  child: Text(
                    context.t(
                      p == null ? CareersProfileText.saveProfile : CareersProfileText.title,
                    ),
                  ),
                ),
              ),
            ],
          ),
          CareersCard(
            children: [
              ListTile(
                key: const ValueKey('open-tools'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.sparkles),
                title: Text(context.t(CareersCommon.aiTools)),
                subtitle: Text(context.t(CareersClaire.toolsIntro)),
                onTap: () => open(context, ToolsScreen(workspace: workspace)),
              ),
              ListTile(
                key: const ValueKey('open-agent'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.radar),
                title: Text(context.t(CareersAgent.title)),
                subtitle: Text(context.t(CareersAgent.intro), maxLines: 2),
                onTap: () => open(context, AgentScreen(workspace: workspace)),
              ),
            ],
          ),
        ],
      );
    },
  );
}

/// The profile's form, every field the server keeps.
class ProfileForm extends StatefulWidget {
  const ProfileForm({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<ProfileForm> {
  late CareersProfile _base =
      widget.workspace.profile ?? blankProfile(widget.workspace.email ?? '');
  late final _name = TextEditingController(text: _base.name);
  late final _email = TextEditingController(text: _base.email);
  late final _phone = TextEditingController(text: _base.phone ?? '');
  late final _location = TextEditingController(text: _base.location);
  late final _headline = TextEditingController(text: _base.headline);
  late final _summary = TextEditingController(text: _base.summary);
  late final _resume = TextEditingController(text: _base.resumeText);
  late final _letter = TextEditingController(text: _base.coverLetter ?? '');
  late final _linkedin = TextEditingController(text: _base.linkedin ?? '');
  late final _website = TextEditingController(text: _base.website ?? '');
  late final _role = TextEditingController(text: _base.currentRole ?? '');
  late final _years = TextEditingController(text: _base.yearsExperience?.toString() ?? '');
  late String _auth = _base.workAuthorization;
  Msg? _error;
  Msg? _note;

  List<TextEditingController> get _all => [
    _name,
    _email,
    _phone,
    _location,
    _headline,
    _summary,
    _resume,
    _letter,
    _linkedin,
    _website,
    _role,
    _years,
  ];

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  CareersProfile _current() => CareersProfile(
    id: _base.id,
    name: _name.text,
    email: _email.text,
    phone: _opt(_phone),
    location: _location.text,
    headline: _headline.text,
    summary: _summary.text,
    resumeText: _resume.text,
    coverLetter: _opt(_letter),
    linkedin: _opt(_linkedin),
    website: _opt(_website),
    currentRole: _opt(_role),
    yearsExperience: int.tryParse(_years.text.trim()),
    workAuthorization: _auth,
    pendingSync: false,
  );

  void _show(CareersProfile p) {
    _name.text = p.name;
    _email.text = p.email;
    _phone.text = p.phone ?? '';
    _location.text = p.location;
    _headline.text = p.headline;
    _summary.text = p.summary;
    _resume.text = p.resumeText;
    _linkedin.text = p.linkedin ?? '';
    _website.text = p.website ?? '';
    _role.text = p.currentRole ?? '';
    _years.text = p.yearsExperience?.toString() ?? '';
  }

  Future<void> _read() async {
    final picked = await resumePicker();
    if (picked == null) return;
    try {
      final core = widget.workspace.core;
      final read = core.readResume(picked.name, picked.bytes);
      final filled = core.prefill(_current(), read);
      setState(() {
        _base = filled;
        _show(filled);
        _error = null;
        _note = CareersProfileText.readDone;
      });
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  Future<void> _save() async {
    final w = widget.workspace;
    final yearsText = _years.text.trim();
    final years = int.tryParse(yearsText);
    // Only malformed text is refused here: the core owns the numeric
    // rule (whole years, clamped to its career bound).
    if (yearsText.isNotEmpty && years == null) {
      setState(() => _error = CareersRules.codes['bad_number']);
      return;
    }
    try {
      await w.core.saveProfile(_current());
      Feel.commit();
      await w.changed();
      if (mounted) {
        say(context, CareersCommon.saved);
        Navigator.of(context).pop();
      }
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => CareersScreen(
    title: context.t(CareersProfileText.title),
    children: [
      Quiet(context.t(CareersProfileText.intro)),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        key: const ValueKey('read-resume'),
        icon: const Icon(LucideIcons.fileUp),
        onPressed: _read,
        label: Text(context.t(CareersProfileText.readFile)),
      ),
      const SizedBox(height: 4),
      Quiet(context.t(CareersProfileText.readFileHint)),
      if (_note != null) Semantics(liveRegion: true, child: Text(context.t(_note!))),
      const SizedBox(height: 16),
      Field('name', CareersProfileText.name, _name),
      Field('email', CareersProfileText.email, _email, type: TextInputType.emailAddress),
      Field('phone', CareersProfileText.phone, _phone, type: TextInputType.phone),
      Field('location', CareersProfileText.location, _location),
      Field('headline', CareersProfileText.headline, _headline),
      Field('current-role', CareersProfileText.currentRole, _role),
      Field('years', CareersProfileText.years, _years, type: TextInputType.number),
      Choice<String>('work-authorization', CareersProfileText.workAuthorization, _auth, {
        for (final c in const ['authorized', 'needs_sponsorship', 'unknown'])
          c: CareersProfileText.authorization(c),
      }, (v) => setState(() => _auth = v ?? _auth)),
      Field('summary', CareersProfileText.summary, _summary, lines: 3),
      Field(
        'resume-text',
        CareersProfileText.resume,
        _resume,
        lines: 8,
        help: CareersProfileText.resumeHint,
      ),
      Field('cover-letter', CareersProfileText.coverLetter, _letter, lines: 4),
      Field('linkedin', CareersProfileText.linkedin, _linkedin, type: TextInputType.url),
      Field('website', CareersProfileText.website, _website, type: TextInputType.url),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: 16),
      FilledButton(
        key: const ValueKey('save-profile'),
        onPressed: _save,
        child: Text(context.t(CareersProfileText.saveProfile)),
      ),
    ],
  );
}
