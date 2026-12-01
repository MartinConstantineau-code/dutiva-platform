part of '../../careers.dart';

/// The candidate's profile and résumé.
abstract final class CareersProfileText {
  static const title = Msg('Your profile', 'Votre profil'); // [FR self-authored]
  static const intro = Msg(
    'Create a free candidate profile once; reuse it for every application.',
    'Créez un profil candidat gratuit une fois; réutilisez-le pour chaque candidature.',
  );
  static const name = Msg('Full name', 'Nom complet');
  static const email = Msg('Email', 'Courriel');
  static const phone = Msg('Phone', 'Téléphone'); // [FR self-authored]
  static const location = Msg('Location', 'Lieu');
  static const headline = Msg('Headline', 'Titre professionnel'); // [FR self-authored]
  static const summary = Msg('Summary', 'Résumé'); // [FR self-authored]
  static const resume = Msg('Résumé', 'CV');
  static const resumeHint = Msg(
    // [FR self-authored]
    'Paste your résumé, or read it from a file.',
    'Collez votre CV, ou lisez-le depuis un fichier.',
  );
  static const coverLetter = Msg(
    // [FR self-authored]
    'A cover letter you reuse (optional)',
    'Une lettre de motivation à réutiliser (facultative)',
  );
  static const linkedin = Msg('LinkedIn', 'LinkedIn');
  static const website = Msg('Website', 'Site Web'); // [FR self-authored]
  static const currentRole = Msg('Current role', 'Poste actuel');
  static const years = Msg('Years of experience', 'Années d’expérience');
  static const workAuthorization = Msg('Work authorization', 'Autorisation de travail');

  /// A work authorization in words.
  static Msg authorization(String code) => switch (code) {
    'authorized' => const Msg(
      'Authorized to work in Canada',
      'Autorisation de travailler au Canada',
    ),
    'needs_sponsorship' => const Msg('Needs sponsorship', 'Parrainage requis'),
    _ => const Msg('Not known yet', 'Pas encore connue'),
  };

  static const readFile = Msg(
    // [FR self-authored]
    'Read my résumé from a file',
    'Lire mon CV depuis un fichier',
  );
  static const readFileHint = Msg(
    // [FR self-authored]
    'PDF, Word or text. It’s read on this device; fields you already filled stay as you typed them.',
    'PDF, Word ou texte. Il est lu sur cet appareil; les champs déjà remplis restent tels que vous les avez saisis.',
  );
  static const readDone = Msg(
    // [FR self-authored]
    'Read. Check the fields, then save.',
    'Lu. Vérifiez les champs, puis enregistrez.',
  );
  static const saveProfile = Msg('Save profile', 'Enregistrer le profil'); // [FR self-authored]
}
