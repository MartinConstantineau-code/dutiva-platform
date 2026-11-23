part of '../../hr.dart';

/// The Advisor's proposed actions: the confirm card and what an action
/// did (ADR-0020, decision 7). Ported from the web's `agent.ts`, whose
/// French is itself self-authored, so every string is marked so.
abstract final class HrActions {
  // The card.
  static const eyebrow = Msg('Proposed action', 'Action proposée'); // [FR self-authored]
  static const tierRead = Msg('Read', 'Lecture'); // [FR self-authored]
  static const tierWrite = Msg(
    // [FR self-authored]
    'Writes to workspace',
    'Écrit dans l’espace de travail',
  );
  static const confirm = Msg('Confirm', 'Confirmer'); // [FR self-authored]
  static const run = Msg('Run', 'Exécuter'); // [FR self-authored]
  static const decline = Msg('Decline', 'Refuser'); // [FR self-authored]
  static const working = Msg('Working…', 'En cours…'); // [FR self-authored]
  static const declined = Msg(
    // [FR self-authored]
    'Declined — nothing changed.',
    'Refusé — rien n’a changé.',
  );

  // Refusals, by the core's codes.
  static const forbidden = Msg(
    // [FR self-authored]
    'Your role doesn’t allow this action.',
    'Votre rôle ne permet pas cette action.',
  );
  static const unknownTool = Msg(
    // [FR self-authored]
    'That action isn’t available.',
    'Cette action n’est pas offerte.',
  );
  static const badParam = Msg(
    // [FR self-authored]
    'A detail didn’t check out.',
    'Un détail n’a pas passé la vérification.',
  );
  static const failed = Msg(
    // [FR self-authored]
    'The action couldn’t complete — nothing was changed.',
    'L’action n’a pas abouti — rien n’a été modifié.',
  );
  static const offline = Msg(
    // [FR self-authored]
    'This action needs a connection. Nothing was changed.',
    'Cette action a besoin d’une connexion. Rien n’a été modifié.',
  );
  static const taskNotFound = Msg(
    // [FR self-authored]
    'No task matches that title.',
    'Aucune tâche ne correspond à ce titre.',
  );
  static const messageNotFound = Msg(
    // [FR self-authored]
    'No register entry matches that title.',
    'Aucune entrée du registre ne correspond à ce titre.',
  );
  static const docNotFound = Msg(
    // [FR self-authored]
    'No document matches that title or reference.',
    'Aucun document ne correspond à ce titre ou à cette référence.',
  );
  static const approveNotAllowed = Msg(
    // [FR self-authored]
    'That document can’t be approved — it’s already been sent, signed, archived or voided.',
    'Ce document ne peut pas être approuvé — il a déjà été envoyé, signé, archivé ou annulé.',
  );
  static const needsApproved = Msg(
    // [FR self-authored]
    'That document must be approved before it can go out for signature.',
    'Ce document doit être approuvé avant l’envoi en signature.',
  );
  static const alreadySent = Msg(
    // [FR self-authored]
    'A signature envelope already exists for that document.',
    'Une enveloppe de signature existe déjà pour ce document.',
  );
  static const badEmail = Msg(
    // [FR self-authored]
    'That doesn’t look like an email address.',
    'Ça ne ressemble pas à un courriel.',
  );

