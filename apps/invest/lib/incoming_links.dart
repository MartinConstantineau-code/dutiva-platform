// The sign-in email's link on a phone or tablet: Android App Links and iOS
// Universal Links open this app for https://invest.dutiva.ca/app, and the
// link's fragment carries the session (or the auth server's word that the
// link was refused). The web build reads the same link from its address
// instead (sign_in_link_web.dart).

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// The links the system hands this app, the one it opened with first,
/// then any that arrive while it runs. Null where no system hands links
/// over (the browser reads its own address; the Linux build has none).
Stream<String>? deviceLinks() => switch (defaultTargetPlatform) {
  _ when kIsWeb => null,
  TargetPlatform.android || TargetPlatform.iOS => AppLinks().stringLinkStream,
  _ => null,
};

/// Whether [url] is an emailed sign-in link: the web app's address with a
/// session or a refusal in its fragment. Any other address that opens the
/// app (the web app itself, opened from a bookmark) is not handed on.
bool isSignInLink(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host != 'invest.dutiva.ca') return false;
  if (uri.path != '/app' && !uri.path.startsWith('/app/')) return false;
  final f = uri.fragment;
  return f.contains('access_token=') || f.contains('error_code=');
}
