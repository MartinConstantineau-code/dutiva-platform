part of '../../sentinel.dart';

/// Estate: the register, proving ownership, probe policies, checks, the
/// watch list and imports.
abstract final class SentinelEstate {
  static const intro = Msg(
    // [FR self-authored]
    'What your organization owns. Verify that it owns a domain or a server before anything active touches it.',
    'Ce que possède votre organisation. Vérifiez qu’elle possède un domaine ou un serveur avant que quoi que ce soit d’actif n’y touche.',
  );
  static const empty = Msg(
    // [FR self-authored]
    'Nothing registered yet. Add a domain, a server or a service your organization owns.',
    'Rien d’inscrit encore. Ajoutez un domaine, un serveur ou un service que possède votre organisation.',
  );
  static const assets = Msg('Assets', 'Actifs'); // [FR self-authored]
  static const addAsset = Msg('Add an asset', 'Ajouter un actif'); // [FR self-authored]
  static const asset = Msg('Asset', 'Actif'); // [FR self-authored]
  static const kind = Msg('Kind', 'Type'); // [FR self-authored]
  static const kinds = {
    'domain': Msg('Domain', 'Domaine'), // [FR self-authored]
    'host': Msg('Server', 'Serveur'), // [FR self-authored]
    'service': Msg('Web service', 'Service Web'), // [FR self-authored]
    'repo': Msg('Code repository', 'Dépôt de code'), // [FR self-authored]
    'cloud_project': Msg('Cloud project', 'Projet infonuagique'), // [FR self-authored]
    'deploy': Msg('Deployment', 'Déploiement'), // [FR self-authored]
    'device': Msg('Device', 'Appareil'), // [FR self-authored]
    'account': Msg('Account', 'Compte'), // [FR self-authored]
  };
  static const identifier = Msg('Address or name', 'Adresse ou nom'); // [FR self-authored]
  static const identifierHelp = {
    'domain': Msg('Like maple.ca', 'Comme maple.ca'), // [FR self-authored]
    'host': Msg('A name or an IP address', 'Un nom ou une adresse IP'), // [FR self-authored]
    'service': Msg('Like https://app.maple.ca', 'Comme https://app.maple.ca'), // [FR self-authored]
    'repo': Msg('Like gitlab.com/maple/site', 'Comme gitlab.com/maple/site'), // [FR self-authored]
    'cloud_project': Msg('Its name', 'Son nom'), // [FR self-authored]
    'deploy': Msg(
      'Like https://maple.vercel.app',
      'Comme https://maple.vercel.app',
    ), // [FR self-authored]
    'device': Msg('Its name', 'Son nom'), // [FR self-authored]
    'account': Msg(
      'Like Google Workspace admin',
      'Comme administrateur Google Workspace',
    ), // [FR self-authored]
  };
  static const criticality = Msg('How much it matters', 'Son importance'); // [FR self-authored]
  static const criticalities = {
    'standard': Msg('Standard', 'Normale'), // [FR self-authored]
    'high': Msg('High', 'Élevée'), // [FR self-authored]
    'crown_jewel': Msg('Crown jewel', 'Essentielle'), // [FR self-authored]
  };
  static const tags = Msg(
    'Tags, separated by commas',
    'Étiquettes, séparées par des virgules',
  ); // [FR self-authored]
  static const note = Msg('Note', 'Note'); // [FR self-authored]
  static const stack = Msg('Declared software', 'Logiciels déclarés'); // [FR self-authored]
  static const stackIntro = Msg(
    // [FR self-authored]
    'One per line: ecosystem, name, version. Like npm next 15.0.0. Sentinel matches advisories against these.',
    'Un par ligne : écosystème, nom, version. Comme npm next 15.0.0. Sentinel compare les avis à cette liste.',
  );
  static const archived = Msg('Archived', 'Archivé'); // [FR self-authored]
  static const archive = Msg('Archive', 'Archiver'); // [FR self-authored]
  static const unarchive = Msg('Bring back', 'Rétablir'); // [FR self-authored]
  static const showArchived = Msg('Show archived', 'Montrer les archivés'); // [FR self-authored]

