// The links a phone or tablet hands this app: Android App Links and iOS
// Universal Links for https://careers.dutiva.ca/app. A sign-in email's
// fragment carries the session or the refusal; a posting link carries the
// board place. The web build reads the same first link from its own
// address instead (sign_in_link_web.dart).

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// The links the system hands this app, the one it opened with first,
/// then any that arrive while it runs. Null where no system hands links
/// over (the browser reads its own address; the Linux build has none).
Stream<String>? deviceLinks() {
  if (kIsWeb) return null;
  if (defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    return null;
  }
  return () async* {
    final links = AppLinks();
    String? last;
    final initial = await links.getInitialLinkString();
    if (initial != null) {
      last = initial;
      yield initial;
    }
    // Android and iOS can hand the launch link to both getInitialLinkString
    // and the event stream. The same sign-in token cannot be consumed twice,
    // so a consecutive repeat is one delivery, not a new request.
    await for (final link in links.stringLinkStream) {
      if (link == last) continue;
      last = link;
      yield link;
    }
  }();
}

bool _careersApp(Uri? uri) =>
    uri != null &&
    uri.scheme == 'https' &&
    uri.host == 'careers.dutiva.ca' &&
    (uri.path == '/app' || uri.path.startsWith('/app/'));

/// Whether [url] is an emailed sign-in link: the web app's address with a
/// session or a refusal in its fragment.
bool isSignInLink(String url) {
  final uri = Uri.tryParse(url);
  if (!_careersApp(uri)) return false;
  final f = uri!.fragment;
  return f.contains('access_token=') || f.contains('error=');
}

/// Whether [url] is a Careers app address (a posting link or the app
/// itself). The sign-in test above is the narrower one.
bool isCareersLink(String url) => _careersApp(Uri.tryParse(url));
