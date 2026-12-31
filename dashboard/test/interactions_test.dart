import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/estate/estate_panel.dart';
import 'package:apiguard_dashboard/nav.dart';
import 'package:apiguard_dashboard/pins.dart';
import 'package:apiguard_dashboard/screens/api_hub_screen.dart';
import 'package:apiguard_dashboard/screens/graph_screen.dart';

import 'support/big_estate.dart';
import 'support/fake_api.dart';

/// Presses the real controls and checks what they do.
void main() {
  setUp(() => FocusState.instance.set(null));

  Future<void> pumpEstate(WidgetTester tester, {ApiClientBuilder? api}) async {
    await pumpScreen(tester, GraphScreen(api: (api ?? fakeApi)(), open: noopOpen),
        size: const Size(1600, 1000));
    await settle(tester);
  }

  Finder menuItem(String label) => find.widgetWithText(MenuItemButton, label);

  testWidgets('Breaking only narrows the map to nodes on a breaking edge', (tester) async {
    await pumpEstate(tester);

    expect(mapNode('orders-sys-api'), findsOneWidget);
    expect(mapNode('web-checkout-app'), findsOneWidget);

    await tester.tap(find.text('Breaking only'));
    await settle(tester);

    // Only the two ends of the breaking edge are left.
    expect(mapNode('web-checkout-app'), findsOneWidget);
    expect(mapNode('orders-exp-api'), findsOneWidget);
    expect(mapNode('orders-sys-api'), findsNothing);
    expect(mapNode('orders-proc-api'), findsNothing);

    // Pressing it again brings the rest back.
    await tester.tap(find.text('Breaking only'));
    await settle(tester);
    expect(mapNode('orders-sys-api'), findsOneWidget);
  });

  testWidgets('Layers opens a real menu offering every API-led layer', (tester) async {
    await pumpEstate(tester, api: () => bigEstateApi(apis: 10));

    await tester.tap(find.text('Layers'));
    await settle(tester);

    for (final layer in [
      'Consumer apps',
      'Experience',
      'Process',
      'System',
      'Systems of record'
    ]) {
      expect(menuItem(layer), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Layers menu opens on-screen and actually hides a layer', (tester) async {
    await pumpEstate(tester);
    expect(mapNode('orders-sys-api'), findsOneWidget);

    await tester.tap(find.text('Layers'));
    await settle(tester);

    final view = tester.view.physicalSize / tester.view.devicePixelRatio;
    final items = find.byType(MenuItemButton);
    expect(items, findsNWidgets(4), reason: 'one per layer in this estate');
    for (var i = 0; i < 4; i++) {
      final r = tester.getRect(items.at(i));
      expect(r.top, greaterThanOrEqualTo(0.0), reason: 'menu item $i above the viewport');
      expect(r.bottom, lessThanOrEqualTo(view.height), reason: 'menu item $i below the viewport');
      expect(r.right, lessThanOrEqualTo(view.width), reason: 'menu item $i past the right edge');
    }

    // The layer is hidden and the button shows how many are left.
    await tester.tap(menuItem('System'));
    await settle(tester);
    expect(mapNode('orders-sys-api'), findsNothing);
    expect(mapNode('orders-exp-api'), findsOneWidget);
    expect(find.text('Layers, 3 of 4'), findsOneWidget);

    // The menu stays open, so choosing it again brings the layer back.
    await tester.tap(menuItem('System'));
    await settle(tester);
    expect(mapNode('orders-sys-api'), findsOneWidget);
    expect(find.text('Layers'), findsOneWidget);
  });

  testWidgets('the top bar search opens the palette, and a hit goes somewhere', (tester) async {
    await pumpShell(tester);

    await tester.tap(find.text('Search'));
    await settle(tester);

    // The palette opens with a search field.
    final palette = find.byKey(const ValueKey('search-palette'));
    expect(find.descendant(of: palette, matching: find.byType(TextField)), findsOneWidget);

    await tester.tap(find.descendant(
        of: palette, matching: find.text('GET /orders', findRichText: true).first));
    await settle(tester);
    expect(palette, findsNothing);
    expect(find.byType(ApiHubScreen), findsOneWidget);
  });

  testWidgets('clicking a node enters focus mode and names who to tell', (tester) async {
    await pumpEstate(tester);

    await tester.tap(mapNode('orders-sys-api'));
    await settle(tester);

    expect(tester.takeException(), isNull);
    Finder inPanel(String s) =>
        find.descendant(of: find.byType(FocusPanel), matching: find.text(s));
    expect(inPanel('Who to tell'), findsOneWidget);
    expect(inPanel('orders-proc-api'), findsOneWidget);

    // APIs beyond the direct caller are counted separately.
    expect(inPanel('Further away'), findsOneWidget);
    expect(inPanel('Affected only if the change is passed on.'), findsOneWidget);
    expect(inPanel('orders-exp-api'), findsOneWidget);
    expect(inPanel('web-checkout-app'), findsOneWidget);
    expect(find.textContaining('can reach 3 APIs and apps, up to 3 steps away'), findsOneWidget);
  });

  testWidgets('a second quick tap on a node opens it in the hub', (tester) async {
    final opened = <(int, String?)>[];
    await pumpScreen(
        tester,
        GraphScreen(
            api: fakeApi(),
            open: (i, {api, endpoint, field, check = false}) => opened.add((i, api))),
        size: const Size(1600, 1000));
    await settle(tester);

    // No frames between the taps, so the card has not moved yet.
    await tester.tap(mapNode('orders-exp-api'));
    await tester.tap(mapNode('orders-exp-api'));
    await settle(tester);

    expect(opened, [(Tabs.apiHub, 'orders-exp-api')]);
  });

  testWidgets('Check a change opens the hub on that view, with both spec wells',
      (tester) async {
    await pumpScreen(
      tester,
      ApiHubScreen(
          api: fakeApi(),
          open: noopOpen,
          target: const HubTarget(api: 'orders-exp-api', view: HubView.check)),
      size: const Size(1440, 900),
    );
    await settle(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Before'), findsOneWidget);
    expect(find.text('After'), findsOneWidget);
    expect(find.text('Check this change'), findsOneWidget);
    // The hint names only loaders that exist.
    expect(find.textContaining('drop a spec file'), findsNothing);
  });

  testWidgets('without a view the hub opens on connections', (tester) async {
    await pumpScreen(
        tester,
        ApiHubScreen(
            api: fakeApi(), open: noopOpen, target: const HubTarget(api: 'orders-exp-api')),
        size: const Size(1440, 900));
    await settle(tester);

    expect(find.text('Connections'), findsOneWidget);
    expect(find.text('Check this change'), findsNothing);
  });
}

typedef ApiClientBuilder = ApiClient Function();
