import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/screens/graph_screen.dart';
import 'package:apiguard_dashboard/screens/sources_screen.dart';
import 'package:apiguard_dashboard/theme.dart';

import 'support/big_estate.dart';
import 'support/fake_api.dart';

/// What the app shows when the server cannot be reached.
void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Scaffold(body: child),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('Sources must not report an empty configuration when the read failed',
      (tester) async {
    await pump(tester, SourcesScreen(api: fakeApi(failPaths: {'/api/sources'}), open: noopOpen));

    expect(tester.takeException(), isNull);
    // An error, not "No repositories yet".
    expect(find.textContaining('No repositories yet'), findsNothing,
        reason: 'a failed read must not look like an empty setup');
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a painted estate still exposes its APIs to assistive technology',
      (tester) async {
    await pump(tester, GraphScreen(api: bigEstateApi(apis: 1000), open: noopOpen));
    await tester.pump(const Duration(milliseconds: 200));

    // At this size nodes are painted, so the painter has to name them.
    expect(find.bySemanticsLabel(RegExp(r'-api-')), findsWidgets,
        reason: 'plate mode drops every node out of the semantics tree');
  });
}
