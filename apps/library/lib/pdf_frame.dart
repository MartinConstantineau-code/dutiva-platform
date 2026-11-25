// A PDF in the browser's own viewer, from a decrypted copy's `blob:`
// address. A device has no such viewer in this build: the item screen
// offers a copy to open elsewhere instead.

export 'pdf_frame_stub.dart' if (dart.library.js_interop) 'pdf_frame_web.dart';
