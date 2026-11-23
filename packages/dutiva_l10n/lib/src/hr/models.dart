part of '../../hr.dart';

/// Where Dutiva's Advisor runs: the server's model routes, which Dutiva
/// staff manage (ADR-0020). Ported from the web's `aiModels.ts`, whose
/// French is itself self-authored, so every string is marked so.
abstract final class HrModels {
  static const title = Msg('AI models', 'Modèles d’IA'); // [FR self-authored]
  static const staffNote = Msg(
    // [FR self-authored]
    'Dutiva staff only: these routes serve every organization. A change applies to the next Advisor message.',
    'Personnel de Dutiva seulement : ces routes servent toutes les organisations. Un changement s’applique au prochain message du Conseiller.',
  );
  static const providers = Msg('Model providers', 'Fournisseurs de modèles'); // [FR self-authored]
  static const providersNote = Msg(
    // [FR self-authored]
    'The Advisor calls the active route’s provider over an OpenAI-compatible endpoint. A local server (Ollama, LM Studio, vLLM) on your network works the same way — register its URL, then point a route at it. The URL must be reachable from Dutiva’s cloud, not just this browser — a LAN address needs a tunnel or a public hostname.',
    'Le Conseiller appelle le fournisseur de la route active via un point de terminaison compatible OpenAI. Un serveur local (Ollama, LM Studio, vLLM) sur votre réseau fonctionne de la même façon — enregistrez son URL, puis dirigez une route vers lui. L’URL doit être joignable depuis l’infonuagique de Dutiva, pas seulement depuis ce navigateur — une adresse de réseau local exige un tunnel ou un nom d’hôte public.',
  );
  static const providersEmpty = Msg(
    // [FR self-authored]
    'No providers yet — register one below.',
    'Aucun fournisseur pour l’instant — enregistrez-en un ci-dessous.',
  );
  static const active = Msg('Active', 'Actif'); // [FR self-authored]
  static const inactive = Msg('Inactive', 'Inactif'); // [FR self-authored]
  static const keyless = Msg('No API key', 'Sans clé API'); // [FR self-authored]
  static const keyed = Msg('Key via env', 'Clé via env.'); // [FR self-authored]
  static const activate = Msg('Activate', 'Activer'); // [FR self-authored]
  static const deactivate = Msg('Deactivate', 'Désactiver'); // [FR self-authored]
  static const probe = Msg('Test', 'Tester'); // [FR self-authored]
  static const probeOk = Msg(
    // [FR self-authored]: "this device" where the web says "this browser".
    'Reachable from this device ({count} models listed).',
    'Joignable depuis cet appareil ({count} modèles listés).',
  );
  static const probeFail = Msg(
    // [FR self-authored]
    'Not reachable from this device. Dutiva’s servers may still reach it.',
    'Injoignable depuis cet appareil. Les serveurs de Dutiva peuvent quand même le joindre.',
  );

  static const register = Msg(
    'Register a local provider',
    'Enregistrer un fournisseur local',
  ); // [FR self-authored]
  static const name = Msg('Display name', 'Nom affiché'); // [FR self-authored]
  static const namePlaceholder = Msg(
    'e.g. Office Ollama',
    'p. ex. Ollama du bureau',
  ); // [FR self-authored]
  static const url = Msg('Base URL', 'URL de base'); // [FR self-authored]
  static const urlPlaceholder = Msg(
    // [FR self-authored]
    'https://llm.your-org.ca/v1',
    'https://llm.votre-org.ca/v1',
  );
  static const secret = Msg(
    // [FR self-authored]
    'Secret env name (optional)',
    'Nom de la variable secrète (facultatif)',
  );
  static const secretNote = Msg(
    // [FR self-authored]
    'Name of an edge-function secret holding the API key. Leave blank for keyless local servers.',
    'Nom d’un secret de fonction edge contenant la clé API. Laissez vide pour les serveurs locaux sans clé.',
  );
  static const accepts = Msg('Accepts', 'Accepte'); // [FR self-authored]
  static const text = Msg('Text', 'Texte'); // [FR self-authored]
  static const images = Msg('Images', 'Images'); // [FR self-authored]
  static const documents = Msg('Documents', 'Documents'); // [FR self-authored]
  static const registerSubmit = Msg(
    'Register provider',
    'Enregistrer le fournisseur',
  ); // [FR self-authored]
  static const registered = Msg(
    'Provider registered.',
    'Fournisseur enregistré.',
  ); // [FR self-authored]

  static const routes = Msg('Advisor route', 'Route du Conseiller'); // [FR self-authored]
  static const routesNote = Msg(
    // [FR self-authored]
    'Every Advisor turn resolves this route. Point it at a provider and model name — changes take effect on the next message.',
    'Chaque tour du Conseiller résout cette route. Dirigez-la vers un fournisseur et un nom de modèle — le changement s’applique au prochain message.',
  );
  static const routesMissing = Msg(
    // [FR self-authored]
    'No route exists yet — routes are seeded server-side.',
    'Aucune route n’existe encore — les routes sont créées côté serveur.',
  );
  static const current = Msg('Currently', 'Actuellement'); // [FR self-authored]
  static const provider = Msg('Provider', 'Fournisseur'); // [FR self-authored]
  static const model = Msg('Model name', 'Nom du modèle'); // [FR self-authored]
  static const modelPlaceholder = Msg(
    'e.g. llama3.2-vision',
    'p. ex. llama3.2-vision',
  ); // [FR self-authored]
  static const apply = Msg('Point route here', 'Diriger la route ici'); // [FR self-authored]
  static const saved = Msg('Route updated.', 'Route mise à jour.'); // [FR self-authored]

  // Refusals, by the core's codes.
  static const badAddress = Msg(
    // [FR self-authored]
    'Use an https address Dutiva’s servers can reach.',
    'Utilisez une adresse https que les serveurs de Dutiva peuvent joindre.',
  );
  static const badSecret = Msg(
    // [FR self-authored]
    'A secret’s name is capitals, digits and underscores, like LOCAL_LLM_API_KEY. Never the key itself.',
    'Le nom d’un secret est fait de majuscules, de chiffres et de traits de soulignement, comme LOCAL_LLM_API_KEY. Jamais la clé elle-même.',
  );
  static const blankName = Msg('A name is required.', 'Un nom est requis.'); // [FR self-authored]
  static const blankModel = Msg(
    'A model name is required.',
    'Un nom de modèle est requis.',
  ); // [FR self-authored]
  static const failed = Msg(
    // [FR self-authored]
    'That could not be changed. Check the connection and try again.',
    'Impossible de le changer. Vérifiez la connexion et réessayez.',
  );
}
