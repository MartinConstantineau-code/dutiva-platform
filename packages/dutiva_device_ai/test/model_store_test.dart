// The shared store's rules (ADR-0030): content addressing, the pinned
// list as the only way in, the verified marker, the off switch, and
// removal only when no installed app lists a file. Two `IoModelStore`s on
// one directory are two apps on one device.

import 'dart:io';

import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late Directory own;

  ModelPin pinFor(String name, List<int> bytes, {String? sha}) => ModelPin(
    id: name,
    name: name,
    revision: 'r1',
    file: '$name.bin',
    size: bytes.length,
    sha256: sha ?? '',
    source: Uri.parse('https://models.example.ca/$name.bin'),
  );

  Future<File> fileOf(String name, List<int> bytes) =>
      File('${own.path}/$name.bin').writeAsBytes(bytes);

  Future<ModelPin> pinned(String name, List<int> bytes) async =>
      pinFor(name, bytes, sha: await IoModelStore.hash(await fileOf(name, bytes)));

  IoModelStore store(String appId, List<ModelPin> pins) =>
      IoModelStore(dir: dir, appId: appId, pins: pins);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dutiva-models');
    own = await Directory.systemTemp.createTemp('dutiva-own');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
    await own.delete(recursive: true);
  });

  test('a pinned file enters under its hash; the manifest lists the app', () async {
    const bytes = [1, 2, 3, 4, 5];
    final pin = await pinned('gamma', bytes);
    final wellness = store('wellness', [pin]);

    final file = await wellness.offer(pin, await fileOf('gamma', bytes));
    expect(file, isNotNull);
    expect(await file!.readAsBytes(), bytes);
    expect(file.path, '${dir.path}/${pin.sha256}');

    final entries = await wellness.entries();
    expect(entries.single.sha256, pin.sha256);
    expect(entries.single.name, 'gamma');
    expect(entries.single.revision, 'r1');
    expect(entries.single.size, bytes.length);
    expect(entries.single.apps, {'wellness'});
  });

  test('an unpinned file is refused; a corrupted one too — the app falls back', () async {
    const bytes = [9, 9, 9];
    final pin = await pinned('gamma', bytes);
    final wellness = store('wellness', [pin]);
    final other = pinFor('rogue', [
      7,
      7,
    ], sha: await IoModelStore.hash(await fileOf('rogue', [7, 7])));

    // Not on the pinned list: never enters. (offer only takes a pin, so a
    // file whose hash isn't pinned reaches offer only under a pin that
    // isn't its own — and fails the check.)
    expect(await wellness.offer(other, await fileOf('rogue', [7, 7])), isNull);

    // Pinned name, corrupted bytes: refused, its own file left alone.
    final bad = await fileOf('gamma', [0, 0, 0]);
    expect(await wellness.offer(pin, bad), isNull);
    expect(await bad.exists(), isTrue);

    // Nothing to load from the store: the app falls back to its own
    // download, on the person's say, as before.
    expect(await wellness.find(pin), isNull);
    expect(await wellness.entries(), isEmpty);
  });

  test('a second app finds the same file without a second copy', () async {
    const bytes = [4, 2, 0];
    final pin = await pinned('gamma', bytes);
    final wellness = store('wellness', [pin]);
    final invest = store('invest', [pin]);

    final file = await wellness.offer(pin, await fileOf('gamma', bytes));
    expect(file, isNotNull);

    final found = await invest.find(pin);
    expect(found, isNotNull);
    expect(found!.path, file!.path); // the same file, not a copy

    // The offerer's copy moved into the store: one copy on the device.
    expect(await File('${own.path}/gamma.bin').exists(), isFalse);
    await invest.use(pin);
    expect(await invest.apps(pin), {'wellness', 'invest'});
  });

  test('the marker stands while size and mtime do; a touched file is rehashed', () async {
    const bytes = [8, 6, 4];
    final pin = await pinned('gamma', bytes);
    final wellness = store('wellness', [pin]);
    final file = (await wellness.offer(pin, await fileOf('gamma', bytes)))!;
    expect(await wellness.find(pin), isNotNull);

    // mtime moved, bytes did not: the marker no longer applies, the file
    // is checked again and still serves.
    await file.setLastModified(DateTime.fromMillisecondsSinceEpoch(1));
    expect(await wellness.find(pin), isNotNull);

    // Same size, different bytes: the hash fails; the file is dropped and
    // the app falls back to its own download.
    await file.writeAsBytes([0, 0, 0]);
    expect(await wellness.find(pin), isNull);
    expect(await file.exists(), isFalse);
    expect(await wellness.entries(), isEmpty);
  });

  test('the file goes only when no installed app lists it', () async {
    const bytes = [5, 5, 5, 5];
    final pin = await pinned('gamma', bytes);
    final wellness = store('wellness', [pin]);
    final invest = store('invest', [pin]);

    final file = (await wellness.offer(pin, await fileOf('gamma', bytes)))!;
    await invest.use(pin);

    // Wellness stops listing it: Invest still lists it, so it stays.
    final left = await wellness.unuse(pin);
    expect(left.kept, isTrue);
    expect(left.apps, {'invest'});
    expect(await file.exists(), isTrue);
    expect(await invest.find(pin), isNotNull);

    // Invest too: no app lists it, the file goes.
    final gone = await invest.unuse(pin);
    expect(gone.kept, isFalse);
    expect(gone.apps, isEmpty);
    expect(await file.exists(), isFalse);
    expect(await invest.entries(), isEmpty);
  });

  test('off: neither offers nor reads; the manifest still explains', () async {
    const bytes = [3, 1, 4];
    final pin = await pinned('gamma', bytes);
    final wellness = store('wellness', [pin]);
    final invest = store('invest', [pin]);

    await wellness.offer(pin, await fileOf('gamma', bytes));

    invest.sharing = false;
    expect(await invest.find(pin), isNull); // keeps its own copy instead
    expect(await invest.offer(pin, await fileOf('gamma', bytes)), isNull);
    // …but the manifest still says what is shared, for the screen.
    expect((await invest.entries()).single.apps, {'wellness'});

    wellness.sharing = false;
    expect(await wellness.entries(), isNotEmpty);
  });

  test('the sharing switch survives a restart', () async {
    final pin = await pinned('gamma', [1]);
    final wellness = store('wellness', [pin]);
    wellness.sharing = false;
    expect(File('${dir.path}/.share-wellness').readAsStringSync(), '0');
    // A fresh store (the app reopened) reads its flag back.
    expect(store('wellness', [pin]).sharing, isFalse);
    wellness.sharing = true;
    expect(store('wellness', [pin]).sharing, isTrue);
    // Another app's flag is its own.
    expect(store('invest', [pin]).sharing, isTrue);
    expect(File('${dir.path}/.share-invest').existsSync(), isFalse);
  });
}