  // Verification.
  static const verification = {
    'unverified': Msg('Not verified', 'Non vérifié'), // [FR self-authored]
    'pending': Msg('Verification started', 'Vérification commencée'), // [FR self-authored]
    'verified': Msg('Verified', 'Vérifié'), // [FR self-authored]
  };
  static const internal = Msg(
    'Internal: never probed',
    'Interne : jamais sondé',
  ); // [FR self-authored]
  static const prove = Msg('Verify ownership', 'Vérifier la propriété'); // [FR self-authored]
  static const proveDns = Msg(
    // [FR self-authored]
    'Add this TXT record to the domain’s DNS, then check. It can take a few minutes to appear.',
    'Ajoutez cet enregistrement TXT au DNS du domaine, puis vérifiez. Il peut prendre quelques minutes à paraître.',
  );
  static const proveFile = Msg(
    // [FR self-authored]
    'Serve this token as a plain text file at this path, then check. For a server, each of its addresses is verified this way.',
    'Servez ce jeton dans un fichier texte à ce chemin, puis vérifiez. Pour un serveur, chacune de ses adresses est vérifiée ainsi.',
  );
  static const recordName = Msg('Name', 'Nom'); // [FR self-authored]
  static const recordValue = Msg('Value', 'Valeur'); // [FR self-authored]
  static const filePath = Msg('Path', 'Chemin'); // [FR self-authored]
  static const token = Msg('Token', 'Jeton'); // [FR self-authored]
  static const expires = Msg('Good until {when}', 'Valide jusqu’au {when}'); // [FR self-authored]
  static const checkNow = Msg('Check now', 'Vérifier maintenant'); // [FR self-authored]
  static const proven = Msg('Verified. Thank you.', 'Vérifié. Merci.'); // [FR self-authored]
  static const results = {
    'not_found': Msg(
      'Not found yet. Records can take a while to appear.',
      'Pas encore trouvé. Les enregistrements peuvent prendre un moment à paraître.',
    ), // [FR self-authored]
    'mismatch': Msg(
      'Found, but the token doesn’t match.',
      'Trouvé, mais le jeton ne correspond pas.',
    ), // [FR self-authored]
    'unreachable': Msg(
      'Couldn’t reach it from the internet.',
      'Impossible de le joindre depuis Internet.',
    ), // [FR self-authored]
    'expired': Msg(
      'This verification lapsed. Start again.',
      'Cette vérification est échue. Recommencez.',
    ), // [FR self-authored]
  };
  static const proofs = Msg('Verified addresses', 'Adresses vérifiées'); // [FR self-authored]
  static const proofUntil = Msg(
    '{address}, until {when}',
    '{address}, jusqu’au {when}',
  ); // [FR self-authored]

