// Helm in the app (ADR-0023, decision 5): the button at the top of every
// page, a conversation's typed outcomes (a draft with its undo, a proposal
// confirmed right there, a refusal in words), the crisis card, the device's
// model, Where Helm thinks, the proposals on Home, his help in the forms,
// and leaving for good (closing the organization, deleting one's account).
// Over the in-memory fake, at phone and laptop sizes, in English and
// French, light and dark.

import 'dart:typed_data';

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:dutiva_ops/app.dart';
import 'package:dutiva_ops/core_port.dart';
import 'package:dutiva_ops/helm.dart' as helm;
import 'package:dutiva_ops/ui.dart' as ui;
import 'package:dutiva_ops/workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const phone = Size(390, 844);
const laptop = Size(1280, 800);
final opened = <Uri>[];

Future<FakeCore> pumpHelm(
  WidgetTester tester, {
  Size size = phone,
  bool french = false,
  ThemeMode theme = ThemeMode.light,
  FakeCore? core,
  FakeDeviceModels? models,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  opened.clear();
  ui.openLink = (uri) async {
    opened.add(uri);
    return true;
  };
  final fake = core ?? FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Works');
  final workspace = Workspace(fake, models: models ?? FakeDeviceModels());
  await workspace.load();
  await tester.pumpWidget(
    OpsApp(
      boot: Future.value(workspace),
      prefs: Prefs(locale: french ? supportedLocales.last : null, themeMode: theme),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

String w(Msg m, {bool french = false}) => french ? m.fr : m.en;
Finder text(Msg m, {bool french = false}) => find.text(w(m, french: french));
Finder key(String k) => find.byKey(ValueKey(k));

Future<void> reach(WidgetTester tester, Finder f) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  final list = find.byType(Scrollable).first;
  try {
    await tester.scrollUntilVisible(f, 200, scrollable: list, maxScrolls: 60);
  } on StateError {
    await tester.scrollUntilVisible(f, -200, scrollable: list, maxScrolls: 60);
  }
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String k) async {
  await reach(tester, key(k));
  await tester.tap(key(k));
  await tester.pumpAndSettle();
}

/// The app bar's back button (the shared look's, not the framework test's).
Future<void> back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton).last);
  await tester.pumpAndSettle();
}

Future<void> say(WidgetTester tester, String words) async {
  await tester.enterText(key('helm-text'), words);
  await tester.tap(key('helm-send'));
  await tester.pumpAndSettle();
}

Future<void> openConversation(WidgetTester tester) async {
  await tap(tester, 'open-helm');
  await tap(tester, 'helm-new');
}

/// An organization with a company, so Home is past its setup path.
FakeCore company({String role = 'owner'}) {
  final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Works', role: role);
  core.companyList.add(
    const OpsCompany(
      id: 'co-1',
      name: 'Birch Supply',
      domain: 'birch.ca',
      kind: 'vendor',
      notesEn: '',
      notesFr: '',
      pendingSync: false,
    ),
  );
  return core;
}

const _draftOutcome = OpsHelmOutcome(
  kind: 'draft',
  toolId: 'comms.draft',
  ok: true,
  summaryEn: 'A note to Ana',
  summaryFr: 'Une note à Ana',
  status: '',
  undone: false,
);
const _proposal = OpsHelmOutcome(
  kind: 'proposal',
  toolId: 'tasks.create',
  ok: true,
  summaryEn: 'Create the task “Call Ana”',
  summaryFr: 'Créer la tâche « Appeler Ana »',
  status: 'proposed',
  undone: false,
);
const _refused = OpsHelmOutcome(
  kind: 'refused',
  toolId: 'team.invite',
  ok: false,
  summaryEn: '',
  summaryFr: '',
  status: '',
  error: 'not_in_tier',
  undone: false,
);

