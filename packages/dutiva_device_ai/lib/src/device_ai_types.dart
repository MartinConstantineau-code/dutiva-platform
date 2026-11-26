// What every platform's side shares: the status, Gemma's state and file,
// and how a turn's lines become one prompt for a runtime that takes a
// string.

/// One line of a turn, as the core built it: `system`, `user` or
/// `assistant`.
typedef DeviceLine = ({String role, String content});

/// What this device can run now.
class DeviceAiStatus {
  const DeviceAiStatus({required this.builtIn, required this.builtInName, required this.gemma});

  /// The platform's own model: `available`, `downloadable` (it can fetch
  /// it on the person's say), `downloading`, or `unavailable`.
  final String builtIn;

  /// Its name for the screen: `Gemini Nano`, `Apple Intelligence`,
  /// `Chrome`, or empty when there is none.
  final String builtInName;

  /// Whether Gemma can run here at all (LiteRT-LM on Android, WebGPU in the
  /// browser; never on iOS).
  final bool gemma;

  /// Whether this device offers a model at all.
  bool get offers => builtIn != 'unavailable' || gemma;

  static const none = DeviceAiStatus(builtIn: 'unavailable', builtInName: '', gemma: false);
}

/// Where Gemma's file stands on this device.
class GemmaState {
  const GemmaState({
    required this.state,
    this.done = 0,
    this.total = 0,
    this.why,
    this.sharing = true,
    this.apps = const [],
    this.held = false,
    this.keptBy = const [],
  });

  /// No plugin, or a platform without Gemma.
  static const unsupported = GemmaState(state: 'unsupported', why: 'platform');

  /// `unsupported` (this device can't run it: [why] is `memory`, `abi`,
  /// `room`, `webgpu` or `platform`), `absent`, `downloading`, `waiting`
  /// (paused by the system: no Wi-Fi or no network), `checking`, `failed`,
  /// `ready`.
  final String state;

  /// Bytes downloaded so far, and the whole file.
  final int done;
  final int total;

  /// Why: the device's shortfall, or the failure's code (`needs_access`
  /// for a gated file without the person's Hugging Face access).
  final String? why;

  /// The person's shared-store switch (ADR-0030), on by default.
  final bool sharing;

  /// The other installed apps listing the file (package names), for
  /// "also used by"; empty when this app alone lists it or it is absent.
  final List<String> apps;

  /// Whether this app itself holds the file (false when it reads a
  /// peer's copy through the shared store).
  final bool held;

  /// The apps still listing the file after `removeGemma` — non-empty
  /// means the file stays on the device for them.
  final List<String> keptBy;

  bool get ready => state == 'ready';

  /// A download or its check is under way.
  bool get moving => state == 'downloading' || state == 'waiting' || state == 'checking';

  static GemmaState from(Object? raw) {
    if (raw is! Map) return unsupported;
    final m = Map<String, Object?>.from(raw);
    List<String> pkgs(Object? v) => v is List ? v.whereType<String>().toList() : const [];
    return GemmaState(
      state: (m['state'] as String?) ?? 'unsupported',
      done: (m['done'] as num?)?.toInt() ?? 0,
      total: (m['total'] as num?)?.toInt() ?? 0,
      why: m['why'] as String?,
      sharing: m['sharing'] as bool? ?? true,
      apps: pkgs(m['apps']),
      held: m['held'] as bool? ?? false,
      keptBy: pkgs(m['keptBy']),
    );
  }

  /// A Dutiva app's package name for the screen: `ca.dutiva.invest` →
  /// `Invest`. Anything else shows as given.
  static String productName(String pkg) {
    const known = {
      'ca.dutiva.invest': 'Invest',
      'ca.dutiva.wellness': 'Wellness',
      'ca.dutiva.hr': 'HR',
      'ca.dutiva.careers': 'Careers',
      'ca.dutiva.press': 'Press',
      'ca.dutiva.ops': 'Ops',
      'ca.dutiva.sentinel': 'Sentinel',
      'ca.dutiva.library': 'Library',
    };
    return known[pkg] ??
        pkg.split('.').last.replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase());
  }
}

/// One Gemma build, as published by Google's LiteRT community on Hugging
/// Face (Apache-2.0, not gated), pinned by revision (ADR-0016). Each
/// platform's side checks the file by SHA-256 before it runs it.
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

  /// The repository's commit the files are pinned to.
  final String revision;

  /// The file a phone runs (LiteRT-LM), and its size.
  final String deviceFile;
  final int deviceBytes;

  /// The file a browser runs (WebGPU; LiteRT-LM's web build), and its
  /// size.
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

/// A turn's lines (`system` first, then the conversation, the person's
/// words last) as a system instruction and one prompt, for runtimes that
/// take one string: the earlier turns are written out, labelled.
({String system, String prompt}) flatten(List<DeviceLine> lines) {
  final system = lines.where((l) => l.role == 'system').map((l) => l.content).join('\n\n');
  final talk = lines.where((l) => l.role != 'system').toList();
  if (talk.length <= 1) return (system: system, prompt: talk.isEmpty ? '' : talk.last.content);
  final b = StringBuffer('Conversation so far:\n');
  for (final l in talk.take(talk.length - 1)) {
    b.writeln('${l.role == 'user' ? 'User' : 'Assistant'}: ${l.content}');
  }
  b
    ..writeln()
    ..write(talk.last.content);
  return (system: system, prompt: b.toString());
}
