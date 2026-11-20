// The web app's address and page (ADR-0008, ADR-0012): a connect link
// arrives as the app's own address (`/app/?server=…&key=…`), is offered
// once and dropped from the bar; switching servers reloads the page so the
// core opens against the new one. A device has neither.
export 'page_address_stub.dart' if (dart.library.js_interop) 'page_address_web.dart';
