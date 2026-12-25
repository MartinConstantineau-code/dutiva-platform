// Media lists (SURFACES.md, Media): named segments of contacts. A list is
// its name and note; who is on it is kept apart, one row per contact.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

/// The Lists card on Media.
class ListsCard extends StatelessWidget {
  const ListsCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    return PressCard(
      title: context.t(PressLists.title),
      trailing: IconButton(
        key: const ValueKey('new-list'),
        tooltip: context.t(PressLists.newOne),
        icon: const Icon(LucideIcons.plus),
        onPressed: () => open(context, ListForm(workspace: w)),
      ),
      children: [
        if (w.lists.isEmpty) Quiet(context.t(PressLists.empty)),
        for (final l in w.lists)
          RecordTile(
            key: ValueKey('list-${l.id}'),
            title: l.name,
            subtitle: context.tf(PressLists.count, {'n': '${w.membersOf(l.id).length}'}),
            pending: l.pendingSync,
            error: l.syncError,
            workspace: w,
            kind: 'list',
            id: l.id,
            onTap: () => open(context, ListForm(workspace: w, list: l)),
          ),
      ],
    );
  }
}

class ListForm extends StatefulWidget {
  const ListForm({super.key, required this.workspace, this.list});
  final Workspace workspace;
  final PressList? list;

  @override
  State<ListForm> createState() => _ListFormState();
}

class _ListFormState extends State<ListForm> {
  late PressList? l = widget.list;
  late final _name = TextEditingController(text: l?.name);
  late final _note = TextEditingController(text: l?.note);
  String? _pick;
  final _story = TextEditingController();
  Msg? _error;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _story.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveList(
        PressList(
          id: l?.id ?? '',
          name: _name.text,
          note: _note.text,
          createdAt: l?.createdAt,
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

  Future<void> _add() async {
    final list = l;
    final contact = _pick;
    if (list == null || contact == null) return;
    try {
      await widget.workspace.core.addToList(list.id, contact);
      Feel.commit();
      await widget.workspace.changed();
      setState(() {
        _pick = null;
        _error = null;
      });
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  Future<void> _remove(String memberId) async {
    try {
      await widget.workspace.core.deleteRecord('list_member', memberId);
      Feel.commit();
      await widget.workspace.changed();
      setState(() => _error = null);
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final list = l;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) {
        final members = list == null ? const <PressListMember>[] : w.membersOf(list.id);
        final on = {for (final m in members) m.contactId};
        final others = {
          for (final c in w.contacts)
            if (!on.contains(c.id)) c.id: Msg(c.name, c.name),
        };
        String nameOf(String id) => w.contacts.where((c) => c.id == id).firstOrNull?.name ?? '';
        return PressScreen(
          title: list?.name ?? context.t(PressLists.newOne),
          actions: [if (list != null) DeleteAction(workspace: w, kind: 'list', id: list.id)],
          children: [
            Field('list-name', PressLists.name, _name),
            Field('list-note', PressLists.note, _note, lines: 2),
            if (_error != null) FormError(context.t(_error!)),
            const SizedBox(height: Space.md),
            FilledButton(
              key: const ValueKey('list-save'),
              onPressed: _save,
              child: Text(context.t(PressCommon.save)),
            ),
            if (list != null) ...[
              const SizedBox(height: Space.lg),
              PressCard(
                title: context.t(PressLists.members),
                children: [
                  if (members.isEmpty) Quiet(context.t(PressLists.noMembers)),
                  for (final m in members)
                    ListTile(
                      key: ValueKey('member-${m.contactId}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(nameOf(m.contactId)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SyncLine(
                            pending: m.pendingSync,
                            error: m.syncError,
                            useServerKey: ValueKey('use-server-list-member-${m.id}'),
                            tryDeviceKey: ValueKey('try-device-list-member-${m.id}'),
                            onUseServer: () async {
                              await attempt(
                                context,
                                w,
                                () => w.core.useServerRow('list_member', m.id),
                              );
                            },
                            onTryDevice: () async {
                              await attempt(
                                context,
                                w,
                                () => w.core.keepLocalRow('list_member', m.id),
                              );
                            },
                          ),
                        ],
                      ),
                      trailing: IconButton(
                        key: ValueKey('remove-${m.contactId}'),
                        tooltip: context.t(PressLists.remove),
                        icon: const Icon(LucideIcons.userMinus),
                        onPressed: () => _remove(m.id),
                      ),
                    ),
                  const SizedBox(height: Space.sm),
                  Field('list-story', PressHelp.story, _story, lines: 2),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const ValueKey('list-ask'),
                      icon: const Icon(LucideIcons.sparkles),
                      onPressed: () async {
                        if (_story.text.trim().isEmpty) return;
                        final lang = context.isFrench ? 'fr' : 'en';
                        final ok = await withPaige(context, () async {
                          await w.core.proposeMediaList(_story.text, list.id, '', lang);
                          return true;
                        });
                        if (ok == true && context.mounted) {
                          _story.clear();
                          say(context, PressHelp.proposed);
                          await w.sync();
                        }
                      },
                      label: Text(context.t(PressHelp.askList)),
                    ),
                  ),
                  if (others.isNotEmpty) ...[
                    const SizedBox(height: Space.sm),
                    // A fresh field once someone is added: the one picked is
                    // no longer among the choices.
                    KeyedSubtree(
                      key: ValueKey('pick-${members.length}'),
                      child: Choice(
                        'list-pick',
                        PressLists.addContact,
                        _pick,
                        others,
                        (v) => setState(() => _pick = v),
                        empty: PressCommon.none,
                      ),
                    ),
                    FilledButton.tonal(
                      key: const ValueKey('list-add'),
                      onPressed: _pick == null ? null : _add,
                      child: Text(context.t(PressLists.addContact)),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
