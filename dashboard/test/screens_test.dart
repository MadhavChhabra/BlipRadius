import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/nav.dart';
import 'package:apiguard_dashboard/screens/sources_screen.dart';
import 'package:apiguard_dashboard/screens/graph_screen.dart';
import 'package:apiguard_dashboard/screens/changelog_screen.dart';
import 'package:apiguard_dashboard/screens/api_hub_screen.dart';
import 'package:apiguard_dashboard/widgets.dart';

import 'support/fake_api.dart';

const _orders = HubTarget(api: 'orders-exp-api');
const _big = Size(1600, 1000);

void main() {
  testWidgets('Estate summary reports breaking edges and answer depth', (tester) async {
    await pumpScreen(tester, GraphScreen(api: fakeApi(), open: noopOpen), size: _big);
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Answer depth'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('dependency has a breaking change in flight'), findsOneWidget);
  });

  testWidgets('Sources renders the sync button and repo and Anypoint panels', (tester) async {
    await pumpScreen(tester, SourcesScreen(api: fakeApi(), open: noopOpen));

    expect(tester.takeException(), isNull);
    expect(find.text('Sources'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Anypoint Platform'), findsOneWidget);
    expect(find.text('Repositories'), findsOneWidget);
  });

  testWidgets('Estate canvas renders the map and its docked chrome', (tester) async {
    await pumpScreen(tester, GraphScreen(api: fakeApi(), open: noopOpen), size: _big);
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('web-checkout-app'), findsOneWidget);
    expect(find.text('Which API are you changing?'), findsOneWidget);
    expect(find.text('Find an API'), findsOneWidget);
    expect(find.byTooltip('Fit to window'), findsOneWidget);
    expect(find.byTooltip('Hide panel'), findsOneWidget);
  });

  testWidgets('Changelog renders its empty state', (tester) async {
    await pumpScreen(tester, ChangelogScreen(api: fakeApi()));

    expect(tester.takeException(), isNull);
    expect(find.text('Changelog'), findsOneWidget);
    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('No changelog entries yet'), findsOneWidget);
  });

  testWidgets('API hub leads with connections and keeps checking one view away', (tester) async {
    await pumpScreen(tester, ApiHubScreen(api: fakeApi(), target: _orders, open: noopOpen),
        size: const Size(1440, 900));

    expect(tester.takeException(), isNull);
    expect(find.text('orders-exp-api'), findsWidgets);
    for (final view in HubView.values) {
      expect(find.text(view.label), findsOneWidget);
    }
    expect(find.text('Who calls it'), findsOneWidget);
    expect(find.text('What it calls'), findsOneWidget);
    expect(find.text('web-checkout-app'), findsOneWidget);
    expect(find.text('orders-proc-api'), findsOneWidget);

    await tester.tap(find.text('Check a change'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('Check this change'), findsOneWidget);
  });

  testWidgets('Empty estate invites the first connection', (tester) async {
    await pumpScreen(tester, GraphScreen(api: fakeApi(emptyGraph: true), open: noopOpen));
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.text('Map your estate'), findsOneWidget);
    expect(find.text('Connect Anypoint'), findsWidgets);
    expect(find.text('Add repositories'), findsWidgets);
    expect(find.text('First sync'), findsWidgets);
  });

  testWidgets('API hub with no APIs says how to get some, not "pick one"', (tester) async {
    await pumpScreen(tester, ApiHubScreen(api: fakeApi(emptyGraph: true), open: noopOpen));

    expect(tester.takeException(), isNull);
    // An empty estate offers a sync, not an API picker.
    expect(find.text('No APIs yet'), findsOneWidget);
    expect(find.textContaining('Connect Anypoint or add a repository'), findsOneWidget);
    expect(find.text('Filter by API or team'), findsNothing);
  });

  testWidgets('a failed endpoint list shows an error with retry, not a false empty state',
      (tester) async {
    await pumpScreen(
        tester,
        ApiHubScreen(
            api: fakeApi(failPaths: {'/api/endpoint'}), target: _orders, open: noopOpen),
        size: const Size(1440, 900));

    expect(tester.takeException(), isNull);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('No endpoints recorded'), findsNothing);
  });

  testWidgets('a failed endpoint view does not claim nobody calls it', (tester) async {
    await pumpScreen(
        tester,
        ApiHubScreen(
            api: fakeApi(failPaths: {'/api/endpoint'}),
            target: const HubTarget(api: 'orders-exp-api', endpoint: 'GET /orders'),
            open: noopOpen),
        size: const Size(1440, 900));

    expect(tester.takeException(), isNull);
    expect(find.text('Retry'), findsWidgets);
    expect(find.textContaining('Nothing we have scanned'), findsNothing);
  });
}