  // What an action is, on its card.
  static Msg label(String tool) => switch (tool) {
    'tasks.list' => const Msg('List tasks', 'Lister les tâches'), // [FR self-authored]
    'tasks.create' => const Msg('Create a task', 'Créer une tâche'), // [FR self-authored]
    'tasks.complete' => const Msg(
      // [FR self-authored]
      'Mark a task done',
      'Marquer une tâche comme terminée',
    ),
    'communications.list' => const Msg(
      // [FR self-authored]
      'List logged communications',
      'Lister les communications consignées',
    ),
    'communications.log' => const Msg(
      // [FR self-authored]
      'Log a communication',
      'Consigner une communication',
    ),
    'communications.mark_sent' => const Msg(
      // [FR self-authored]
      'Record a communication as sent',
      'Consigner une communication comme envoyée',
    ),
    'documents.list' => const Msg('List documents', 'Lister les documents'), // [FR self-authored]
    'documents.templates' => const Msg(
      'List templates',
      'Lister les modèles',
    ), // [FR self-authored]
    'documents.pending_signatures' => const Msg(
      // [FR self-authored]
      'Signature queue',
      'File de signature',
    ),
    'documents.approve' => const Msg(
      // [FR self-authored]
      'Approve document',
      'Approuver le document',
    ),
    'documents.send_for_signature' => const Msg(
      // [FR self-authored]
      'Send for signature',
      'Envoyer pour signature',
    ),
    _ => Msg(tool, tool),
  };

  // What an action did.
  static const taskCreated = Msg('Task created — {x}.', 'Tâche créée — {x}.'); // [FR self-authored]
  static const taskDone = Msg('Task done — {x}.', 'Tâche terminée — {x}.'); // [FR self-authored]
  static const taskAlready = Msg(
    'Already done — {x}.',
    'Déjà terminée — {x}.',
  ); // [FR self-authored]
  static const logged = Msg('Logged — {x} ({s}).', 'Consignée — {x} ({s}).'); // [FR self-authored]
  static const markedSent = Msg(
    // [FR self-authored]
    'Recorded as sent — {x}.',
    'Consignée comme envoyée — {x}.',
  );
  static const sentAlready = Msg(
    // [FR self-authored]
    'Already recorded as sent — {x}.',
    'Déjà consignée comme envoyée — {x}.',
  );
  static const approved = Msg('Approved — {x}.', 'Approuvé — {x}.'); // [FR self-authored]
  static const approvedAlready = Msg(
    // [FR self-authored]
    'Already approved — {x}.',
    'Déjà approuvé — {x}.',
  );
  static const sentForSignature = Msg(
    // [FR self-authored]
    'Sent for signature — {x} — {y}.',
    'Envoyé pour signature — {x} — {y}.',
  );

  // What a read found.
  static const tasksNone = Msg(
    'No tasks match.',
    'Aucune tâche ne correspond.',
  ); // [FR self-authored]
  static const messagesNone = Msg(
    // [FR self-authored]
    'No logged communications match.',
    'Aucune communication consignée ne correspond.',
  );
  static const docsNone = Msg(
    'No documents match.',
    'Aucun document ne correspond.',
  ); // [FR self-authored]
  static const templatesNone = Msg(
    'No templates match.',
    'Aucun modèle ne correspond.',
  ); // [FR self-authored]
  static const signingNone = Msg(
    // [FR self-authored]
    'Nothing is out for signature.',
    'Rien n’est en attente de signature.',
  );
  static const tasksFound = Msg('{n} task:', '{n} tâche :'); // [FR self-authored]
  static const tasksFoundOther = Msg('{n} tasks:', '{n} tâches :'); // [FR self-authored]
  static const messagesFound = Msg(
    '{n} communication:',
    '{n} communication :',
  ); // [FR self-authored]
  static const messagesFoundOther = Msg(
    // [FR self-authored]
    '{n} communications:',
    '{n} communications :',
  );
  static const docsFound = Msg('{n} document:', '{n} document :'); // [FR self-authored]
  static const docsFoundOther = Msg('{n} documents:', '{n} documents :'); // [FR self-authored]
  static const templatesFound = Msg('{n} template:', '{n} modèle :'); // [FR self-authored]
  static const templatesFoundOther = Msg('{n} templates:', '{n} modèles :'); // [FR self-authored]
  static const signingFound = Msg(
    // [FR self-authored]
    '{n} awaiting signature:',
    '{n} en attente de signature :',
  );
  static const more = Msg('+{n} more', '+{n} autre'); // [FR self-authored]
  static const moreOther = Msg('+{n} more', '+{n} autres'); // [FR self-authored]
}
