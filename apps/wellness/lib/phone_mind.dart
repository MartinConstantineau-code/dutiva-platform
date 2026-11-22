// Mira's mind on the member's phone (ADR-0015): the app's seam to
// `dutiva_mind` (faked in tests), and the two moments the app acts. At
// launch, when Mira thinks on the phone, its model server starts listening
// and the core's address follows its port. When the member chooses it,
// the server starts and the core keeps it as the member's own model
// (ADR-0012), so the core's prompt, crisis rule and history apply as for
// any model of the member's own.

import 'package:dutiva_bridge/dutiva_bridge.dart' show LocalModel;
import 'package:dutiva_mind/dutiva_mind.dart';

import 'core_port.dart';

/// What the app needs of the phone's model.
abstract interface class PhoneMindPort {
  Future<PhoneMindState> state();
  Future<PhoneMindState> download({bool wifiOnly = true});
  Future<PhoneMindState> remove();
  Future<PhoneMindServer?> start();
  Stream<PhoneMindState> get updates;
}

class _DevicePhoneMind implements PhoneMindPort {
  const _DevicePhoneMind();
  @override
  Future<PhoneMindState> state() => PhoneMind.instance.state();
  @override
  Future<PhoneMindState> download({bool wifiOnly = true}) =>
      PhoneMind.instance.download(wifiOnly: wifiOnly);
  @override
  Future<PhoneMindState> remove() => PhoneMind.instance.remove();
  @override
  Future<PhoneMindServer?> start() => PhoneMind.instance.start();
  @override
  Stream<PhoneMindState> get updates => PhoneMind.instance.updates;
}

/// The device's own [PhoneMindPort], to put back after a test.
abstract final class PhoneMindDefault {
  static const PhoneMindPort device = _DevicePhoneMind();
}

/// The phone's model (replaced in tests).
PhoneMindPort phoneMind = PhoneMindDefault.device;

/// The member's own model is this phone's.
bool isPhoneModel(LocalModel? m) =>
    m != null && m.model == PhoneMind.model && m.url.startsWith('http://127.0.0.1:');

/// At launch: when Mira thinks on the phone, its server listens, and the
/// core's address follows the port it got.
Future<void> startPhoneMind(CorePort core) async {
  try {
    final kept = await core.localModel();
    if (!isPhoneModel(kept)) return;
    final s = await phoneMind.start();
    if (s != null && s.url != kept!.url) await core.setLocalModel(s.url, s.model, token: s.token);
  } on Object {
    // Mira's turn says so if the phone's model can't answer.
  }
}

/// The member chose the phone's model: it listens, the core keeps it as
/// the member's own model, and Mira thinks there. False when it can't
/// start (not downloaded, or the phone refused).
Future<bool> usePhoneMind(CorePort core) async {
  final s = await phoneMind.start();
  if (s == null) return false;
  await core.setLocalModel(s.url, s.model, token: s.token);
  await core.setMiraBrain('local');
  return true;
}
