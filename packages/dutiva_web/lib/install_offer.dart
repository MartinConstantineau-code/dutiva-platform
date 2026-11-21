// Installing the web app from inside it (ADR-0008; AGENTS.md, self-serve).
// On a device there is nothing to install: the stub says so.
export 'src/install_offer_stub.dart' if (dart.library.js_interop) 'src/install_offer_web.dart';
