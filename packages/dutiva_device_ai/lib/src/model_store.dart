// The shared model store's rules (ADR-0030): one copy of each model on a
// device, shared by every Dutiva app. Content-addressed: a file is kept
// under its SHA-256 with a manifest (the model's name, revision, size and
// the apps that list it). Only a file whose hash is on the app's pinned
// list may enter — nothing personal ever belongs here, so a file that
// isn't pinned never gets in. Every app checks a file's hash before it
// loads it, or trusts a verified marker only while the file's size and
// modification time are unchanged since it was verified. A file is
// removed only when no installed app lists it, or the person removes it.
//
// One store per platform (ADR-0030, decision 3):
// - Android: the holder app's own storage, served read-only to the other
//   apps through a signature-permission ContentProvider (the Kotlin side
//   applies these same rules);
// - the web: models.dutiva.ca's OPFS behind a same-site frame (web/);
// - Linux, Windows, macOS desktop: a per-user folder — [IoModelStore].
//
// This file holds the rules every side shares: the pins, the manifest's
// shape, the marker rule and the listing/removal semantics. The desktop
// implementation is [IoModelStore]; [NoModelStore] is a platform with no
// store.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'device_ai_types.dart';

/// One pinned model file — the only kind that may enter the store.
class ModelPin {
  const ModelPin({
    required this.id,
    required this.name,
    required this.revision,
    required this.file,
    required this.size,
    required this.sha256,
    required this.source,
  });

  /// The model's id ('gemma-4-e2b').
  final String id;

  /// For the screen ('Gemma 4 E2B').
  final String name;

  /// The upstream revision the file is pinned to.
  final String revision;

  /// The file's name upstream.
  final String file;

  /// The file's size, and its SHA-256.
  final int size;
  final String sha256;

  /// Where it is downloaded from.
  final Uri source;
}

/// Gemma 4 E2B's pins, from [GemmaModel.gemma4E2B]: the file a phone runs
/// and the file a browser runs are two pins (ADR-0016).
ModelPin gemmaDevicePin() => ModelPin(
  id: 'gemma-4-e2b',
  name: GemmaModel.gemma4E2B.name,
  revision: GemmaModel.gemma4E2B.revision,
  file: GemmaModel.gemma4E2B.deviceFile,
  size: GemmaModel.gemma4E2B.deviceBytes,
  sha256: '181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c',
  source: GemmaModel.gemma4E2B.source(GemmaModel.gemma4E2B.deviceFile),
);

/// Blink's tokenizer (MIT), one of the two shared files behind memory
/// retrieval's neural embeddings. Its config is small enough to pin in
/// code; the large tokenizer and weights are shared model-store files.
ModelPin blinkTokenizerPin() => ModelPin(
  id: 'blink-multilingual-64m-int8',
  name: 'Blink multilingual 64M int8',
  revision: 'be9afd08023ccaee679d5a8039c05dc16e3c6d38',
  file: 'tokenizer.json',
  size: 11647800,
  sha256: 'ef35c27d219591f17dede1e0c14f4c5b9ccf5240faad4b1bb24bcbf51470b97d',
  source: Uri.parse(
    'https://huggingface.co/minishlab/blink-multilingual-64M-int8/resolve/be9afd08023ccaee679d5a8039c05dc16e3c6d38/tokenizer.json',
  ),
);

/// Blink's int8 embedding table (MIT).
ModelPin blinkWeightsPin() => ModelPin(
  id: 'blink-multilingual-64m-int8',
  name: 'Blink multilingual 64M int8',
  revision: 'be9afd08023ccaee679d5a8039c05dc16e3c6d38',
  file: 'model.safetensors',
  size: 64000088,
  sha256: '728507cfe6788644c6186c18d883c3804468cd14fa317d938a596c12b34df88d',
  source: Uri.parse(
    'https://huggingface.co/minishlab/blink-multilingual-64M-int8/resolve/be9afd08023ccaee679d5a8039c05dc16e3c6d38/model.safetensors',
  ),
);

/// Every file in Blink's package, in download order.
List<ModelPin> blinkPins() => [blinkTokenizerPin(), blinkWeightsPin()];