  // The probe policy.
  static const policy = Msg('Probe policy', 'Politique de sondage'); // [FR self-authored]
  static const policyIntro = Msg(
    // [FR self-authored]
    'Probes only read: they change nothing. They run on a verified asset, never beyond your organization’s limit, and every attempt is logged.',
    'Les sondes ne font que lire : elles ne changent rien. Elles s’exécutent sur un actif vérifié, jamais au-delà de la limite de votre organisation, et chaque tentative est consignée.',
  );
  static const ports = Msg(
    'Ports a port check may try',
    'Ports qu’une vérification peut essayer',
  ); // [FR self-authored]
  static const portsHelp = Msg(
    'Numbers, separated by commas. At most 64.',
    'Des nombres, séparés par des virgules. 64 au plus.',
  ); // [FR self-authored]
  static const markInternal = Msg(
    'Not reachable from the internet',
    'Pas joignable depuis Internet',
  ); // [FR self-authored]
  static const probeLog = Msg('Probe log', 'Journal des sondes'); // [FR self-authored]
  static const probeNone = Msg(
    'No probe has run on it.',
    'Aucune sonde n’a été exécutée.',
  ); // [FR self-authored]
  static const probeStatus = {
    'ok': Msg('Ran', 'Exécutée'), // [FR self-authored]
    'partial': Msg('Ran in part', 'Exécutée en partie'), // [FR self-authored]
    'failed': Msg('Failed', 'Échec'), // [FR self-authored]
    'refused': Msg('Refused', 'Refusée'), // [FR self-authored]
  };
  static const gate = {
    'internal': Msg(
      'Internal assets are never probed.',
      'Les actifs internes ne sont jamais sondés.',
    ), // [FR self-authored]
    'not_verified': Msg(
      'Verify ownership first.',
      'Vérifiez d’abord la propriété.',
    ), // [FR self-authored]
    'over_policy': Msg(
      'Beyond this asset’s or the organization’s limit.',
      'Au-delà de la limite de cet actif ou de l’organisation.',
    ), // [FR self-authored]
    'no_ports': Msg(
      'No ports declared to try.',
      'Aucun port déclaré à essayer.',
    ), // [FR self-authored]
    'no_proof': Msg(
      'Verify its addresses first (a file check from each).',
      'Vérifiez d’abord ses adresses (un fichier servi par chacune).',
    ), // [FR self-authored]
    'private_address': Msg(
      'It points at a private address, which is never contacted.',
      'Il pointe vers une adresse privée, jamais contactée.',
    ), // [FR self-authored]
    'rate_limited': Msg(
      'Checked less than an hour ago. Try again later.',
      'Vérifié il y a moins d’une heure. Réessayez plus tard.',
    ), // [FR self-authored]
    'daily_ceiling': Msg(
      'The organization reached today’s limit.',
      'L’organisation a atteint la limite du jour.',
    ), // [FR self-authored]
  };

