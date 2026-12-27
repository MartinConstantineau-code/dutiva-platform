// Dutiva Intelligence is the merged Nova and GenAI personal assistant
// product. Claims follow the transitional implementation: encrypted local
// persistence, on-device/self-hosted inference first, Gemini cloud fallback,
// tool use, documents, memory, voice, reminders, routines, backup and
// optional sync. Do not claim distribution, sign-in, perfect extraction or
// autonomous action without confirmation.

import '../products.dart';
import '../site.dart';
import 'mocks.dart';
import 'parts.dart';

const intelligenceBoundary = Msg(
  'Dutiva Intelligence is a personal assistant, not a source of professional, medical, legal, '
      'tax or financial advice. It drafts and assists; important decisions stay with you.',
  // [FR self-authored]
  'Dutiva Intelligence est un assistant personnel, et non une source de conseils professionnels, '
      'médicaux, juridiques, fiscaux ou financiers. Il rédige et aide; les décisions importantes '
      'vous reviennent.',
);

String _contact(Lang l) {
  final subject = Uri.encodeComponent(intelligence.name.of(l));
  return '<p>${esc(const Msg('If you have a question, write to ', 'Pour toute question, écrivez à ').of(l))}'
      '<a href="mailto:support@dutiva.ca?subject=$subject">support@dutiva.ca</a>.</p>';
}