/// The web build of the same model.
ModelPin gemmaWebPin() => ModelPin(
  id: 'gemma-4-e2b-web',
  name: GemmaModel.gemma4E2B.name,
  revision: GemmaModel.gemma4E2B.revision,
  file: GemmaModel.gemma4E2B.webFile,
  size: GemmaModel.gemma4E2B.webBytes,
  sha256: '3a08e8d94e23b814ae5414469c370c503813949acb8ceaa17e4ebf8a35af35b5',
  source: GemmaModel.gemma4E2B.source(GemmaModel.gemma4E2B.webFile),
);

/// One manifest entry: a file the store holds, and the apps that list it.
class ModelEntry {
  ModelEntry({
    required this.sha256,
    required this.name,
    required this.revision,
    required this.file,
    required this.size,
    required this.apps,
  });

  /// The address the file is kept under.
  final String sha256;
  final String name;
  final String revision;
  final String file;
  final int size;

  /// The product ids of the installed apps that list the file ('wellness').
  final Set<String> apps;
}

/// What [ModelStore.unuse] leaves: whether the file stays, and the apps
/// still listing it (the screen's "Still used by …" line).
class ModelRemoval {
  const ModelRemoval({required this.kept, required this.apps});

  /// The file stays because another installed app still lists it.
  final bool kept;
  final Set<String> apps;
}

/// The shared store as an app sees it. When [sharing] is off the store
/// neither offers this app's files nor reads the others' (ADR-0030,
/// decision 5): [find] and [offer] do nothing, and the app keeps its own
/// copy. The manifest stays readable — names and sizes are how the screen
/// explains what is shared.
abstract interface class ModelStore {
  /// Whether this app shares downloaded models.
  bool get sharing;
  set sharing(bool on);

  /// Every file the store holds, with the apps that list it.
  Future<List<ModelEntry>> entries();

  /// The pinned file, verified (a fresh marker, else a full hash check)
  /// and readable, or null: absent, refused, or sharing is off.
  Future<File?> find(ModelPin pin);

  /// Offers this app's own downloaded file to the store, moving it in.
  /// Null when [pin] isn't pinned or the file's hash fails to match (the
  /// file stays where it was).
  Future<File?> offer(ModelPin pin, File file);

  /// This app lists the file (it uses it).
  Future<void> use(ModelPin pin);

  /// The product ids of the installed apps that list [pin]'s file.
  Future<Set<String>> apps(ModelPin pin);

  /// This app stops listing the file: the file goes when no installed app
  /// lists it; it stays while another does.
  Future<ModelRemoval> unuse(ModelPin pin);

  /// A pin by its file's hash, when the file is pinned.
  ModelPin? pinFor(String sha256);
}

/// A platform without a shared store (iOS and macOS until the App Group).
class NoModelStore implements ModelStore {
  NoModelStore(this.pins);

  /// The app's pinned list, still the only way in where a store exists.
  final List<ModelPin> pins;

  @override
  bool sharing = false;
  @override
  Future<List<ModelEntry>> entries() async => const [];
  @override
  Future<File?> find(ModelPin pin) async => null;
  @override
  Future<File?> offer(ModelPin pin, File file) async => null;
  @override
  Future<void> use(ModelPin pin) async {}
  @override
  Future<Set<String>> apps(ModelPin pin) async => const {};
  @override
  Future<ModelRemoval> unuse(ModelPin pin) async => const ModelRemoval(kept: false, apps: {});
  @override
  ModelPin? pinFor(String sha256) => pins.where((p) => p.sha256 == sha256).firstOrNull;
}

/// The per-user folder store (ADR-0030, decision 3):
/// `$XDG_DATA_HOME/dutiva/models` on Linux, `%LOCALAPPDATA%\Dutiva\models`
/// on Windows, `~/Library/Application Support/Dutiva/models` on macOS.
///
/// Layout: `<dir>/<sha256>` per file, `<dir>/<sha256>.mark` its verified
/// marker (size and mtime at this app's last check), `manifest.json` the
/// manifest, `.lock` the write lock.
class IoModelStore implements ModelStore {
  IoModelStore({required this.dir, required this.appId, required this.pins});

