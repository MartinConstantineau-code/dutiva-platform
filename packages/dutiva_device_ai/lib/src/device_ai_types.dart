// What every platform's side shares: the status, the Gemma files, and how
// a turn's lines become one prompt for a runtime that takes a string.

/// What this device can run now.
class DeviceAiStatus {
  const DeviceAiStatus({required this.builtIn, required this.builtInName, required this.gemma});

  /// The platform's own model: `available`, `downloadable` (it can fetch
  /// it on the member's say), `downloading`, or `unavailable`.
  final String builtIn;

  /// Its name for the screen: `Gemini Nano`, `Apple Intelligence`,
  /// `Chrome`, or empty when there is none.
  final String builtInName;

  /// Whether Gemma can run here at all (LiteRT-LM on Android, WebGPU in the
  /// browser).
  final bool gemma;

  static const none = DeviceAiStatus(builtIn: 'unavailable', builtInName: '', gemma: false);
}

/// One Gemma build, as published by Google's LiteRT community on Hugging
/// Face (Apache-2.0, not gated).
class GemmaModel {
  const GemmaModel({
    required this.name,
    required this.repo,
    required this.revision,
    required this.deviceFile,
    required this.deviceBytes,
    required this.webFile,
    required this.webBytes,
  });

  /// For the screen.
  final String name;

  /// The Hugging Face repository.
  final String repo;

  /// The repository's commit the files are pinned to (Wellness's phone
  /// and both browsers download from the same one).
  final String revision;

  /// The file a phone runs (LiteRT-LM), and its size.
  final String deviceFile;
  final int deviceBytes;

  /// The file a browser runs (WebGPU; LiteRT-LM's web build), and its
  /// size. The browser's worker checks it by SHA-256.
  final String webFile;
  final int webBytes;

  /// Where a file comes from: [mirror] (an address the app names, ending
  /// without `/`) when given, else Hugging Face.
  Uri source(String file, {String? mirror}) => mirror != null && mirror.isNotEmpty
      ? Uri.parse('$mirror/$file')
      : Uri.parse('https://huggingface.co/$repo/resolve/$revision/$file');

  /// Gemma 4 E2B: about 2.6 GB on a phone, 2.0 GB in a browser.
  static const gemma4E2B = GemmaModel(
    name: 'Gemma 4 E2B',
    repo: 'litert-community/gemma-4-E2B-it-litert-lm',
    revision: '2e12bfd869b2962984f97a1f2a26807316d534cc',
    deviceFile: 'gemma-4-E2B-it.litertlm',
    deviceBytes: 2588147712,
    webFile: 'gemma-4-E2B-it-web.litertlm',
    webBytes: 2008432640,
  );
}

/// A turn's lines (`system` first, then the conversation, the member's
/// words last) as a system instruction and one prompt, for runtimes that
/// take one string: the earlier turns are written out, labelled.
({String system, String prompt}) flatten(List<({String role, String content})> lines) {
  final system = lines.where((l) => l.role == 'system').map((l) => l.content).join('\n\n');
  final talk = lines.where((l) => l.role != 'system').toList();
  if (talk.length <= 1) return (system: system, prompt: talk.isEmpty ? '' : talk.last.content);
  final b = StringBuffer('Conversation so far:\n');
  for (final l in talk.take(talk.length - 1)) {
    b.writeln('${l.role == 'user' ? 'Holder' : 'Tally'}: ${l.content}');
  }
  b
    ..writeln()
    ..write(talk.last.content);
  return (system: system, prompt: b.toString());
}
