import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/main.dart';
import 'package:apiguard_dashboard/screens/graph_screen.dart';

import 'support/fake_api.dart';

void main() {
  void desktop(WidgetTester tester) {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('The shell is one top bar carrying all four surfaces', (tester) async {
    desktop(tester);
    await tester.pumpWidget(const ApiGuardApp());

    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('BlipRadius'), findsOneWidget);
    for (final place in ['Estate', 'API hub', 'Changelog', 'Sources']) {
      expect(find.text(place), findsOneWidget);
    }
    expect(find.text('Check a change'), findsOneWidget);
  });

  testWidgets('The estate canvas is the landing surface', (tester) async {
    desktop(tester);
    await tester.pumpWidget(const ApiGuardApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.byType(GraphScreen), findsOneWidget);
  });

  testWidgets('The top bar stays the same on every surface', (tester) async {
    desktop(tester);
    await tester.pumpWidget(ApiGuardApp(api: fakeApi()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final brand = tester.getRect(find.text('BlipRadius'));
    final sources = tester.getRect(find.text('Sources').first);
    for (final place in ['API hub', 'Changelog', 'Sources', 'Estate']) {
      await tester.tap(find.text(place).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull, reason: place);
      expect(tester.getRect(find.text('BlipRadius')), brand, reason: place);
      expect(tester.getRect(find.text('Sources').first), sources, reason: place);
      expect(find.text('Check a change'), findsWidgets, reason: place);
    }
  });
}