  // Managed enrollment authority (ADR-0037): database state, never device proof.
  static const managedProtection = Msg(
    'Managed protection',
    'Protection gérée',
  ); // [FR self-authored]
  static const managedIntro = Msg(
    // [FR self-authored]
    'Enrollment is the organization’s authority record for a server or device. Actions here change only that record: they install nothing and change nothing on the server or device.',
    'L’inscription est le registre d’autorisation de l’organisation pour un serveur ou un appareil. Les actions ici ne changent que ce registre : elles n’installent rien et ne changent rien sur le serveur ou l’appareil.',
  );
  static const managedEnrollment = Msg('Enrollment', 'Inscription'); // [FR self-authored]
  static const managedInvitation = Msg('Invitation', 'Invitation'); // [FR self-authored]
  static const managedInvitationSecret = Msg(
    'Invitation secret',
    'Secret d’invitation',
  ); // [FR self-authored]
  static const managedEnrollmentStates = {
    'none': Msg('No enrollment', 'Aucune inscription'), // [FR self-authored]
    'active': Msg('Enrollment active', 'Inscription active'), // [FR self-authored]
    'expired': Msg('Enrollment expired', 'Inscription échue'), // [FR self-authored]
    'revoked': Msg('Enrollment revoked', 'Inscription révoquée'), // [FR self-authored]
  };
  static const managedInvitationStates = {
    'none': Msg('No invitation', 'Aucune invitation'), // [FR self-authored]
    'outstanding': Msg('Invitation waiting', 'Invitation en attente'), // [FR self-authored]
    'expired': Msg('Invitation expired', 'Invitation échue'), // [FR self-authored]
    'withdrawn': Msg('Invitation cancelled', 'Invitation annulée'), // [FR self-authored]
    'consumed': Msg('Invitation used', 'Invitation utilisée'), // [FR self-authored]
  };
  static const managedStart = Msg(
    'Start enrollment',
    'Commencer l’inscription',
  ); // [FR self-authored]
  static const managedStartBody = Msg(
    // [FR self-authored]
    'Start enrollment for this asset? The new invitation is a one-use authority secret with a short expiry. This changes only Sentinel’s authority record.',
    'Commencer l’inscription de cet actif? La nouvelle invitation est un secret d’autorisation à usage unique qui expire rapidement. Cela ne change que le registre d’autorisation de Sentinel.',
  );
  static const managedCancel = Msg(
    'Cancel invitation',
    'Annuler l’invitation',
  ); // [FR self-authored]
  static const managedCancelBody = Msg(
    // [FR self-authored]
    'Cancel this invitation? Sentinel’s authority record will refuse it. This changes only that record.',
    'Annuler cette invitation? Le registre d’autorisation de Sentinel la refusera. Cela ne change que ce registre.',
  );
  static const managedRevoke = Msg(
    'Revoke enrollment',
    'Révoquer l’inscription',
  ); // [FR self-authored]
  static const managedRevokeBody = Msg(
    // [FR self-authored]
    'Revoke this enrollment? Sentinel’s authority record will refuse its future use and withdraw waiting invitations. This does not uninstall anything or undo anything already done.',
    'Révoquer cette inscription? Le registre d’autorisation de Sentinel refusera son utilisation future et retirera les invitations en attente. Cela ne désinstalle rien et n’annule rien de ce qui a déjà été fait.',
  );
  static const managedOffboard = Msg(
    'Offboard asset',
    'Retirer l’actif de la gestion',
  ); // [FR self-authored]
  static const managedOffboardBody = Msg(
    // [FR self-authored]
    'Offboard this asset? Sentinel’s authority record will archive it terminally, withdraw waiting invitations, and revoke enrollments. The record cannot be reopened. This does not uninstall anything, recover the asset, or change the network or device.',
    'Retirer cet actif de la gestion? Le registre d’autorisation de Sentinel l’archivera définitivement, retirera les invitations en attente et révoquera les inscriptions. Le registre ne peut pas être rouvert. Cela ne désinstalle rien, ne restaure pas l’actif et ne change ni le réseau ni l’appareil.',
  );
  static const managedOffboarded = Msg(
    // [FR self-authored]
    'This asset is offboarded. Its authority record is terminal and cannot be reopened. Nothing was uninstalled.',
    'Cet actif est retiré de la gestion. Son registre d’autorisation est définitif et ne peut pas être rouvert. Rien n’a été désinstallé.',
  );
  static const managedTokenOnce = Msg(
    // [FR self-authored]
    'Copy this invitation secret now for a device enrollment client. It is shown once and is never saved by this app.',
    'Copiez maintenant ce secret d’invitation pour un client d’inscription d’appareil. Il est montré une fois et n’est jamais enregistré par cette application.',
  );
  static const managedTokenExpires = Msg(
    'It expires {when}.',
    'Il expire {when}.',
  ); // [FR self-authored]
  static const managedCheckAgain = Msg('Check again', 'Vérifier de nouveau'); // [FR self-authored]
  static const managedNotEnrollable = Msg(
    // [FR self-authored]
    'This asset cannot enroll now. The organization must not be pending deletion, and the asset must be an unarchived server or device.',
    'Cet actif ne peut pas s’inscrire maintenant. L’organisation ne doit pas être en attente de suppression, et l’actif doit être un serveur ou un appareil non archivé.',
  );

