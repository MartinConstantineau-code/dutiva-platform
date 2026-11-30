// The tab's title in a browser: the page's own, without touching the
// browser bar's colour (each app paints that itself).

import 'dart:js_interop';

@JS('document')
external _Document get _document;

extension type _Document(JSObject _) implements JSObject {
  external set title(JSString value);
}

void setPageTitle(String title) => _document.title = title.toJS;
