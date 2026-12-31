import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/nav.dart';
import 'package:apiguard_dashboard/screens/api_hub_screen.dart';
import 'package:apiguard_dashboard/screens/graph_screen.dart';
import 'package:apiguard_dashboard/theme.dart';

import 'support/fake_api.dart';

/// Links outlive the estate they were copied from, so an unknown API has to say so.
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
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('a link to an API that is not in the estate says so', (tester) async {
    await pump(tester,
        GraphScreen(api: fakeApi(), open: noopOpen, initialFocus: 'retired-orders-api'));

    expect(find.text('retired-orders-api is not in this estate'), findsOneWidget);
    // Not reported as an API with no consumers.
    expect(find.text('Nothing in this estate depends on it.'), findsNothing);
    expect(find.text('Who to tell'), findsNothing);
    expect(find.text('Check a change'), findsNothing);
  });

  testWidgets('the hub for an unknown API says the API is unknown', (tester) async {
    await pump(
        tester,
        ApiHubScreen(
            api: fakeApi(), open: noopOpen, target: const HubTarget(api: 'retired-api')));

    expect(find.text('retired-api is not in this estate'), findsOneWidget);
    expect(find.text('Nothing in this estate calls this API.'), findsNothing);
    expect(find.text('Who calls it'), findsNothing);
    expect(find.text('Find another API'), findsOneWidget);
  });
}