  // Managed-plan review evidence (ADR-0037): exact database facts, never execution proof.
  static const managedPlanReview = Msg('Plan review', 'Examen des plans'); // [FR self-authored]
  static const managedPlanReviewIntro = Msg(
    // [FR self-authored]
    'These exact database records are what an approval binds. They are not command admission, network delivery, device execution or rollback proof.',
    'Ces registres exacts de la base sont ce qu’une approbation lie. Ils ne sont ni une admission de commande, ni une livraison réseau, ni une exécution sur l’appareil, ni une preuve de restauration.',
  );
  static const managedPlanNone = Msg(
    'No managed plan is recorded for this asset.',
    'Aucun plan géré n’est enregistré pour cet actif.',
  ); // [FR self-authored]
  static const managedPlanStates = {
    'pending': Msg('Waiting for approval', 'En attente d’approbation'), // [FR self-authored]
    'approved': Msg('Approved', 'Approuvé'), // [FR self-authored]
    'withdrawn': Msg('Approval withdrawn', 'Approbation retirée'), // [FR self-authored]
  };
  static const managedPlanFirewallOperation = Msg(
    // [FR self-authored]
    'Operation: drop loopback service traffic on TCP port {service}; preserve management TCP port {management}.',
    'Opération : bloquer le service sur boucle locale au port TCP {service}; conserver le port TCP de gestion {management}.',
  );
  static const managedPlanFirewallRollbackOperation = Msg(
    // [FR self-authored]
    'Operation: remove the exact loopback service traffic drop on TCP port {service}; preserve management TCP port {management}.',
    'Opération : retirer le blocage exact du service sur boucle locale au port TCP {service}; conserver le port TCP de gestion {management}.',
  );
  static const managedPlanPolicy = Msg(
    'Policy {capability}, version {version}',
    'Politique {capability}, version {version}',
  ); // [FR self-authored]
  static const managedPlanParameterFormat = Msg(
    'Parameter format',
    'Format des paramètres',
  ); // [FR self-authored]
  static const managedPlanId = Msg('Plan identifier', 'Identifiant du plan'); // [FR self-authored]
  static const managedPlanCreated = Msg(
    'Plan recorded {when}.',
    'Plan enregistré {when}.',
  ); // [FR self-authored]
  static const managedPlanEnrollmentExpires = Msg(
    'Enrollment expires {when}.',
    'L’inscription expire {when}.',
  ); // [FR self-authored]
  static const managedPlanGrantExpires = Msg(
    'Grant expires {when}.',
    'L’autorisation expire {when}.',
  ); // [FR self-authored]
  static const managedPlanExpires = Msg(
    'Plan expires {when}.',
    'Le plan expire {when}.',
  ); // [FR self-authored]
  static const managedPlanApprovalExpires = Msg(
    'Approval expires {when}.',
    'L’approbation expire {when}.',
  ); // [FR self-authored]
  static const managedPlanWithdrawnAt = Msg(
    'Approval withdrawn {when}.',
    'Approbation retirée {when}.',
  ); // [FR self-authored]
  static const managedPlanReservedAt = Msg(
    'Reserved for review {when}.',
    'Réservé pour examen {when}.',
  ); // [FR self-authored]
  static const managedPlanEnrollmentRevoked = Msg(
    'Enrollment revoked {when}.',
    'Inscription révoquée {when}.',
  ); // [FR self-authored]
  static const managedPlanGrantRevoked = Msg(
    'Grant revoked {when}.',
    'Autorisation révoquée {when}.',
  ); // [FR self-authored]
  static const managedPlanDigest = Msg(
    'Parameter digest',
    'Empreinte des paramètres',
  ); // [FR self-authored]
  static const managedPlanApprove = Msg(
    'Approve this exact plan',
    'Approuver ce plan exact',
  ); // [FR self-authored]
  static const managedPlanApproveBody = Msg(
    'This binds the shown plan identifier, parameter digest and expiry as approval evidence. It is not command admission, network delivery, device execution or rollback proof.',
    'Ceci lie l’identifiant du plan, l’empreinte des paramètres et l’expiration montrés comme preuve d’approbation. Ce n’est ni une admission de commande, ni une livraison réseau, ni une exécution sur l’appareil, ni une preuve de restauration.',
  ); // [FR self-authored]
  static const managedPlanWithdraw = Msg(
    'Withdraw approval',
    'Retirer l’approbation',
  ); // [FR self-authored]
  static const managedPlanWithdrawBody = Msg(
    'This withdraws the approval database authority for the shown plan. It does not prove that a command was recalled, reached a device, stopped execution or was rolled back.',
    'Ceci retire l’autorisation d’approbation en base pour le plan montré. Cela ne prouve ni le rappel d’une commande, ni son arrivée sur un appareil, ni l’arrêt d’une exécution, ni une restauration.',
  ); // [FR self-authored]
  static const managedPlanReserve = Msg(
    'Reserve for review',
    'Réserver pour examen',
  ); // [FR self-authored]
  static const managedPlanReserveBody = Msg(
    'This records one review reservation for the shown plan identifier and parameter digest. It is not command admission, network delivery, device execution or rollback proof.',
    'Ceci enregistre une réservation d’examen pour l’identifiant du plan et l’empreinte des paramètres montrés. Ce n’est ni une admission de commande, ni une livraison réseau, ni une exécution sur l’appareil, ni une preuve de restauration.',
  ); // [FR self-authored]
  static const managedPlanMore = Msg(
    'Show earlier plans',
    'Montrer les plans précédents',
  ); // [FR self-authored]

