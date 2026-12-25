import 'dart:async';

import 'package:dutiva_sentinel/core_port.dart';
import 'package:dutiva_sentinel/workspace.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

class _BlockingSyncCore extends FakeCore {
  _BlockingSyncCore() : super(signedIn: 'lee@maple.ca', organization: 'Maple', role: 'owner');

  final started = Completer<void>();
  final release = Completer<void>();
  var syncs = 0;
  var _blocks = true;

  @override
  Future<SyncResult> sync() async {
    syncs++;
    if (_blocks) {
      _blocks = false;
      started.complete();
      await release.future;
    }
    return super.sync();
  }
}

void main() {
  test('a sync asked for during one follows it instead of being dropped', () async {
    final core = _BlockingSyncCore();
    final workspace = Workspace(core, models: FakeDeviceModels())..stage = Stage.ready;
    final first = workspace.sync();
    await core.started.future;
    await workspace.sync();
    core.release.complete();
    await first;
    await pumpEventQueue();
    expect(core.syncs, 2);
  });
}
