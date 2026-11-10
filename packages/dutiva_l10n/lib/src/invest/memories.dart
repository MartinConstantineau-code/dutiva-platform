// Ported from the Invest web app (dutiva-canada/invest, commit d5d0d4e):
// src/surfaces/you/messages.ts (the You page's memories) and
// src/surfaces/tally/messages.ts (Accept, Dismiss on Tally's proposals).
// Authored French from the web app, not self-authored here.

part of '../../invest.dart';

/// What the web app says about memories, on You and on Tally's proposals.
abstract final class InvestMemoryText {
  static const memories = Msg('Memories', 'Souvenirs');
  static const memoriesHint = Msg(
    'Lasting facts you approved. Tally keeps them in mind but never treats them as instructions.',
    'Faits durables que vous avez approuvés. Tally en tient compte, mais jamais comme des instructions.',
  );
  static const noMemories = Msg(
    'No memories yet. Facts you approve from Tally show up here.',
    'Aucun souvenir pour l\'instant. Les faits de Tally que vous approuvez s\'affichent ici.',
  );
  static const addMemoryOpen = Msg('Add a memory', 'Ajouter un souvenir');
  static const memoryInput = Msg('New memory', 'Nouveau souvenir');
  static const memoryExample = Msg(
    'e.g. I don\'t want more than 10% in any one company.',
    'p. ex. Je ne veux pas plus de 10 % dans une seule entreprise.',
  );
  static const kindPreference = Msg('Preference', 'Préférence');
  static const kindPlan = Msg('Plan', 'Plan');
  static const kindFact = Msg('Fact', 'Fait');
  static const kindPhilosophy = Msg('Philosophy', 'Philosophie');
  static const sourceManual = Msg('Added by you', 'Ajouté par vous');
  static const sourceTally = Msg('From Tally', 'De Tally');
  static const accept = Msg('Accept', 'Accepter');
  static const dismiss = Msg('Dismiss', 'Écarter');
}
