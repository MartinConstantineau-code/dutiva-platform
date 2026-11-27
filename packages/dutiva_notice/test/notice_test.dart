import 'package:dutiva_bridge/dutiva_bridge.dart' show AgentProposal;
import 'package:dutiva_notice/dutiva_notice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

AgentProposal _p(String id) => AgentProposal(
  id: id,
  kind: 'remind',
  action: 'x',
  subject: const [],
  args: const [],
  sources: const [],
  state: 'pending',
  createdAt: '2026-11-27T00:00:00Z',
  expiresAt: '2026-12-04T00:00:00Z',
  undoable: false,
  origin: 'look',
  steps: const [],
);

void main() {
  test('only what wasn’t told of before is fresh', () {
    expect(freshlyWaiting([_p('a'), _p('b')], ['a']), ['b']);
    expect(freshlyWaiting([_p('a')], ['a', 'gone']), isEmpty);
    expect(freshlyWaiting(const [], const []), isEmpty);
  });

  test('a look with the word off does not count as told', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
      'library.agent_told': <String>['old'],
    });
    final store = SharedPreferencesAsync();
    try {
      await tellWhatWaits(
        on: false,
        app: 'library',
        waiting: [_p('new')],
        title: 'Library',
        body: (n) => '$n',
        store: store,
      );
      expect(await store.getStringList('library.agent_told'), ['old']);
    } finally {
      SharedPreferencesAsyncPlatform.instance = null;
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