  // Checks.
  static const checks = Msg('Checks', 'Vérifications'); // [FR self-authored]
  static const checksEmpty = Msg(
    'No checks yet. A check watches assets on a schedule.',
    'Aucune vérification encore. Une vérification surveille des actifs selon un horaire.',
  ); // [FR self-authored]
  static const addCheck = Msg('Add a check', 'Ajouter une vérification'); // [FR self-authored]
  static const check = Msg('Check', 'Vérification'); // [FR self-authored]
  static const checkTitle = Msg('Name', 'Nom'); // [FR self-authored]
  static const checkKinds = {
    'dns_record': Msg('DNS records', 'Enregistrements DNS'), // [FR self-authored]
    'tls_cert': Msg('Certificate', 'Certificat'), // [FR self-authored]
    'http_surface': Msg('Web headers', 'En-têtes Web'), // [FR self-authored]
    'port_surface': Msg('Open ports', 'Ports ouverts'), // [FR self-authored]
    'vuln_match': Msg('Known vulnerabilities', 'Vulnérabilités connues'), // [FR self-authored]
    'hygiene': Msg('Device hygiene', 'Hygiène des appareils'), // [FR self-authored]
    'attestation_due': Msg('Attestations due', 'Attestations à renouveler'), // [FR self-authored]
  };
  static const enabled = Msg('On', 'Activée'); // [FR self-authored]
  static const off = Msg('Off', 'Désactivée'); // [FR self-authored]
  static const cadence = Msg('How often', 'Fréquence'); // [FR self-authored]
  static const cadences = {
    'daily': Msg('Every day', 'Chaque jour'), // [FR self-authored]
    'weekly': Msg('Every week', 'Chaque semaine'), // [FR self-authored]
    'manual': Msg('Only when asked', 'Sur demande seulement'), // [FR self-authored]
  };
  static const scope = Msg('Looks at', 'Examine'); // [FR self-authored]
  static const scopeKinds = Msg(
    'Every asset of these kinds',
    'Chaque actif de ces types',
  ); // [FR self-authored]
  static const scopeAssets = Msg('These assets', 'Ces actifs'); // [FR self-authored]
  static const targets = Msg('Assets covered: {n}', 'Actifs couverts : {n}'); // [FR self-authored]
  static const idle = Msg(
    'Covers no assets yet, so it doesn’t run.',
    'Ne couvre encore aucun actif, donc elle ne s’exécute pas.',
  ); // [FR self-authored]
  static const lastRun = Msg('Last ran {when}', 'Dernière exécution {when}'); // [FR self-authored]
  static const neverRun = Msg('Not run yet', 'Pas encore exécutée'); // [FR self-authored]
  static const probing = Msg(
    'This check contacts the asset. Only an owner or admin turns it on.',
    'Cette vérification contacte l’actif. Seul un propriétaire ou un administrateur l’active.',
  ); // [FR self-authored]
  static const assert_ = Msg('What must be true', 'Ce qui doit être vrai'); // [FR self-authored]
  static const asserts = {
    'spf_present': Msg('SPF is published', 'SPF est publié'), // [FR self-authored]
    'dmarc_present': Msg('DMARC is published', 'DMARC est publié'), // [FR self-authored]
    'dkim_present': Msg('DKIM is published', 'DKIM est publié'), // [FR self-authored]
    'dnssec': Msg('DNSSEC is on', 'DNSSEC est actif'), // [FR self-authored]
    'expected_mx': Msg(
      'Mail goes to the expected servers',
      'Le courriel va aux serveurs attendus',
    ), // [FR self-authored]
    'expected_ns': Msg(
      'The expected name servers answer',
      'Les serveurs de noms attendus répondent',
    ), // [FR self-authored]
    'no_dangling_cname': Msg(
      'No alias points at nothing',
      'Aucun alias ne pointe vers rien',
    ), // [FR self-authored]
    'mfa': Msg('Multi-factor sign-in', 'Connexion multifacteur'), // [FR self-authored]
    'patch_window': Msg(
      'Updates within a window',
      'Mises à jour dans un délai',
    ), // [FR self-authored]
    'disk_encrypted': Msg('Disk encrypted', 'Disque chiffré'), // [FR self-authored]
    'screen_lock': Msg('Screen locks', 'Écran verrouillé'), // [FR self-authored]
    'firewall': Msg('Firewall on', 'Pare-feu actif'), // [FR self-authored]
  };
  static const expected = Msg(
    'Expected servers, separated by commas',
    'Serveurs attendus, séparés par des virgules',
  ); // [FR self-authored]
  static const daysToExpiry = Msg(
    'Warn this many days before it expires',
    'Avertir ce nombre de jours avant l’échéance',
  ); // [FR self-authored]
  static const requireHeaders = Msg(
    'Headers that must be sent',
    'En-têtes qui doivent être envoyés',
  ); // [FR self-authored]
  static const httpsRedirect = Msg(
    'Plain HTTP must go to HTTPS',
    'Le HTTP simple doit mener au HTTPS',
  ); // [FR self-authored]
  static const noServerLeak = Msg(
    'The server mustn’t name its software',
    'Le serveur ne doit pas nommer son logiciel',
  ); // [FR self-authored]
  static const allowedPorts = Msg(
    'Ports meant to answer, separated by commas',
    'Ports censés répondre, séparés par des virgules',
  ); // [FR self-authored]
  static const minSeverity = Msg('Minimum severity', 'Gravité minimale'); // [FR self-authored]
  static const kevOnly = Msg(
    'Only those known to be exploited',
    'Seulement celles connues pour être exploitées',
  ); // [FR self-authored]
  static const claims = Msg(
    'Claims to keep current',
    'Déclarations à tenir à jour',
  ); // [FR self-authored]

