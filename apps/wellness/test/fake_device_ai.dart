// A model on this device as a test scripts it (dutiva_device_ai's
// DeviceAi): the platform's own, Gemma's download, and a reply written in
// pieces, optionally held after the first.

import 'dart:async';

import 'package:dutiva_device_ai/dutiva_device_ai.dart';

class FakeDeviceAi implements DeviceAi {
  FakeDeviceAi({
    this.builtIn = 'unavailable',
    this.builtInName = '',
    this.gemmaHere = true,
    this.pieces = const ['Here ', 'with ', 'you.'],
  });
  String builtIn;
  final String builtInName;
  final bool gemmaHere;
  List<String> pieces;
  GemmaState gemma = const GemmaState(state: 'absent');
  final asked = <List<DeviceLine>>[];

  /// When set, the reply waits here after its first piece.
  Completer<void>? hold;
  bool fail = false;
  final _updates = StreamController<GemmaState>.broadcast();

  @override
  Future<DeviceAiStatus> status() async =>
      DeviceAiStatus(builtIn: builtIn, builtInName: builtInName, gemma: gemmaHere);
  @override
  Future<void> prepareBuiltIn() async => builtIn = 'available';
  @override
  Future<GemmaState> gemmaState() async => gemma;
  @override
  Stream<GemmaState> get gemmaUpdates => _updates.stream;
  @override
  Future<GemmaState> downloadGemma({bool wifiOnly = true, String? token}) async {
    _updates.add(gemma = const GemmaState(state: 'ready', done: 2, total: 2));
    return gemma;
  }

  @override
  Future<GemmaState> removeGemma() async =>
      gemma = GemmaState(state: 'absent', sharing: sharing, keptBy: removeKeptBy);
  @override
  Future<bool> modelsSharing() async => sharing;
  @override
  Future<GemmaState> setModelsSharing(bool on) async {
    sharing = on;
    return gemma = GemmaState(
      state: gemma.state,
      done: gemma.done,
      total: gemma.total,
      why: gemma.why,
      sharing: sharing,
      apps: gemma.apps,
      held: gemma.held,
      keptBy: gemma.keptBy,
    );
  }

  bool sharing = true;
  List<String> removeKeptBy = const [];
  @override
  EmbeddingModels get embeddings => const UnsupportedEmbeddingModels();

  @override
  int get gemmaBytes => GemmaModel.gemma4E2B.webBytes;
  @override
  bool get wifiChoice => false;
  @override
  Future<bool> ready() async => builtIn == 'available' || (gemmaHere && gemma.ready);
  @override
  Stream<String> reply(
    List<DeviceLine> lines, {
    required String lang,
    double temperature = 0.7,
  }) async* {
    asked.add(lines);
    if (fail) throw StateError('device_unavailable');
    for (final (i, p) in pieces.indexed) {
      yield p;
      if (i == 0 && hold != null) await hold!.future;
    }
  }
}
