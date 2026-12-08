// Ported from the Wellness web app (Wellness repo, commit 995b633),
// src/i18n/messages/portal.ts: Mira's proposals, her tools drawer and You's
// "What Mira knows"; and guide.ts: "Still true?" (the web key is beside
// each entry). The web marks this French [FR self-authored]; it needs
// review before release.

part of '../../wellness.dart';

/// What the web says about Mira's memories: proposing one, keeping it, and
/// the member's list of what she knows.
abstract final class WellnessMemoryText {
  // A proposal in the conversation.
  static const proposeRemember = Msg('Remember this', 'Retenir ceci'); // mira_prop_memory
  static const yes = Msg('Yes', 'Oui'); // mira_prop_yes
  static const yesThisDevice = Msg(
    'Just this device',
    'Cet appareil seulement',
  ); // mira_prop_yes_device
  static const noThanks = Msg('No thanks', 'Non merci'); // mira_prop_no
  static const kept = Msg('Kept', 'Retenu'); // mira_proposal_kept
  static const keptOnDevice = Msg(
    'Kept on this device',
    'Retenu sur cet appareil',
  ); // mira_proposal_kept_device
  static const passed = Msg('Declined', 'Refusé'); // mira_proposal_passed

  // Her tools drawer.
  static const whatMiraRemembers = Msg(
    'What Mira remembers',
    'Ce que Mira retient',
  ); // mira_tools_memories
  static const whatMiraRemembersHint = Msg(
    'Only what you told her or confirmed — forgetting removes it for good.',
    'Seulement ce que vous lui avez dit ou confirmé — oublier l’efface pour de bon.',
  ); // mira_tools_mem_d
  static const nothingSaved = Msg(
    'Nothing saved yet.',
    'Rien de retenu pour l’instant.',
  ); // mira_tools_mem_none
  static const forget = Msg('Forget', 'Oublier'); // mira_mem_forget, you_mem_forget

  // You: what Mira knows.
  static const whatMiraKnows = Msg('What Mira knows', 'Ce que Mira sait'); // you_knows_t
  static const whatMiraKnowsHint = Msg(
    'The profile basics above, plus anything you let her keep below. Nothing hidden — forget any of it.',
    'Les repères ci-dessus, plus ce que vous lui laissez garder. Rien de caché — oubliez-en n’importe quoi.',
  ); // you_knows_d
  static const teach = Msg('Teach Mira', 'Confier à Mira'); // you_teach
  static const teachHint = Msg(
    'Tell Mira something worth remembering…',
    'Dites à Mira quelque chose à retenir…',
  ); // you_teach_ph
  static const teachDeviceOnly = Msg(
    'Keep it on this device only — never synced.',
    'Garder sur cet appareil seulement — jamais synchronisé.',
  ); // you_teach_device
  static const noneYet = Msg(
    'Nothing yet — she only keeps what you confirm or write here.',
    'Rien pour l’instant — elle ne garde que ce que vous confirmez ou écrivez ici.',
  ); // you_mem_none
  static const sourceMember = Msg('you told her', 'vous le lui avez dit'); // you_mem_source_member
  static const sourceMira = Msg('suggested by Mira', 'proposé par Mira'); // you_mem_source_mira
  static const onThisDevice = Msg('on this device', 'sur cet appareil'); // you_mem_device
  static const syncPending = Msg(
    'waiting to sync',
    'en attente de synchronisation',
  ); // [FR self-authored]
  static const syncRejected = Msg(
    'sync needs review',
    'synchronisation à vérifier',
  ); // [FR self-authored]
  static const syncHeld = Msg(
    'review needed before sync',
    'vérification nécessaire avant synchronisation',
  ); // [FR self-authored]
  static const syncRetry = Msg(
    'Review and sync again',
    'Vérifier et synchroniser à nouveau',
  ); // [FR self-authored]

  // From the field guide (guide.ts): the review question.
  static const stillTrue = Msg('Still true?', 'Toujours vrai?'); // guide_still_true
}