  // The watch list.
  static const watchList = Msg('Watch list', 'Liste de veille'); // [FR self-authored]
  static const watchEmpty = Msg(
    'Nothing watched. Add a product or vendor you rely on, and matching advisories create findings.',
    'Rien de surveillé. Ajoutez un produit ou un fournisseur sur lequel vous comptez, et les avis correspondants créent des constats.',
  ); // [FR self-authored]
  static const addWatch = Msg('Watch something', 'Surveiller quelque chose'); // [FR self-authored]
  static const watchKinds = {
    'product': Msg('Product', 'Produit'), // [FR self-authored]
    'vendor': Msg('Vendor', 'Fournisseur'), // [FR self-authored]
    'keyword': Msg('Keyword', 'Mot-clé'), // [FR self-authored]
  };
  static const watchValue = Msg('What to watch', 'Quoi surveiller'); // [FR self-authored]

  // Imports.
  static const imports = Msg('Imported scans', 'Analyses importées'); // [FR self-authored]
  static const importScan = Msg('Import a scan', 'Importer une analyse'); // [FR self-authored]
  static const importIntro = Msg(
    // [FR self-authored]
    'An nmap XML report your organization ran itself. Its open ports become findings, without repeating what the checks already found.',
    'Un rapport nmap XML que votre organisation a produit elle-même. Ses ports ouverts deviennent des constats, sans répéter ce que les vérifications ont déjà trouvé.',
  );
  static const imported = Msg(
    '{hosts} hosts, {ports} open ports, {findings} findings.',
    '{hosts} hôtes, {ports} ports ouverts, {findings} constats.',
  ); // [FR self-authored]
  static const importFailed = Msg(
    'Not imported: {why}',
    'Non importé : {why}',
  ); // [FR self-authored]
}
