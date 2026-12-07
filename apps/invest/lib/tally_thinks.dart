// Where Tally thinks (ADR-0015, ADR-0018): the shared screen
// (`dutiva_device_ai`'s WhereItThinks) in Invest's words, over the book.
// Dutiva's servers, a model on this device, or the holder's own model (on
// their computer or network, or a provider with their own key). The
// choice is this device's; the key stays in the vault and is never shown
// again. With a device or own model, the conversations stay on this
// device.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'book.dart';
import 'failures.dart';
import 'strings.dart';

/// The words for a refusal on this screen.
Msg ownModelMessage(Object e) => switch (e) {
  Failure(kind: FailureKind.rejected, code: 'not_private') => S.errNotPrivate,
  Failure(kind: FailureKind.rejected, code: 'bad_address') => S.errBadAddress,
  Failure(kind: FailureKind.rejected, code: 'needs_key') => S.errNeedsKey,
  Failure(kind: FailureKind.offline) => S.errOwnUnreachable,
  final Failure f => failureMessage(f),
  _ => S.brainDeviceNone,
};

/// Tally's words for the shared screen.
const tallyThinksWords = ThinksWords(
  title: S.brainTitle,
  intro: S.brainIntro,
  dutiva: S.brainDutiva,
  dutivaHint: S.brainDutivaHint,
  device: S.brainDevice,
  deviceHint: S.brainDeviceHint,
  deviceNone: S.brainDeviceNone,
  own: S.brainOwn,
  ownHint: S.brainOwnHint,
  keptHere: S.brainLocalNote,
  deviceTitle: S.deviceSetupTitle,
  builtInReady: S.deviceBuiltInReady,
  builtInGetting: S.deviceBuiltInGetting,
  builtInGet: S.deviceBuiltInGet,
  gemmaIntro: S.deviceGemmaHint,
  gemmaGet: S.deviceGemmaGet,
  gemmaWifiOnly: S.deviceGemmaWifiOnly,
  gemmaDownloading: S.deviceGemmaDownloading,
  gemmaWaiting: S.deviceGemmaWaiting,
  gemmaChecking: S.deviceGemmaChecking,
  gemmaStop: S.deviceGemmaStop,
  gemmaReady: S.deviceGemmaReady,
  gemmaRemove: S.deviceGemmaRemove,
  gemmaRemoveAsk: S.deviceGemmaRemoveAsk,
  gemmaFailed: S.deviceGemmaFailed,
  gemmaNeedsAccess: S.deviceGemmaNeedsAccess,
  gemmaNoMemory: S.deviceGemmaNoMemory,
  gemmaNoRoom: S.deviceGemmaNoRoom,
  gemmaToken: S.deviceGemmaToken,
  gemmaTokenHint: S.deviceGemmaTokenHint,
  shareModels: S.deviceShareModels,
  shareModelsHint: S.deviceShareModelsHint,
  gemmaShared: S.deviceGemmaShared,
  gemmaKept: S.deviceGemmaKept,
  ownTitle: S.brainOwn,
  ownIntro: S.ownIntro,
  ownFind: S.ownFind,
  ownFinding: S.ownFinding,
  ownFound: S.ownFound,
  ownNoneFound: S.ownNoneFound,
  advanced: S.ownAdvanced,
  ownAddress: S.ownAddress,
  ownAddressHint: S.ownAddressHint,
  ownKey: S.ownKey,
  ownKeyKept: S.ownKeyKept,
  ownModel: S.ownModel,
  ownLocalNote: S.ownLocalNote,
  ownCloudNote: S.ownCloudNote,
  ownSave: S.ownSave,
  ownSaved: S.ownSaved,
  ownForget: S.ownForget,
  cancel: S.cancel,
  gigabytes: S.gigabytes,
);

/// The book, as the shared screen asks it.
class BookThinks implements ThinksPort {
  BookThinks(this.book);
  final Book book;

  @override
  Future<({String brain, ThinksOwn? own})> read() async {
    final own = book.tallyOwn;
    return (
      brain: book.tallyBrain,
      own: own == null ? null : ThinksOwn(url: own.url, model: own.model, hasKey: own.hasKey),
    );
  }

  @override
  Future<void> choose(String brain) => book.setTallyBrain(brain);
  @override
  Future<List<String>> probe(String url, String? key) => book.findOwnModels(url, key);
  @override
  Future<void> saveOwn(String url, String model, String? key) => book.useOwnModel(url, model, key);
  @override
  Future<void> forgetOwn({bool forgetTalks = false}) => book.forgetOwnModel();
  @override
  List<String> get suggestions => book.ownModelSuggestions();
  @override
  bool isCloud(String url) => book.ownModelIsCloud(url);
  @override
  DeviceAi get device => book.deviceAi;

  @override
  bool embeddingsReady() => memoryEmbeddingModelReady();

  @override
  Future<void> installEmbeddings(EmbeddingModelBytes bytes) => installMemoryEmbeddingModel(
    tokenizerBytes: bytes.tokenizer,
    modelBytes: bytes.weights,
    configBytes: bytes.config,
  );
}

/// Where Tally thinks, for the Tally tab's settings.
class TallyThinksScreen extends StatelessWidget {
  const TallyThinksScreen({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) => WhereItThinks(
    port: BookThinks(book),
    words: tallyThinksWords,
    errorWords: ownModelMessage,
    cloudOn: book.cloudAiOn,
  );
}
