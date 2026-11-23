part of '../../hr.dart';

/// The public signing page a counterparty opens from their invitation, no
/// Dutiva account needed (ADR-0020). Ported from the web's `doclib.ts`
/// (`doclib_sign_*`, `doclib_external_*`) unless marked [FR self-authored].
abstract final class HrSigning {
  static const pageTitle = Msg(
    'Sign document | Dutiva Signature',
    'Signer le document | Dutiva Signature',
  );
  static const title = Msg('Sign document', 'Signer le document');
  static const intro = Msg(
    'Review this document and sign electronically. No Dutiva account is required.',
    'Passez ce document en revue et signez électroniquement. Aucun compte Dutiva requis.',
  );
  static const name = Msg('Signer’s full name', 'Nom complet du signataire');
  static const namePlaceholder = Msg('Type your full name', 'Saisissez votre nom complet');
  static const draw = Msg('Draw', 'Dessiner');
  static const type = Msg('Type', 'Saisir');
  static const clear = Msg('Clear', 'Effacer');
  static const drawHere = Msg(
    // [FR self-authored]
    'Sign here with your finger, a pen or the mouse.',
    'Signez ici avec le doigt, un stylet ou la souris.',
  );
  static const consent = Msg(
    'I agree to sign this document electronically using Dutiva Signature and understand this creates a signing record tied to my account.',
    'J’accepte de signer ce document électroniquement au moyen de la Signature Dutiva et je comprends qu’un registre de signature sera associé à mon compte.',
  );
  static const legalNotice = Msg(
    'Dutiva provides workflow support for electronic signatures. Whether an electronic signature is appropriate for your document, jurisdiction, and purpose is your responsibility to confirm.',
    'Dutiva offre un soutien de flux pour les signatures électroniques. Il vous appartient de confirmer si une signature électronique convient à votre document, juridiction et objectif.',
  );
  static const decline = Msg('Decline to sign', 'Refuser de signer');
  static const declined = Msg('Signature declined', 'Signature refusée');
  static const waitingTurn = Msg(
    'Waiting for an earlier signer in the sequence.',
    'En attente d’un signataire précédent dans la séquence.',
  );
  static const notFound = Msg(
    'Signature link not found or expired.',
    'Lien de signature introuvable ou expiré.',
  );
  static const invalidLink = Msg(
    'This signing link is invalid, expired, or has been revoked.',
    'Ce lien de signature est invalide, expiré ou a été révoqué.',
  );
  static const signedTitle = Msg('Signature recorded', 'Signature enregistrée');
  static const signedBody = Msg(
    'Thank you — your signature has been captured. You may close this page.',
    'Merci — votre signature a été enregistrée. Vous pouvez fermer cette page.',
  );
  static const signedPartialTitle = Msg(
    'Your signature is recorded',
    'Votre signature est enregistrée',
  );
  static const signedPartialBody = Msg(
    'Thank you — your part is complete. Other signers still need to sign before the document is fully executed. You may close this page.',
    'Merci — votre partie est complète. D’autres signataires doivent encore signer avant que le document soit entièrement exécuté. Vous pouvez fermer cette page.',
  );
  static const failed = Msg(
    'Could not record your signature. Check your connection and try again.',
    'Impossible d’enregistrer votre signature. Vérifiez votre connexion et réessayez.',
  );
  static const limit = Msg(
    // [FR self-authored]: the server's words, which the web shows raw.
    'Too many signing requests. Please try again shortly.',
    'Trop de demandes de signature. Veuillez réessayer sous peu.',
  );
}
