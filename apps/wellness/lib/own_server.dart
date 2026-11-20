// A server of the member's own (ADR-0012, decision 4): a Supabase project
// they run with Wellness's schema. The app opens its core against it
// instead of Dutiva's, with a vault of its own, so the two never mix. The
// rules here are the app's (where the vault lives, what a connect link
// says); signing in and syncing are the core's, as for Dutiva's server.

/// The member's own server, as kept in the platform's preferences: its
/// `https` address and its public (anon) key. Neither is a secret: the
/// key is the one any page of that server hands out.
class OwnServer {
  const OwnServer({required this.url, required this.key});

  /// The server's address, `https` only, without a trailing `/`.
  final String url;

  /// The server's public key.
  final String key;

  /// The host, as the member reads it (`db.example.ca`).
  String get host => Uri.parse(url).host;

  @override
  bool operator ==(Object other) => other is OwnServer && other.url == url && other.key == key;

  @override
  int get hashCode => Object.hash(url, key);
}

/// [raw] as a server address the app will open, or null when it isn't one:
/// `https` only (a member's own server is reached over the internet, so
/// never in the clear), a host, no user or password in it, no query. A
/// trailing `/` is dropped.
String? ownServerAddress(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme.toLowerCase() != 'https') return null;
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) return null;
  var url = '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}';
  if (uri.hasPort) url += ':${uri.port}';
  final path = uri.path.replaceAll(RegExp(r'/+$'), '');
  return '$url$path';
}

/// A connect link (`https://…/app/?server=<url>&key=<anon key>`, the form a
/// server's setup hands out, ADR-0012) as the server it names, or null
/// when it names none the app would use: the server must be `https` and
/// the key not empty. Only the two parameters are read; the page the link
/// points at doesn't matter.
OwnServer? parseConnectLink(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null) return null;
  return connectQuery(uri.queryParameters);
}

/// The server named by an address's query (`server`, `key`), or null.
OwnServer? connectQuery(Map<String, String> query) {
  final server = query['server'];
  final key = query['key']?.trim() ?? '';
  if (server == null || key.isEmpty || key.contains(RegExp(r'\s'))) return null;
  final url = ownServerAddress(server);
  return url == null ? null : OwnServer(url: url, key: key);
}

/// Where the core opens: the member's own server when one is kept,
/// otherwise the build's (`SUPABASE_URL`, `SUPABASE_ANON_KEY`).
({String url, String key, OwnServer? own}) serverFor({
  String? savedUrl,
  String? savedKey,
  required String defaultUrl,
  required String defaultKey,
}) {
  final url = savedUrl == null ? null : ownServerAddress(savedUrl);
  final key = savedKey?.trim() ?? '';
  if (url == null || key.isEmpty) return (url: defaultUrl, key: defaultKey, own: null);
  return (url: url, key: key, own: OwnServer(url: url, key: key));
}

/// A short, stable name for a server: eight hex digits of its address
/// (FNV-1a). It names a vault, so the same server always finds its own.
String serverTag(String url) {
  var h = 0x811c9dc5;
  for (final unit in url.codeUnits) {
    h ^= unit;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// The vault's file on a device: `wellness.db` for Dutiva's server, and
/// one per server of the member's own (`wellness-<host>-<tag>.db`), so
/// switching servers never mixes their records.
String vaultFileName(OwnServer? own) {
  if (own == null) return 'wellness.db';
  final host = own.host.replaceAll(RegExp('[^a-z0-9.-]'), '_');
  return 'wellness-$host-${serverTag(own.url)}.db';
}

/// The browser's vault name (`dutivaVault(name)`, web/vault_store.js):
/// `wellness` for Dutiva's server, `wellness-<tag>` for one of the
/// member's own.
String webVaultName(OwnServer? own) => own == null ? 'wellness' : 'wellness-${serverTag(own.url)}';
