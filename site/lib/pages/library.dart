// Dutiva Library (Dutiva Bibliothèque, ADR-0028): a private vault for a
// person's own files. It has no fact sheet yet, so its claims follow what
// is built, as docs/wiki/Library-App.md describes it: a testing build with
// no sign-in that keeps real files, encrypted, on the device. Never claim
// sign-in, sync between a person's devices through Dutiva, or a phone app.

import '../products.dart';
import '../site.dart';
import 'mocks.dart';
import 'parts.dart';

/// What end-to-end encryption costs (ADR-0028, decision 3), near every way in.
const libraryKeyNotice = Msg(
  'Your files are encrypted with a key only your device holds. Dutiva can’t open them or '
      'reset that key: if you lose the device or its key, you lose the files. In a browser, '
      'clearing the site’s data removes them too.',
  // [FR self-authored]
  'Vos fichiers sont chiffrés avec une clé que seul votre appareil détient. Dutiva ne peut ni '
      'les ouvrir ni réinitialiser cette clé : si vous perdez l’appareil ou sa clé, vous perdez '
      'les fichiers. Dans un navigateur, effacer les données du site les supprime aussi.',
);

String _try(Lang l, {bool primary = true}) => button(
  library.app!,
  const Msg('Open the app', 'Ouvrir l’application').of(l), // [FR self-authored]
  primary: primary,
);

String _contact(Lang l) {
  final subject = Uri.encodeComponent(library.name.of(l));
  return '<p>${esc(const Msg('If you have a question, write to ', 'Pour toute question, écrivez à ').of(l))}' // [FR self-authored]
      '<a href="mailto:support@dutiva.ca?subject=$subject">support@dutiva.ca</a>.</p>';
}

final libraryPage = Page(
  app: 'library',
  path: library.path,
  side: Side.you,
  title: const Msg(
    'Dutiva Library — private, encrypted storage for your own files',
    // [FR self-authored]
    'Dutiva Bibliothèque — stockage privé et chiffré pour vos propres fichiers',
  ),
  description: const Msg(
    'Keep your own documents, books, films, music and photos in one private library, '
        'encrypted on your device. No sign-in yet.',
    // [FR self-authored]
    'Gardez vos propres documents, livres, films, musique et photos dans une bibliothèque'
        ' privée, chiffrée sur votre appareil. Pas encore de connexion.',
  ),
  body: (l) => [
    hero(
      l: l,
      aside: mockSvg(l, libraryMock),
      eyebrow: sideAndStatus(library),
      title: const Msg(
        'Your collection. Your private space.',
        'Votre collection. Votre espace privé.', // [FR self-authored]
      ),
      lead: const [
        Msg(
          'Dutiva Library keeps your documents, books, films, music and photos in one place, '
              'and encrypts each one on your device before it’s kept.',
          // [FR self-authored]
          'Dutiva Bibliothèque garde vos documents, livres, films, musique et photos au même '
              'endroit, et chiffre chacun sur votre appareil avant de le conserver.',
        ),
      ],
      actions:
          _try(l) +
          productPlansLink(l, library) +
          button(
            'mailto:support@dutiva.ca?subject=${Uri.encodeComponent(library.name.of(l))}',
            const Msg('Write to us', 'Nous écrire').of(l), // [FR self-authored]
          ),
    ),
    '<div class="wrap">${notice(l, libraryKeyNotice)}</div>',
    section(
      l,
      const Msg('What it does', 'Ce que ça fait'),
      cards(l, const [
        Card(
          Msg('Everything on one shelf', 'Tout sur une même tablette'), // [FR self-authored]
          Msg(
            'Add as many files as you like, sort them, filter them by kind — documents, books, '
                'videos, audio, images — and gather them into collections.',
            // [FR self-authored]
            'Ajoutez autant de fichiers que vous voulez, triez-les, filtrez-les par type — '
                'documents, livres, vidéos, audio, images — et regroupez-les en collections.',
          ),
        ),
        Card(
          Msg('Open them in the app', 'Ouvrez-les dans l’application'), // [FR self-authored]
          Msg(
            'Read books chapter by chapter, view PDFs and pictures, and play video and audio. '
                'Each one picks up where you left off.',
            // [FR self-authored]
            'Lisez vos livres chapitre par chapitre, consultez PDF et images, et faites jouer '
                'vidéos et audio. Chacun reprend là où vous l’aviez laissé.',
          ),
        ),
        Card(
          Msg('Find what you kept', 'Retrouvez ce que vous gardez'), // [FR self-authored]
          Msg(
            'Search your library, and give any item a title, an author, tags and notes of '
                'your own.',
            // [FR self-authored]
            'Cherchez dans votre bibliothèque, et donnez à chaque élément un titre, un auteur, '
                'des étiquettes et vos propres notes.',
          ),
        ),
        Card(
          Msg(
            'Your own storage, if you want it',
            'Votre propre stockage, au besoin',
          ), // [FR self-authored]
          Msg(
            'Keep items on an S3-compatible server you run, such as MinIO, Garage or a NAS, as '
                'well as on this device. They go there already encrypted.',
            // [FR self-authored]
            'Gardez des éléments sur un serveur compatible S3 que vous gérez, comme MinIO, '
                'Garage ou un NAS, en plus de cet appareil. Ils y arrivent déjà chiffrés.',
          ),
        ),
        Card(
          Msg('A way back', 'Un retour possible'), // [FR self-authored]
          Msg(
            'A deleted item goes to Recently deleted first, with Undo.',
            // [FR self-authored]
            'Un élément supprimé passe d’abord par Supprimés récemment, avec Annuler.',
          ),
        ),
      ]),
      tint: true,
    ),
    section(
      l,
      const Msg('Where it stands', 'Où en est le projet'), // [FR self-authored]
      '${lines(l, [const Msg(
        'It runs in your browser.',
        'Elle fonctionne dans votre navigateur.', // [FR self-authored]
      ), library.previewNote!, const Msg(
        'Sign-in isn’t built yet. We don’t have a date to share.',
        // [FR self-authored]
        'La connexion n’est pas encore construite. Nous n’avons pas de date à annoncer.',
      )])}'
      '<div class="actions">${_try(l, primary: false)}</div>'
      // The key notice stands once, at the opening (the 2026-11-30 audit).
      '${_contact(l)}',
    ),
    everything(l, [
      section(
        l,
        const Msg('How it keeps them private', 'Comment ils restent privés'), // [FR self-authored]
        lines(l, const [
          Msg(
            'Each file is encrypted on your device, piece by piece, before it’s kept. Dutiva '
                'never receives your files.',
            // [FR self-authored]
            'Chaque fichier est chiffré sur votre appareil, morceau par morceau, avant d’être '
                'conservé. Dutiva ne reçoit jamais vos fichiers.',
          ),
          Msg(
            'A video, a song or a PDF opens from a temporary copy that’s dropped when you close '
                'it.',
            // [FR self-authored]
            'Une vidéo, une chanson ou un PDF s’ouvre à partir d’une copie temporaire, effacée '
                'quand vous le fermez.',
          ),
        ]),
      ),
    ]),
    moreFrom(l, library),
  ].join('\n'),
);