final intelligencePage = Page(
  app: 'intelligence',
  path: intelligence.path,
  side: Side.you,
  title: const Msg(
    'Dutiva Intelligence — a private personal assistant',
    // [FR self-authored]
    'Dutiva Intelligence — un assistant personnel privé',
  ),
  description: const Msg(
    'Chat, photos, documents, memory, voice, reminders and routines — local inference first, '
        'cloud only as fallback or for cloud-backed work. No hosted sign-in yet.',
    // [FR self-authored]
    'Clavardage, photos, documents, mémoire, voix, rappels et routines — inférence locale '
        'd’abord, infonuagique seulement en repli ou pour un travail propre à l’infonuagique. '
        'Pas encore de connexion hébergée.',
  ),
  body: (l) => [
    hero(
      l: l,
      aside: mockSvg(l, intelligenceMock),
      eyebrow: sideAndStatus(intelligence),
      title: const Msg(
        'Personal intelligence. Private by design.',
        // [FR self-authored]
        'Une intelligence personnelle. Privée par conception.',
      ),
      lead: const [
        Msg(
          'Dutiva Intelligence merges Nova and GenAI into one assistant product. It keeps your '
              'conversations, memory and personal records encrypted on the device first, while '
              'cloud inference remains a fallback rather than the default path.',
          // [FR self-authored]
          'Dutiva Intelligence fusionne Nova et GenAI dans un seul produit d’assistant. Il garde '
              'vos conversations, votre mémoire et vos données personnelles chiffrées sur '
              'l’appareil d’abord, tandis que l’inférence infonuagique demeure un repli plutôt '
              'que la voie par défaut.',
        ),
      ],
      actions:
          productPlansLink(l, intelligence) +
          button(
            'mailto:support@dutiva.ca?subject=${Uri.encodeComponent(intelligence.name.of(l))}',
            const Msg('Write to us', 'Nous écrire').of(l), // [FR self-authored]
          ),
    ),
    '<div class="wrap">${notice(l, intelligenceBoundary)}</div>',
    section(
      l,
      const Msg('What it does', 'Ce que ça fait'),
      cards(l, const [
        Card(
          Msg('Conversation with context', 'Conversation avec contexte'), // [FR self-authored]
          Msg(
            'Ask in text or voice. Intelligence can use the facts you asked it to remember and '
                'relevant excerpts from documents you added.',
            // [FR self-authored]
            'Posez vos questions en texte ou en voix. Intelligence peut utiliser les faits que '
                'vous lui avez demandé de retenir et des extraits pertinents des documents ajoutés.',
          ),
        ),
        Card(
          Msg('Photos and documents', 'Photos et documents'), // [FR self-authored]
          Msg(
            'Attach a photo and ask about it, or add documents and notes for local-first '
                'extraction and retrieval. Cloud is fallback when local inference cannot finish.',
            // [FR self-authored]
            'Joignez une photo et posez une question à son sujet, ou ajoutez des documents et '
                'notes pour l’extraction et la recherche locales d’abord. L’infonuagique est un '
                'repli quand l’inférence locale ne peut pas terminer.',
          ),
        ),
        Card(
          Msg(
            'Useful tools, checked first',
            'Des outils utiles, confirmés d’abord',
          ), // [FR self-authored]
          Msg(
            'It can work with memory, reminders, routines, calculations, message and call drafts, '
                'images and other device tools. Actions that leave the device open for your review '
                'before you send or confirm them.',
            // [FR self-authored]
            'Il peut utiliser la mémoire, les rappels, les routines, les calculs, les ébauches de '
                'messages et d’appels, les images et d’autres outils de l’appareil. Les actions qui '
                'quittent l’appareil s’ouvrent pour révision avant que vous les envoyiez ou les confirmiez.',
          ),
        ),
        Card(
          Msg('Encrypted and portable', 'Chiffré et portable'), // [FR self-authored]
          Msg(
            'The assistant record is stored in encrypted local persistence. Backup and restore '
                'are passphrase protected, while sync credentials and secrets stay outside backups.',
            // [FR self-authored]
            'Le dossier de l’assistant est conservé dans un stockage local chiffré. La sauvegarde '
                'et la restauration sont protégées par phrase secrète, tandis que les identifiants '
                'de synchronisation et secrets restent hors des sauvegardes.',
          ),
        ),
      ]),
    ),
    section(
      l,
      const Msg('How to start', 'Comment commencer'),
      cards(l, const [
        Card(
          Msg('Choose local first', 'Choisir le local d’abord'), // [FR self-authored]
          Msg(
            'Use a vision-capable model on the device where it fits, or connect your own '
                'self-hosted endpoint. Cloud fallback is separate.',
            // [FR self-authored]
            'Utilisez un modèle à vision sur l’appareil lorsqu’il convient, ou branchez votre '
                'propre point d’accès auto-hébergé. Le repli infonuagique est distinct.',
          ),
        ),
        Card(
          Msg('Add only what helps', 'Ajouter seulement ce qui aide'), // [FR self-authored]
          Msg(
            'Keep memory, documents, reminders and wellbeing entries only where they are useful. '
                'You can review, forget, export or delete them.',
            // [FR self-authored]
            'Gardez mémoire, documents, rappels et entrées de bien-être seulement lorsqu’ils sont '
                'utiles. Vous pouvez les réviser, les oublier, les exporter ou les supprimer.',
          ),
        ),
        Card(
          Msg(
            'Pair sync deliberately',
            'Jumeler la synchronisation délibérément',
          ), // [FR self-authored]
          Msg(
            'If you use more than one device, pairing sync is a separate choice. Restoring a '
                'backup does not silently turn it on.',
            // [FR self-authored]
            'Si vous utilisez plus d’un appareil, le jumelage de la synchronisation est un choix '
                'distinct. Restaurer une sauvegarde ne la réactive pas en silence.',
          ),
        ),
      ], numbered: true),
    ),
    section(
      l,
      const Msg('Where it stands', 'Où ça en est'),
      lines(l, [
        intelligence.previewNote!,
        Msg(
          'Dutiva Intelligence is in development and has no public hosted app or sign-in yet.',
          // [FR self-authored]
          'Dutiva Intelligence est en développement et n’a pas encore d’application hébergée ni '
              'de connexion publiques.',
        ),
        Msg(
          'Nova and the standalone GenAI prototype are being consolidated into this one product. '
              'Local inference and storage are first; managed cloud use is fallback or explicitly '
              'opted into.',
          // [FR self-authored]
          'Nova et le prototype GenAI autonome sont en voie de consolidation dans ce seul produit. '
              'L’inférence et le stockage locaux passent d’abord; l’usage de l’infonuagique gérée '
              'est un repli ou un choix explicite.',
        ),
      ]),
    ),
    everything(l, [
      section(
        l,
        const Msg('The detail', 'Le détail'),
        cards(l, const [
          Card(
            Msg('One assistant, not two', 'Un seul assistant, pas deux'), // [FR self-authored]
            Msg(
              'The merged product keeps Nova’s encrypted local assistant architecture and adds '
                  'the standalone GenAI work where it improves the same product — starting with '
                  'local photo understanding.',
              // [FR self-authored]
              'Le produit fusionné conserve l’architecture locale chiffrée de Nova et ajoute le '
                  'travail du prototype GenAI lorsqu’il améliore le même produit — en commençant '
                  'par la compréhension locale des photos.',
            ),
          ),
          Card(
            Msg('Routines and the day ahead', 'Routines et journée à venir'), // [FR self-authored]
            Msg(
              'Recurring routines, reminders and a morning briefing can bring together weather '
                  'and the tasks you choose.',
              // [FR self-authored]
              'Les routines récurrentes, les rappels et un briefing du matin peuvent réunir la '
                  'météo et les tâches que vous choisissez.',
            ),
          ),
          Card(
            Msg('Your own services', 'Vos propres services'), // [FR self-authored]
            Msg(
              'Advanced users can point the assistant at self-hosted inference, with on-device '
                  'speech where available, instead of depending only on Dutiva cloud.',
              // [FR self-authored]
              'Les personnes à l’aise peuvent diriger l’assistant vers un service d’inférence '
                  'auto-hébergé, avec la voix sur l’appareil lorsqu’elle est disponible, au lieu de '
                  'dépendre seulement de l’infonuagique Dutiva.',
            ),
          ),
          Card(
            Msg(
              'Actions stay in your hands',
              'Les actions restent entre vos mains',
            ), // [FR self-authored]
            Msg(
              'Message and call drafts open for review before you send or place them. Memory can be '
                  'reviewed, forgotten, exported or deleted.',
              // [FR self-authored]
              'Les ébauches de messages et d’appels s’ouvrent pour révision avant que vous les envoyiez '
                  'ou les composiez. La mémoire peut être révisée, oubliée, exportée ou supprimée.',
            ),
          ),
        ]),
        tint: true,
      ),
    ]),
    moreFrom(l, intelligence),
    '<div class="wrap">${_contact(l)}</div>',
  ].join('\n'),
);
