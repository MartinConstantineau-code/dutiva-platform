import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Whether this browser has its own barcode detector. mobile_scanner's
/// script fallback is deliberately not offered: a vault does not load
/// third-party scanning code into the app's origin.
bool nativeBarcodeDetectorAvailable() => globalContext.hasProperty('BarcodeDetector'.toJS).toDart;