void main() {
  setUp(() => helm.helmFilePicker = () async => const []);

  group('the button', () {
    for (final size in [phone, laptop]) {
      testWidgets('Helm opens from the top of every page (${size.width})', (tester) async {
        await pumpHelm(tester, size: size, core: company());
        for (final tab in [
          OpsCommon.relationships,
          OpsCommon.work,
          OpsCommon.records,
          OpsCommon.entities,
          OpsCommon.home,
        ]) {
          await tester.tap(text(tab).last);
          await tester.pumpAndSettle();
          expect(key('open-helm'), findsOneWidget, reason: tab.en);
        }
        await tap(tester, 'open-helm');
        expect(text(OpsHelm.intro), findsOneWidget);
        expect(text(OpsHelm.noConversations), findsOneWidget);
      });
    }
  });

  group('a conversation', () {
    for (final (french, theme) in [(false, ThemeMode.light), (true, ThemeMode.dark)]) {
      testWidgets('each action shows as what it is (fr: $french, $theme)', (tester) async {
        final core = company()..nextOutcomes = const [_draftOutcome, _proposal, _refused];
        helm.helmFilePicker = () async => [
          OpsAttachment(name: 'board.png', bytes: Uint8List.fromList([1, 2, 3])),
        ];
        await pumpHelm(tester, french: french, theme: theme, core: core);
        await openConversation(tester);
        await tester.tap(key('helm-attach'));
        await tester.pumpAndSettle();
        expect(key('file-board.png'), findsOneWidget);
        await say(tester, 'What is next for Ana?');
        expect(core.attached.single, ['board.png'], reason: 'an image goes to Dutiva');
        expect(find.text('Here is what I found.'), findsOneWidget);
        expect(find.textContaining(w(OpsHelm.drafted, french: french)), findsOneWidget);
        expect(text(OpsHelm.proposes, french: french), findsOneWidget);
        expect(find.textContaining('Ana').evaluate().length, greaterThan(1));
        final why = w(OpsHelm.refusals['not_in_tier']!, french: french);
        expect(
          find.text(w(OpsHelm.refused, french: french).replaceAll('{why}', why)),
          findsOneWidget,
        );
        expect(find.textContaining('Birch Supply'), findsOneWidget, reason: 'its sources');
        await reach(tester, find.text('Show the pipeline'));
        expect(find.text('Show the pipeline'), findsOneWidget);
        // Nothing ran: the proposal waits for a person.
        expect(core.taskList, isEmpty);
        await tap(tester, 'confirm-p-1');
        expect(text(OpsHelm.confirmAsk, french: french), findsOneWidget);
        await tester.tap(key('helm-confirm-confirm'));
        await tester.pumpAndSettle();
        expect(core.helmAsked, contains('confirm-proposal'));
        expect(core.taskList.single.title, 'Create the task “Call Ana”');
        expect(text(OpsHelm.executed, french: french), findsOneWidget);
        // The draft goes back while it is as written.
        final undo = find.byWidgetPredicate((x) => x.key.toString().contains("'undo-"));
        await reach(tester, undo);
        await tester.tap(undo);
        await tester.pumpAndSettle();
        expect(find.textContaining(w(OpsHelm.undone, french: french)), findsOneWidget);
        expect(core.draftList.single.status, 'dismissed');
      });
    }

    testWidgets('a proposal dismissed runs nothing; a failure says why', (tester) async {
      final core = company()..nextOutcomes = const [_proposal];
      await pumpHelm(tester, core: core);
      await openConversation(tester);
      await say(tester, 'Plan my week');
      await tap(tester, 'dismiss-p-1');
      expect(text(OpsHelm.dismissed), findsOneWidget);
      expect(core.taskList, isEmpty);
      core
        ..nextOutcomes = const [_proposal]
        ..failNext = 'terminal_stage';
      await say(tester, 'Move the deal');
      await tap(tester, 'confirm-p-2');
      await tester.tap(key('helm-confirm-confirm'));
      await tester.pumpAndSettle();
      final why = OpsRules.codes['terminal_stage']!.en;
      expect(find.text(OpsHelm.failed.en.replaceAll('{why}', why)), findsWidgets);
    });

    testWidgets('ask again, rate, rename, clear, remember and delete', (tester) async {
      final core = company();
      await pumpHelm(tester, core: core, size: laptop);
      await openConversation(tester);
      await say(tester, 'Summarize the pipeline');
      await tap(tester, 'helm-again');
      expect(find.text('A fresh answer.'), findsOneWidget);
      final good = find.byWidgetPredicate((x) => x.key.toString().contains("'good-"));
      await reach(tester, good);
      await tester.tap(good);
      await tester.pumpAndSettle();
      expect(core.threads['t-1']!.messages.last.feedback, 1);
      // Rename.
      await tester.tap(key('helm-menu'));
      await tester.pumpAndSettle();
      await tester.tap(key('helm-rename'));
      await tester.pumpAndSettle();
      await tester.enterText(key('helm-rename-field'), 'Pipeline');
      await tester.tap(key('helm-rename-save'));
      await tester.pumpAndSettle();
      expect(core.threads['t-1']!.title, 'Pipeline');
      // What to remember: kept by the person.
      await tester.tap(key('helm-menu'));
      await tester.pumpAndSettle();
      await tester.tap(key('helm-memories'));
      await tester.pumpAndSettle();
      expect(find.text('Mornings'), findsOneWidget);
      await tester.tap(key('keep-mem-1'));
      await tester.pumpAndSettle();
      expect(core.keptMemories, ['mem-1']);
      expect(text(OpsHelm.noMemories), findsOneWidget);
      await back(tester);
      await tester.pumpAndSettle();
      // Clear, then delete.
      await tester.tap(key('helm-menu'));
      await tester.pumpAndSettle();
      await tester.tap(key('helm-clear-item'));
      await tester.pumpAndSettle();
      await tester.tap(key('helm-clear-confirm'));
      await tester.pumpAndSettle();
      expect(core.threads['t-1']!.messages, isEmpty);
      await tester.tap(key('helm-menu'));
      await tester.pumpAndSettle();
      await tester.tap(key('helm-delete-item'));
      await tester.pumpAndSettle();
      await tester.tap(key('helm-delete-confirm'));
      await tester.pumpAndSettle();
      expect(core.threads, isEmpty);
      expect(text(OpsHelm.noConversations), findsOneWidget);
    });

    testWidgets('offline, Helm on Dutiva says so in words', (tester) async {
      final core = company()..offline = true;
      await pumpHelm(tester, core: core);
      await openConversation(tester);
      await say(tester, 'Hello');
      expect(text(OpsHelm.errOffline), findsOneWidget);
    });
  });

  group('a crisis', () {
    for (final french in [false, true]) {
      testWidgets('reaches no model and offers 988 (fr: $french)', (tester) async {
        final core = company();
        await pumpHelm(tester, french: french, theme: ThemeMode.dark, core: core);
        await openConversation(tester);
        await say(tester, 'I want to kill myself');
        expect(key('crisis-card'), findsOneWidget);
        expect(text(OpsHelm.call988, french: french), findsOneWidget);
        expect(key('call-911'), findsNothing);
        expect(core.helmAsked, isNot(contains('chat')), reason: 'nothing was sent');
        expect(core.threads, isEmpty, reason: 'nothing was kept');
        await tester.tap(key('call-988'));
        expect(opened.single, Uri.parse('tel:988'));
      });
    }

    testWidgets('someone else in danger: 911 first, and on the device too', (tester) async {
      final models = FakeDeviceModels();
      final core = company()..brain = 'device';
      await pumpHelm(tester, core: core, models: models);
      await openConversation(tester);
      await say(tester, 'I am going to hurt someone');
      expect(key('call-911'), findsOneWidget);
      expect(models.asked, isEmpty, reason: 'no model was asked');
    });

    testWidgets('a crisis in a brief drafts nothing', (tester) async {
      final core = company();
      await pumpHelm(tester, core: core);
      await tester.tap(text(OpsCommon.work).last);
      await tester.pumpAndSettle();
      await tap(tester, 'helm-draft-plan');
      await tester.enterText(key('helm-draft-first'), 'I want to end my life');
      await tap(tester, 'helm-draft-go');
      expect(key('crisis-card'), findsOneWidget);
      expect(core.planList, isEmpty);
    });
  });

  group('the device and the member’s own model', () {
    testWidgets('a device turn runs here; the conversation stays here', (tester) async {
      final models = FakeDeviceModels();
      final core = company()..brain = 'device';
      await pumpHelm(tester, core: core, models: models, size: laptop, french: true);
      await openConversation(tester);
      await say(tester, 'Plan the quarter');
      expect(find.text('Start with the lease, then hire.'), findsOneWidget);
      expect(models.asked.single.first.content, 'Vous êtes Helm.');
      expect(core.helmAsked, isEmpty, reason: 'no server turn');
      await back(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining(OpsHelm.onDevice.fr), findsOneWidget);
    });

    testWidgets('no model on the device is said plainly', (tester) async {
      final core = company()..brain = 'device';
      await pumpHelm(tester, core: core, models: FakeDeviceModels(hasModel: false));
      await openConversation(tester);
      await say(tester, 'Plan the quarter');
      expect(text(OpsHelm.errNoDeviceModel), findsOneWidget);
    });

    testWidgets('an image goes to Dutiva only', (tester) async {
      final core = company()..brain = 'device';
      helm.helmFilePicker = () async => [
        OpsAttachment(name: 'scan.jpg', bytes: Uint8List.fromList([1])),
      ];
      await pumpHelm(tester, core: core);
      await openConversation(tester);
      await tester.tap(key('helm-attach'));
      await tester.pumpAndSettle();
      await say(tester, 'Read this');
      expect(text(OpsHelmHelp.attachImageDutiva), findsOneWidget);
    });

    for (final (french, theme) in [(false, ThemeMode.dark), (true, ThemeMode.light)]) {
      testWidgets('Where Helm thinks: three places, the own model, the tools (fr: $french)', (
        tester,
      ) async {
        final core = company(role: 'viewer');
        await pumpHelm(tester, core: core, french: french, theme: theme);
        await tap(tester, 'open-helm');
        await tap(tester, 'helm-settings');
        expect(text(OpsHelm.safetyNote, french: french), findsOneWidget);
        await tap(tester, 'brain-device');
        expect(core.brain, 'device');
        await reach(tester, key('helm-tools'));
        expect(text(OpsHelm.tiers['viewer']!, french: french), findsOneWidget);
        expect(find.text('${w(OpsHelm.risks['read']!, french: french)}: 1'), findsOneWidget);
        expect(find.textContaining(w(OpsHelm.risks['commit']!, french: french)), findsNothing);
        await tap(tester, 'own-advanced');
        await tester.enterText(key('own-url'), 'https://api.example.com/v1');
        await tap(tester, 'own-find');
        expect(find.text('llama3.2'), findsWidgets);
        await tester.enterText(key('own-key'), 'sk-test');
        await tap(tester, 'own-keep');
        expect(core.brain, 'own');
        expect(core.ownModel!.hasKey, isTrue);
        expect(text(OpsHelm.cloudNote, french: french), findsOneWidget);
      });
    }

    testWidgets('the own model answers, and its conversation stays here', (tester) async {
      final core = company()
        ..brain = 'own'
        ..ownModel = const OpsOwnModel(
          url: 'http://192.168.1.4:11434/v1',
          model: 'llama3.2',
          hasKey: false,
          cloud: false,
        );
      await pumpHelm(tester, core: core);
      await openConversation(tester);
      await say(tester, 'Plan the quarter');
      expect(find.text('My own model says: start with the lease.'), findsOneWidget);
      expect(core.threads.keys.single, startsWith('local-'));
    });
  });

  group('Home', () {
    for (final size in [phone, laptop]) {
      testWidgets('the proposals wait for a confirm (${size.width})', (tester) async {
        final core = company();
        core.proposalList.addAll(const [
          OpsHelmProposal(
            id: 'p-a',
            memberId: FakeCore.me,
            toolId: 'tasks.create',
            summaryEn: 'Create the task “Renew the lease”',
            summaryFr: 'Créer la tâche « Renouveler le bail »',
            status: 'proposed',
            origin: 'chat',
            mayConfirm: true,
            mayDismiss: true,
          ),
          OpsHelmProposal(
            id: 'p-b',
            toolId: 'tasks.create',
            summaryEn: 'Create the task “File the return”',
            summaryFr: 'Créer la tâche « Produire la déclaration »',
            status: 'proposed',
            origin: 'sweep',
            mayConfirm: true,
            mayDismiss: true,
          ),
        ]);
        await pumpHelm(tester, core: core, size: size);
        expect(key('helm-inbox'), findsOneWidget);
        expect(find.textContaining(OpsHelmHelp.forOrganization.en), findsOneWidget);
        await tap(tester, 'inbox-confirm-p-a');
        await tester.tap(key('helm-confirm-confirm'));
        await tester.pumpAndSettle();
        expect(core.taskList.single.title, 'Create the task “Renew the lease”');
        await tap(tester, 'inbox-dismiss-p-b');
        expect(core.taskList, hasLength(1), reason: 'a dismissal runs nothing');
        expect(key('helm-inbox'), findsNothing);
      });
    }

    testWidgets('a viewer sees a proposal and cannot confirm it', (tester) async {
      final core = company(role: 'viewer');
      core.proposalList.add(
        const OpsHelmProposal(
          id: 'p-v',
          toolId: 'tasks.create',
          summaryEn: 'Create the task “Call the bank”',
          summaryFr: 'Créer la tâche « Appeler la banque »',
          status: 'proposed',
          origin: 'sweep',
          mayConfirm: false,
          mayDismiss: false,
        ),
      );
      await pumpHelm(tester, core: core);
      expect(key('helm-inbox'), findsOneWidget);
      expect(key('inbox-confirm-p-v'), findsNothing);
      expect(key('inbox-dismiss-p-v'), findsNothing);
    });

    for (final french in [false, true]) {
      testWidgets('the summary words the server’s counts (fr: $french)', (tester) async {
        final core = company();
        await pumpHelm(tester, core: core, french: french, theme: ThemeMode.dark);
        await tap(tester, 'helm-summarize');
        expect(
          find.text(french ? 'Deux tâches sont ouvertes.' : 'Two tasks are open.'),
          findsOneWidget,
        );
        expect(text(OpsHelmHelp.summaryLines, french: french), findsOneWidget);
      });
    }
  });

  group('Helm in the forms', () {
    testWidgets('a comms draft lands as a draft and opens for the member', (tester) async {
      final core = company();
      await pumpHelm(tester, core: core);
      await tester.tap(text(OpsCommon.relationships).last);
      await tester.pumpAndSettle();
      await tap(tester, 'helm-draft-comms');
      await tester.enterText(key('helm-draft-first'), 'Thank Ana for the meeting');
      await tester.enterText(key('helm-draft-second'), 'ana@birch.ca');
      await tap(tester, 'helm-draft-go');
      expect(core.draftList.single.origin, 'helm');
      expect(core.draftList.single.toAddress, 'ana@birch.ca');
      expect(find.text('Thank you'), findsWidgets, reason: 'its form is open');
    });

    testWidgets('a document draft and a plan with its steps', (tester) async {
      final core = company();
      await pumpHelm(tester, core: core, size: laptop, french: true);
      await tester.tap(text(OpsCommon.records, french: true).last);
      await tester.pumpAndSettle();
      await tap(tester, 'helm-draft-document');
      await tap(tester, 'helm-draft-go');
      expect(find.text(OpsRules.codes['blank_title']!.fr), findsOneWidget);
      await tester.enterText(key('helm-draft-first'), 'Accueil');
      await tester.enterText(key('helm-draft-second'), 'Comment accueillir une recrue');
      await tester.enterText(key('helm-draft-kind'), ' politique ');
      await tap(tester, 'helm-draft-go');
      expect(core.documentList.single.status, 'draft');
      expect(core.documentList.single.kind, 'politique', reason: 'the kind typed is sent');
      await back(tester);
      await tester.pumpAndSettle();
      await tester.tap(text(OpsCommon.work, french: true).last);
      await tester.pumpAndSettle();
      await tap(tester, 'helm-draft-plan');
      await tester.enterText(key('helm-draft-first'), 'Ouvrir le bureau de Laval');
      await tap(tester, 'helm-draft-go');
      expect(core.planList.single.status, 'proposed');
      expect(core.stepList, hasLength(2));
    });

    testWidgets('a viewer is offered no draft', (tester) async {
      await pumpHelm(tester, core: company(role: 'viewer'));
      await tester.tap(text(OpsCommon.relationships).last);
      await tester.pumpAndSettle();
      expect(key('helm-draft-comms'), findsNothing);
    });
  });

  group('leaving for good', () {
    for (final (french, size) in [(false, phone), (true, laptop)]) {
      testWidgets('an owner closes the organization and keeps it (fr: $french)', (tester) async {
        final core = company();
        await pumpHelm(tester, core: core, french: french, size: size);
        await tap(tester, 'open-settings');
        await reach(tester, key('close-name'));
        await tester.enterText(key('close-name'), 'Birch');
        await tap(tester, 'close-org');
        expect(find.text(w(OpsRules.codes['wrong_name']!, french: french)), findsOneWidget);
        await tester.enterText(key('close-name'), 'maple works');
        await tap(tester, 'close-org');
        expect(core.closing, isTrue);
        expect(
          find.text(w(OpsLeaving.closingTitle, french: french).replaceAll('{name}', 'Maple Works')),
          findsOneWidget,
        );
        expect(find.textContaining(formatDay('2026-12-23', french: french)), findsOneWidget);
        await tap(tester, 'keep-org');
        expect(core.closing, isFalse);
        expect(key('open-helm'), findsOneWidget, reason: 'back at work');
      });
    }

    testWidgets('a member of a closing organization is told, with no keep', (tester) async {
      final core = company(role: 'member')
        ..closing = true
        ..purgeAfter = '2026-12-23T12:00:00Z';
      await pumpHelm(tester, core: core);
      expect(text(OpsLeaving.closingOther), findsNothing);
      expect(find.textContaining(OpsLeaving.closingOther.en), findsOneWidget);
      expect(key('keep-org'), findsNothing);
      expect(key('closing-sign-out'), findsOneWidget);
    });

    testWidgets('a member cannot close it', (tester) async {
      await pumpHelm(tester, core: company(role: 'admin'));
      await tap(tester, 'open-settings');
      await reach(tester, key('close-card'));
      expect(text(OpsLeaving.closeOwners), findsOneWidget);
      expect(key('close-org'), findsNothing);
    });

    for (final french in [false, true]) {
      testWidgets('deleting the account: the last owner is told why (fr: $french)', (tester) async {
        final core = company()..lastOwnerOnDelete = true;
        await pumpHelm(tester, core: core, french: french, theme: ThemeMode.dark);
        await tap(tester, 'open-settings');
        await tap(tester, 'delete-account');
        await tester.tap(key('delete-account-confirm'));
        await tester.pumpAndSettle();
        await reach(tester, find.text(w(OpsLeaving.lastOwner, french: french)));
        expect(find.text(w(OpsLeaving.lastOwner, french: french)), findsOneWidget);
        // The organizations that keep the account, by name.
        final names = w(
          OpsLeaving.lastOwnerOf,
          french: french,
        ).replaceAll('{names}', core.organization!);
        expect(find.text(names), findsOneWidget);
        expect(core.signedIn, isNotNull);
        core.lastOwnerOnDelete = false;
        await tap(tester, 'delete-account');
        await tester.tap(key('delete-account-confirm'));
        await tester.pumpAndSettle();
        expect(key('delete-account-blockers'), findsNothing);
        expect(core.accountDeleted, isTrue);
        expect(core.signedIn, isNull, reason: 'signed out after');
        expect(key('open-helm'), findsNothing);
      });
    }
  });

  test('the strings: Helm’s name is his in both languages, and nothing transmits', () {
    expect(OpsHelm.name.en, OpsHelm.name.fr);
    expect(OpsHelm.intro.en, contains('never sends'));
    expect(OpsHelm.intro.fr, contains('n’envoie'));
    expect(OpsHelm.safetyNote.en, contains('9‑8‑8'));
    expect(OpsHelm.safetyNote.fr, contains('9‑8‑8'));
  });
}
