import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_invest/core_port.dart';

/// Two CAD accounts; TFSA has one pending deposit of 50 not yet sent.
class FakeCore implements CorePort {
  String? email = 'm@example.ca';
  Failure? cancelFailure;
  final cancelled = <String>[];
  int syncs = 0;

  bool get _pending => !cancelled.contains('op-1');

  @override
  Future<List<Account>> accounts() async => [
    Account(
      id: 'a1',
      name: 'RRSP',
      kind: 'external',
      currency: 'CAD',
      syncedBalance: '250.00',
      projectedBalance: '250.00',
      pendingCount: 0,
    ),
    Account(
      id: 'a2',
      name: 'TFSA',
      kind: 'external',
      currency: 'CAD',
      syncedBalance: '1000.00',
      projectedBalance: _pending ? '1050.00' : '1000.00',
      pendingCount: _pending ? 1 : 0,
    ),
  ];

  @override
  Future<List<CashTotal>> cashTotals() async => [
    CashTotal(
      currency: 'CAD',
      synced: '1250.00',
      projected: _pending ? '1300.00' : '1250.00',
      pendingCount: _pending ? 1 : 0,
      accounts: 2,
    ),
  ];

  @override
  Future<List<Entry>> entries(String accountId) async => [
    if (accountId == 'a2' && _pending)
      const Entry(
        id: 'op-1',
        kind: 'deposit',
        amount: '50.00',
        currency: 'CAD',
        createdAt: '2026-11-15T15:00:00Z',
        state: 'pending',
        cancellable: true,
      ),
    if (accountId == 'a2')
      const Entry(
        id: 'e1',
        kind: 'deposit',
        amount: '1000.00',
        currency: 'CAD',
        balanceAfter: '1000.00',
        createdAt: '2026-10-15T15:00:00Z',
        state: 'synced',
        cancellable: false,
      ),
  ];

  @override
  Future<void> cancelPending(String opId) async {
    if (cancelFailure != null) throw cancelFailure!;
    cancelled.add(opId);
  }

  @override
  Future<String?> signedInEmail() async => email;
  @override
  Future<void> requestCode(String email) async {}
  @override
  Future<void> verifyCode(String email, String code) async {}
  @override
  Future<void> signOut() async => email = null;
  @override
  Future<String> recordCash(String accountId, CashMove kind, String amount, String? note) async =>
      'op-new';
  @override
  Future<void> dismissRejected(String opId) async {}
  @override
  Future<String?> lastSyncAt() async => null;
  @override
  Future<void> sync() async => syncs++;
}
