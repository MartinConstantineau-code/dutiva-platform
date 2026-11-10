// Ported from the Invest web app (dutiva-canada/invest, commit d5d0d4e),
// src/i18n/common.ts `STATUS_LABEL`.

part of '../../invest.dart';

/// The word shown for a stored status. Keys stay the raw enum; only the
/// displayed word is localized. Everything the daily check scores shares
/// one scale: On track, Needs a look, Off track, Not checked yet.
const investStatus = <String, Msg>{
  'healthy': Msg('On track', 'En bonne voie'),
  'on_track': Msg('On track', 'En bonne voie'),
  'achieved': Msg('Reached', 'Atteint'),
  'executed': Msg('Done', 'Faite'),
  'accepted': Msg('Accepted', 'Acceptée'),
  'tailwind': Msg('Tailwind', 'Vent favorable'),
  'deposit': Msg('Deposit', 'Dépôt'),
  'dividend': Msg('Dividend', 'Dividende'),
  'drifting': Msg('Needs a look', 'À revoir'),
  'behind': Msg('Needs a look', 'À revoir'),
  'expired': Msg('Expired', 'Expiré'),
  'stale': Msg('Stale', 'Périmé'),
  'broken': Msg('Off track', 'Hors de cible'),
  'missed': Msg('Off track', 'Hors de cible'),
  'withdrawal': Msg('Withdrawal', 'Retrait'),
  'failed': Msg('Failed', 'Échoué'),
  'headwind': Msg('Headwind', 'Vent contraire'),
  'queued': Msg('Approved', 'Approuvée'),
  'acknowledged': Msg('Acknowledged', 'Pris en compte'),
  'monitor': Msg('Monitor', 'Surveiller'),
  'draft': Msg('To review', 'À revoir'),
  'new': Msg('New', 'Nouveau'),
  'pending': Msg('Pending', 'En attente'),
  'unscanned': Msg('Not checked yet', 'Pas encore vérifié'),
  'not_ready': Msg('Not ready', 'Pas prêt'),
  'awaiting': Msg('Waiting for your answers', 'En attente de vos réponses'),
  'unsigned': Msg('Draft', 'Brouillon'),
  'live': Msg('Live', 'Actif'),
  'cancelled': Msg('Cancelled', 'Annulé'),
  'dismissed': Msg('Dismissed', 'Rejetée'),
  'archived': Msg('Archived', 'Archivé'),
  'active': Msg('Active', 'Actif'),
  'paper': Msg('Paper', 'Papier'),
  'external': Msg('External', 'Externe'),
  'ok': Msg('OK', 'OK'),
  'partial': Msg('Partial', 'Partiel'),
  'screen': Msg('Screen', 'Filtrage'),
  'insight': Msg('Insight', 'Observation'),
  'alert': Msg('Alert', 'Alerte'),
  'thesis': Msg('Reason', 'Raison'),
  'goal': Msg('Goal', 'Objectif'),
  'scan': Msg('Topic', 'Sujet'),
};

/// An unknown stored status renders as itself rather than failing.
Msg statusLabel(String status) => investStatus[status] ?? Msg(status, status);
