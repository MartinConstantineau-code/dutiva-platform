import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dutiva_sync/dutiva_sync.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('connectivity return asks for a sync while none does not', (tester) async {
    final events = StreamController<List<ConnectivityResult>>();
    var syncs = 0;
    await tester.pumpWidget(
      SyncTriggers(
        sync: () async => syncs++,
        connectivity: events.stream,
        every: const Duration(days: 1),
        child: const SizedBox(),
      ),
    );

    events.add(const [ConnectivityResult.none]);
    await tester.pump();
    expect(syncs, 0);

    events.add(const [ConnectivityResult.wifi]);
    await tester.pump();
    expect(syncs, 1);

    events.add(const [ConnectivityResult.none, ConnectivityResult.mobile]);
    await tester.pump();
    expect(syncs, 2);

    await tester.pumpWidget(const SizedBox());
    events.add(const [ConnectivityResult.wifi]);
    await tester.pump();
    expect(syncs, 2);
  });

  testWidgets('the periodic trigger uses the requested interval', (tester) async {
    var syncs = 0;
    await tester.pumpWidget(
      SyncTriggers(
        sync: () async => syncs++,
        connectivity: const Stream.empty(),
        every: const Duration(minutes: 15),
        child: const SizedBox(),
      ),
    );

    await tester.pump(const Duration(minutes: 14, seconds: 59));
    expect(syncs, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(syncs, 1);
  });

  testWidgets('foreground resume runs app housekeeping and sync', (tester) async {
    var resumes = 0;
    var pauses = 0;
    var syncs = 0;
    await tester.pumpWidget(
      SyncTriggers(
        sync: () async => syncs++,
        connectivity: const Stream.empty(),
        every: const Duration(days: 1),
        onPause: () => pauses++,
        onResume: () => resumes++,
        child: const SizedBox(),
      ),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(pauses, 1);
    expect(syncs, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(resumes, 1);
    expect(syncs, 1);
  });
}
