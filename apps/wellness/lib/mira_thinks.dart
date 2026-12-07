// Where Mira thinks (ADR-0012, ADR-0018): the shared screen
// (`dutiva_device_ai`'s WhereItThinks) in Wellness's words, over the
// vault's core. Dutiva's cloud, a model on this device (the platform's
// own, or Gemma downloaded on the member's say), or the member's own model
// (on their computer or home network, or a provider with their own key).
// The choice is this device's; a key stays in the vault and is never shown
// again; those conversations stay on this device.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'failures.dart';
import 'mira_data_screen.dart' show askForgetModel;
import 'vault.dart';

/// Mira's words for the shared screen.
const miraThinksWords = ThinksWords(
  title: WellnessMind.thinksTitle,
  intro: WellnessThinks.intro,
  dutiva: WellnessMind.cloudTitle,
  dutivaHint: WellnessMind.cloudLine,
  device: WellnessThinks.device,
  deviceHint: WellnessThinks.deviceHint,
  deviceNone: WellnessThinks.deviceNone,
  own: WellnessThinks.own,
  ownHint: WellnessThinks.ownHint,
  keptHere: WellnessThinks.keptHere,
  deviceTitle: WellnessThinks.deviceTitle,
  builtInReady: WellnessThinks.builtInReady,
  builtInGetting: WellnessThinks.builtInGetting,
  builtInGet: WellnessThinks.builtInGet,
  gemmaIntro: WellnessThinks.gemmaIntro,
  gemmaGet: WellnessThinks.gemmaGet,
  gemmaWifiOnly: WellnessPhoneMind.wifiOnly,
  gemmaDownloading: WellnessThinks.gemmaDownloading,
  gemmaWaiting: WellnessPhoneMind.waiting,
  gemmaChecking: WellnessPhoneMind.checking,
  gemmaStop: WellnessThinks.gemmaStop,
  gemmaReady: WellnessThinks.gemmaReady,
  gemmaRemove: WellnessThinks.gemmaRemove,
  gemmaRemoveAsk: WellnessThinks.gemmaRemoveAsk,
  gemmaFailed: WellnessPhoneMind.failed,
  gemmaNeedsAccess: WellnessThinks.gemmaNeedsAccess,
  gemmaNoMemory: WellnessThinks.gemmaNoMemory,
  gemmaNoRoom: WellnessThinks.gemmaNoRoom,
  gemmaToken: WellnessThinks.gemmaToken,
  gemmaTokenHint: WellnessThinks.gemmaTokenHint,
  shareModels: WellnessThinks.shareModels,
  shareModelsHint: WellnessThinks.shareModelsHint,
  gemmaShared: WellnessThinks.gemmaShared,
  gemmaKept: WellnessThinks.gemmaKept,
  ownTitle: WellnessThinks.own,
  ownIntro: WellnessThinks.ownIntro,
  ownFind: WellnessMind.find,
  ownFinding: WellnessMind.finding,
  ownFound: WellnessThinks.found,
  ownNoneFound: WellnessThinks.noneFound,
  advanced: WellnessMind.advanced,
  ownAddress: WellnessMind.address,
  ownAddressHint: WellnessThinks.addressHint,
  ownKey: WellnessThinks.key,
  ownKeyKept: WellnessThinks.keyKept,
  ownModel: WellnessMind.modelName,
  ownLocalNote: WellnessThinks.localNote,
  ownCloudNote: WellnessThinks.cloudNote,
  ownSave: WellnessMind.useModel,
  ownSaved: WellnessThinks.saved,
  ownForget: WellnessMind.forget,
  cancel: WellnessCommon.cancel,
  gigabytes: WellnessPhoneMind.gigabytes,
);

/// The words for a refusal on this screen.
Msg miraThinksError(Object e) => switch (e) {
  Failure(kind: FailureKind.rejected, code: 'not_private') => WellnessThinks.errNotPrivate,
  Failure(kind: FailureKind.rejected, code: 'bad_address') => WellnessMind.errBadAddress,
  Failure(kind: FailureKind.rejected, code: 'needs_key') => WellnessThinks.errNeedsKey,
  Failure(kind: FailureKind.offline) => WellnessMind.errOffline,
  Failure(kind: FailureKind.invalidMessage) => WellnessMind.errModelName,
  final Failure f => failureMessage(f),
  _ => WellnessThinks.errDevice,
};

/// The vault's core, as the shared screen asks it.
class VaultThinks implements ThinksPort {
  VaultThinks(this.vault);
  final Vault vault;

  @override
  Future<({String brain, ThinksOwn? own})> read() async {
    final core = vault.core;
    final own = await core.ownModel();
    return (
      brain: await core.assistantBrain(),
      own: own == null ? null : ThinksOwn(url: own.url, model: own.model, hasKey: own.hasKey),
    );
  }

  @override
  Future<void> choose(String brain) => vault.core.setAssistantBrain(brain);
  @override
  Future<List<String>> probe(String url, String? key) => vault.core.ownModelProbe(url, key: key);
  @override
  Future<void> saveOwn(String url, String model, String? key) async {
    await vault.core.setOwnModel(url, model, key: key);
    await vault.core.setAssistantBrain('own');
  }

  @override
  Future<void> forgetOwn({bool forgetTalks = false}) =>
      vault.core.clearOwnModel(forgetTalks: forgetTalks);
  @override
  List<String> get suggestions => vault.core.ownModelSuggestions();
  @override
  bool isCloud(String url) => vault.core.ownModelIsCloud(url);
  @override
  DeviceAi get device => vault.device;

  @override
  bool embeddingsReady() => memoryEmbeddingModelReady();

  @override
  Future<void> installEmbeddings(EmbeddingModelBytes bytes) => installMemoryEmbeddingModel(
    tokenizerBytes: bytes.tokenizer,
    modelBytes: bytes.weights,
    configBytes: bytes.config,
  );
}

/// Where Mira thinks, from "Mira & your data".
class MiraThinksScreen extends StatelessWidget {
  const MiraThinksScreen({super.key, required this.vault, this.onChanged});
  final Vault vault;

  /// After the mind changed: the conversations shown are the new mind's.
  final Future<void> Function()? onChanged;

  @override
  Widget build(BuildContext context) => WhereItThinks(
    port: VaultThinks(vault),
    words: miraThinksWords,
    errorWords: miraThinksError,
    onChanged: onChanged,
    askForget: askForgetModel,
    cloudOn: vault.core.cloudAiOn,
  );
}
