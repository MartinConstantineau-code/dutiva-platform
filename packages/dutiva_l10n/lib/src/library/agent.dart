part of '../../library.dart';

/// Library's help with tidying (ADR-0034): what it suggests, in Library's
/// words. The levels, the suggestions card and the log are the shared
/// `AgentText`; Library has no assistant of its own, so `{assistant}` is
/// the app. [FR self-authored]
abstract final class LibraryAgent {
  static const assistant = Msg('Library', 'Bibliothèque');

  // `shelf.trash_duplicate`: {copy} and {keep} are the two items' titles.
  static const trashDuplicate = Msg(
    'Move “{copy}” to Recently deleted? It’s an exact copy of “{keep}”, and you can bring it back for 30 days.',
    'Déplacer « {copy} » dans Supprimés récemment ? C’est une copie exacte de « {keep} », et vous pouvez la récupérer pendant 30 jours.',
  );
  static const trashDuplicateDone = Msg(
    'Moved “{copy}”, an exact copy of “{keep}”, to Recently deleted',
    'A déplacé « {copy} », une copie exacte de « {keep} », dans Supprimés récemment',
  );

  // `shelf.collect_author`: {author} and how many items, {n}.
  static const collectAuthor = Msg(
    'Gather the {n} items by {author} in a collection named “{author}”?',
    'Réunir les {n} éléments de {author} dans une collection nommée « {author} » ?',
  );
  static const collectAuthorDone = Msg(
    'Gathered {n} items by {author} in a collection',
    'A réuni {n} éléments de {author} dans une collection',
  );

  /// What the settings switch lets run on its own: Library only tidies.
  static const actWhat = Msg(
    'Tidying: exact copies and collections by author',
    'Rangement : copies exactes et collections par auteur',
  );
}
