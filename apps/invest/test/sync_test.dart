import 'dart:async';

import 'package:dutiva_invest/book.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

class _BlockingSyncCore extends FakeCore {
  final started = Completer<void>();
  final release = Completer<void>();
  var starts = 0;
  var _blocks = true;

  @override
  Future<void> sync() async {
    starts++;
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
    final book = Book(core)..email = 'm@example.ca';
    final first = book.sync();
    await core.started.future;
    await book.sync();
    core.release.complete();
    await first;
    await pumpEventQueue();
    expect(core.starts, 2);
  });
}