  /// Where [dir] is for this platform, or null on the web.
  static Directory? platformDir() {
    if (Platform.isLinux) {
      final xdg = Platform.environment['XDG_DATA_HOME'];
      final home = Platform.environment['HOME'];
      if (xdg != null && xdg.isNotEmpty) return Directory('$xdg/dutiva/models');
      if (home != null && home.isNotEmpty) return Directory('$home/.local/share/dutiva/models');
      return null;
    }
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA'];
      return local == null || local.isEmpty ? null : Directory('$local/Dutiva/models');
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      return home == null || home.isEmpty
          ? null
          : Directory('$home/Library/Application Support/Dutiva/models');
    }
    return null;
  }

  /// This app's product id, from its executable (`dutiva_wellness` →
  /// `wellness`); the executable's name as it is for anything else.
  static String product() {
    final base = Platform.resolvedExecutable
        .split(Platform.isWindows ? '\\' : '/')
        .last
        .replaceFirst(RegExp(r'\.exe$'), '');
    return base.startsWith('dutiva_') ? base.substring(7) : base;
  }

  final Directory dir;

  /// This app's product id in manifests ('wellness', 'invest').
  final String appId;

  /// The app's pinned list: the only files that may enter.
  final List<ModelPin> pins;

  File get _flagFile => File('${dir.path}/.share-$appId');
  bool? _sharing;

  /// Off means this app neither offers its files nor reads others'.
  /// The app keeps the flag beside the store (`.share-<app>`); a fresh
  /// store defaults to on (ADR-0030, decision 5).
  @override
  bool get sharing =>
      _sharing ??= _flagFile.existsSync() ? _flagFile.readAsStringSync() != '0' : true;

  @override
  set sharing(bool on) {
    _sharing = on;
    _flagFile.writeAsStringSync(on ? '1' : '0');
  }

  File _file(String sha) => File('${dir.path}/$sha');
  File _markFile(String sha) => File('${dir.path}/$sha.mark');
  File get _manifestFile => File('${dir.path}/manifest.json');
  File get _lockFile => File('${dir.path}/.lock');

  @override
  ModelPin? pinFor(String sha256) => pins.where((p) => p.sha256 == sha256).firstOrNull;

  /// The file's SHA-256, streamed a megabyte at a time.
  static Future<String> hash(File file) async {
    final sink = _DigestCollector();
    final input = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    return sink.value.toString();
  }

  Future<Map<String, dynamic>> _manifest() async {
    try {
      final m = jsonDecode(await _manifestFile.readAsString());
      return m is Map<String, dynamic> ? m : {};
    } on Object {
      return {};
    }
  }

  /// Reads and rewrites the manifest under [change], holding the store's
  /// lock so two apps never lose each other's writes.
  Future<T> _locked<T>(T Function(Map<String, dynamic> manifest) change) async {
    await dir.create(recursive: true);
    final lock = await _lockFile.open(mode: FileMode.append);
    try {
      await lock.lock();
      final manifest = await _manifest();
      final out = change(manifest);
      final tmp = File('${_manifestFile.path}.tmp');
      await tmp.writeAsString(jsonEncode(manifest));
      if (await _manifestFile.exists()) await _manifestFile.delete();
      await tmp.rename(_manifestFile.path);
      return out;
    } finally {
      try {
        await lock.unlock();
      } finally {
        await lock.close();
      }
    }
  }

  Future<Map<String, dynamic>?> _entry(String sha) async {
    final files = (await _manifest())['files'];
    return files is Map ? files[sha] as Map<String, dynamic>? : null;
  }

  /// The marker says this file was verified while it looked exactly so
  /// (same size and modification time — ADR-0030, decision 2).
  bool _markValid(String sha, FileStat stat) {
    try {
      final m = jsonDecode(_markFile(sha).readAsStringSync());
      return m is Map &&
          m['size'] == stat.size &&
          m['mtime'] == stat.modified.millisecondsSinceEpoch;
    } on Object {
      return false;
    }
  }

  Future<void> _writeMark(String sha, FileStat stat) => _markFile(
    sha,
  ).writeAsString(jsonEncode({'size': stat.size, 'mtime': stat.modified.millisecondsSinceEpoch}));

  Future<void> _dropEntry(String sha) async {
    await _locked<bool>((m) {
      (m['files'] as Map?)?.remove(sha);
      return true;
    });
  }

  @override
  Future<List<ModelEntry>> entries() async {
    final files = (await _manifest())['files'];
    if (files is! Map) return [];
    return [
      for (final e in files.entries)
        if (e.value is Map)
          ModelEntry(
            sha256: e.key,
            name: '${e.value['name']}',
            revision: '${e.value['revision']}',
            file: '${e.value['file']}',
            size: (e.value['size'] as num?)?.toInt() ?? 0,
            apps: {for (final a in e.value['apps'] as List? ?? const []) '$a'},
          ),
    ];
  }

  @override
  Future<Set<String>> apps(ModelPin pin) async {
    final e = await _entry(pin.sha256);
    return {for (final a in e?['apps'] as List? ?? const []) '$a'};
  }

  @override
  Future<File?> find(ModelPin pin) async {
    if (!sharing || pins.every((p) => p.sha256 != pin.sha256)) return null;
    if (await _entry(pin.sha256) == null) return null;
    final file = _file(pin.sha256);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) {
      // A listing without the file: drop it so the manifest stays true.
      await _dropEntry(pin.sha256);
      return null;
    }
    if (_markValid(pin.sha256, stat)) return file;
    if (await hash(file) != pin.sha256) {
      // Corrupted: it never loads. Refused quietly — the app downloads
      // its own copy on the person's say, as today.
      await file.delete();
      await _markFile(pin.sha256).delete().catchError((_) => file);
      await _dropEntry(pin.sha256);
      return null;
    }
    await _writeMark(pin.sha256, stat);
    return file;
  }

  @override
  Future<File?> offer(ModelPin pin, File file) async {
    if (!sharing) return null;
    // The pinned list is the only way in (ADR-0030, decision 1).
    if (pins.every((p) => p.sha256 != pin.sha256)) return null;
    if (await hash(file) != pin.sha256) return null;
    final dest = _file(pin.sha256);
    if (!await dest.exists()) {
      await dir.create(recursive: true);
      try {
        await file.rename(dest.path);
      } on FileSystemException {
        await file.copy(dest.path);
        await file.delete();
      }
    } else {
      // The same file is already shared: this app's own copy goes.
      await file.delete();
    }
    await _locked((m) {
      final files = (m['files'] as Map?) ?? (m['files'] = <String, dynamic>{});
      final e =
          (files[pin.sha256] as Map?) ??
          (files[pin.sha256] = <String, dynamic>{
            'name': pin.name,
            'revision': pin.revision,
            'file': pin.file,
            'size': pin.size,
            'apps': <String>[],
          });
      final apps = (e['apps'] as List?) ?? (e['apps'] = <String>[]);
      if (!apps.contains(appId)) apps.add(appId);
      return null;
    });
    await _writeMark(pin.sha256, await dest.stat());
    return dest;
  }

  @override
  Future<void> use(ModelPin pin) async {
    if (!sharing) return;
    await _locked((m) {
      final e = (m['files'] as Map?)?[pin.sha256];
      if (e == null) return null;
      final apps = (e['apps'] as List?) ?? (e['apps'] = <String>[]);
      if (!apps.contains(appId)) apps.add(appId);
      return null;
    });
  }

  @override
  Future<ModelRemoval> unuse(ModelPin pin) async {
    var kept = false;
    Set<String> left = const {};
    await _locked((m) {
      final e = (m['files'] as Map?)?[pin.sha256];
      if (e == null) return null;
      final apps = (e['apps'] as List?) ?? (e['apps'] = <String>[]);
      apps.remove(appId);
      if (apps.isEmpty) {
        (m['files'] as Map).remove(pin.sha256);
      } else {
        kept = true;
        left = {for (final a in apps) '$a'};
      }
      return null;
    });
    if (!kept) {
      await _file(pin.sha256).delete().catchError((_) => _file(pin.sha256));
      await _markFile(pin.sha256).delete().catchError((_) => _file(pin.sha256));
    }
    return ModelRemoval(kept: kept, apps: left);
  }
}

/// The platform's shared store for this app (ADR-0030): the per-user
/// folder on a desktop build (Linux, Windows, and macOS where the App
/// Group isn't used); [NoModelStore] anywhere else — Android's store is
/// its plugin's and the web's is models.dutiva.ca's frame, each reached
/// its own way.
ModelStore modelStore({List<ModelPin>? pins}) {
  final dir = IoModelStore.platformDir();
  if (dir == null) return NoModelStore(pins ?? const []);
  return IoModelStore(
    dir: dir,
    appId: IoModelStore.product(),
    pins: pins ?? [gemmaDevicePin(), gemmaWebPin(), ...blinkPins()],
  );
}

/// Where a streamed digest lands.
class _DigestCollector implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
