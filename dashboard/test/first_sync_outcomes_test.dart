import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/screens/first_run.dart';
import 'package:apiguard_dashboard/theme.dart';

import 'support/fake_api.dart';
import 'support/sync_stage.dart';

/// The ways a first sync can end.
void main() {
  var done = 0;
  setUp(() => done = 0);

  Future<void> pumpFirstRun(WidgetTester tester, SyncStage stage,
      {Size size = const Size(1440, 950)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Scaffold(
          body: FirstRun(api: stage.client(), open: noopOpen, onDone: () => done++)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> startSync(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.sync));
    await tester.pump(const Duration(milliseconds: 100));
  }

  // One poll interval, then time for the result to draw.
  Future<void> poll(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('a failed first sync leaves a way to try again', (tester) async {
    final stage = SyncStage();
    await pumpFirstRun(tester, stage);

    await startSync(tester);
    stage.fail('Could not reach github.com. Check the token on that repository.');
    await poll(tester);

    expect(find.textContaining('Could not reach github.com'), findsOneWidget,
        reason: 'the failure itself is reported');
    expect(find.text('Back to repositories'), findsOneWidget);

    stage.error = null;
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Cancel'), findsOneWidget, reason: 'the retry is running');

    stage
      ..state = 'done'
      ..totalApps = 2;
    await poll(tester);
    expect(done, 1);
  });

  testWidgets('a sync that succeeds but finds nothing explains itself', (tester) async {
    final stage = SyncStage();
    await pumpFirstRun(tester, stage);

    await startSync(tester);
    stage.succeedWithNothing();
    await poll(tester);

    expect(find.textContaining('found no Mule apps'), findsOneWidget,
        reason: 'a successful sync that produced an empty estate must say so');
    expect(find.textContaining('mule-artifact.json'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(done, 0);

    await tester.tap(find.text('Back to repositories'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('a sync already running on load is picked up', (tester) async {
    final stage = SyncStage()
      ..state = 'running'
      ..phase = 'Scanning 1 repo(s)';
    await pumpFirstRun(tester, stage);
    expect(find.text('Scanning 1 repo(s)'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    stage
      ..state = 'done'
      ..totalApps = 1;
    await poll(tester);
    expect(done, 1);
  });

  testWidgets('the outcomes fit a short desktop window without scrolling', (tester) async {
    final stage = SyncStage();
    await pumpFirstRun(tester, stage, size: const Size(1280, 664));
    void fits(String when) {
      expect(tester.takeException(), isNull, reason: when);
      for (final s in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
        expect(s.position.maxScrollExtent, 0, reason: when);
      }
    }

    await startSync(tester);
    fits('running');
    stage.succeedWithNothing();
    await poll(tester);
    fits('found nothing');
  });
}
