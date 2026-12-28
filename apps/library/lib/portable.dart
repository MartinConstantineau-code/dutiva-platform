// Portable endpoint pairing setup carried across the first vault open. The
// endpoint is not secret and is kept in plain device preferences; the pairing
// secret lives only in memory until the core adopts or refuses it.

import 'package:flutter/foundation.dart';

/// Writes or removes the configured portable endpoint in plain preferences.
typedef PortableEndpointWriter = Future<void> Function(String? endpoint);

/// Validates and canonicalizes an endpoint through the core.
typedef PortableEndpointValidator = Future<String> Function(String endpoint);

/// The first portable pairing attempt's process-local state.
class PortablePairing extends ChangeNotifier {
  PortablePairing({String? endpoint, required this._writeEndpoint, required this._validateEndpoint})
    : _endpoint = endpoint?.trim() ?? '';

  final PortableEndpointWriter _writeEndpoint;
  final PortableEndpointValidator _validateEndpoint;
  String _endpoint;
  String? _pairingSecret;
  String? _deviceLabel;
  Object? _lastError;

  /// The canonical endpoint base this boot uses, or empty when portable sync
  /// is not configured.
  String get endpoint => _endpoint;

  /// Whether first-run setup carried enough input for the boot-time attempt.
  bool get hasSetup => _pairingSecret != null || _deviceLabel != null;

  /// The person-entered pairing secret, held only in process memory.
  String? get pairingSecret => _pairingSecret;

  /// The first label registration should retry exactly.
  String? get deviceLabel => _deviceLabel;

  /// The last setup refusal/failure, for the portable sync screen.
  Object? get lastError => _lastError;

  /// Validates and canonicalizes endpoint text through the core without
  /// changing this device yet.
  Future<String> validateEndpoint(String endpoint) => _validateEndpoint(endpoint);

  /// Records an already validated endpoint correction. The visible pairing
  /// input is kept on screen, but no longer locked to the abandoned attempt.
  Future<void> noteCorrectedEndpoint(String canonical) async {
    await _writeEndpoint(canonical);
    _endpoint = canonical;
    // The corrected endpoint must never inherit the abandoned exact claim.
    // Its text remains visible on screen, but is editable again as input.
    _pairingSecret = null;
    _lastError = null;
    notifyListeners();
  }

  /// Starts first-run pairing. The endpoint write happens before boot because
  /// the core's remote profile is chosen when the vault is opened.
  Future<void> begin(String endpoint, String pairingSecret, String deviceLabel) async {
    final canonical = await _validateEndpoint(endpoint);
    await _writeEndpoint(canonical);
    _endpoint = canonical;
    _pairingSecret = pairingSecret.trim();
    _deviceLabel = deviceLabel.trim();
    _lastError = null;
    notifyListeners();
  }

  /// Pairing succeeded; only registration still needs the exact first label.
  void notePaired() {
    _pairingSecret = null;
    _lastError = null;
    notifyListeners();
  }

  /// Pairing and registration both finished.
  void noteComplete() {
    _pairingSecret = null;
    _deviceLabel = null;
    _lastError = null;
    notifyListeners();
  }

  /// The boot-time or screen retry failed. Inputs stay only in memory so the
  /// same exact attempt can be retried without asking the person to paste it
  /// again in this process.
  void noteFailed(Object error) {
    _lastError = error;
    notifyListeners();
  }

  /// A manual screen attempt starts from the person's current input.
  void edit({String? pairingSecret, String? deviceLabel}) {
    if (pairingSecret != null) _pairingSecret = pairingSecret.trim();
    if (deviceLabel != null) _deviceLabel = deviceLabel.trim();
    _lastError = null;
    notifyListeners();
  }
}
