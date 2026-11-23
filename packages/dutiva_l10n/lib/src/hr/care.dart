part of '../../hr.dart';

/// Export, help and the Advisor's memory (ADR-0020). All [FR self-authored].
abstract final class HrCare {
  static const export = Msg('Export your data', 'Exporter vos données');
  static const exportNote = Msg(
    'One file with everything you can see in this organization, as this device holds it, conversations kept on this device included. Sync first for the latest.',
    'Un fichier avec tout ce que vous voyez dans cette organisation, tel que cet appareil le conserve, y compris les conversations gardées sur cet appareil. Synchronisez d’abord pour la version la plus récente.',
  );
  static const exportNow = Msg('Export', 'Exporter');
  static const exportSubject = Msg('Dutiva HR export', 'Exportation Dutiva RH');

  static const help = Msg('Get help', 'Obtenir de l’aide');
  static const helpNote = Msg(
    'Write to Dutiva. You get a reference, and an answer by email.',
    'Écrivez à Dutiva. Vous recevez une référence, puis une réponse par courriel.',
  );
  static const topic = Msg('About', 'Sujet');
  static const subject = Msg('In a few words', 'En quelques mots');
  static const details = Msg(
    'What happened, or what you need',
    'Ce qui s’est passé, ou ce dont vous avez besoin',
  );
  static const sendHelp = Msg('Send', 'Envoyer');
  static const helpSent = Msg('Sent. Your reference: {ref}.', 'Envoyé. Votre référence : {ref}.');
  static const helpNeedsNetwork = Msg(
    'Sending needs a connection. Your words are still here.',
    'L’envoi demande une connexion. Vos mots sont toujours là.',
  );
  static const topicAccount = Msg('Signing in', 'Connexion');
  static const topicBilling = Msg('Billing', 'Facturation');
  static const topicTechnical = Msg('Something is not working', 'Quelque chose ne fonctionne pas');
  static const topicQuestion = Msg('A question about the product', 'Une question sur le produit');
  static const topicPrivacy = Msg(
    'Privacy, or deleting our data',
    'Confidentialité ou suppression de nos données',
  );
  static const topicSecurity = Msg('Security', 'Sécurité');
  static const topicAccessibility = Msg('Accessibility', 'Accessibilité');
  static const topicComplaint = Msg('A complaint', 'Une plainte');
  static const topicOther = Msg('Something else', 'Autre chose');

  static const memory = Msg('What the Advisor remembers', 'Ce que le Conseiller retient');
  static const memoryNote = Msg(
    'Facts the Advisor keeps to answer better. One it inferred waits for a person to confirm it; forget anything that should not be kept.',
    'Les faits que le Conseiller garde pour mieux répondre. Un fait déduit attend qu’une personne le confirme; oubliez ce qui ne devrait pas être gardé.',
  );
  static const memoryEmpty = Msg('Nothing kept yet.', 'Rien de gardé pour l’instant.');
  static const inferred = Msg('Inferred, not confirmed', 'Déduit, non confirmé');
  static const confirmed = Msg('Confirmed', 'Confirmé');
  static const sensitive = Msg('Sensitive', 'Sensible');
  static const held = Msg(
    'Under legal hold: it cannot be forgotten',
    'Sous retenue légale : il ne peut pas être oublié',
  );
  static const confirm = Msg('Confirm', 'Confirmer');
  static const correct = Msg('Correct', 'Corriger');
  static const forget = Msg('Forget', 'Oublier');
  static const correctTitle = Msg('Correct this fact', 'Corriger ce fait');
}
