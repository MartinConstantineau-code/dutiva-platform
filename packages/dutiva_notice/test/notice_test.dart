import 'package:dutiva_bridge/dutiva_bridge.dart' show AgentProposal;
import 'package:dutiva_notice/dutiva_notice.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
