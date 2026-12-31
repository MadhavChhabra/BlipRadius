import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/estate/estate_panel.dart';
import 'package:apiguard_dashboard/main.dart';
import 'package:apiguard_dashboard/pins.dart';
import 'package:apiguard_dashboard/theme.dart';

import 'support/fake_api.dart';

/// The top bar, focus mode, the theme and switching tabs.
void main() {
  // FocusState is global, so reset it between tests.
  setUp(() => FocusState.instance.set(null));

  Future<void> focusOnMap(WidgetTester tester, String api) async {
    await tester.tap(mapNode(api));
    await settle(tester);
  }

  testWidgets('focusing an API keeps the top bar, shows the direction control, and backs out',
      (tester) async {
    await pumpShell(tester);
    expect(find.byType(FocusPanel), findsNothing);

    for (final way in [
      find.text('Whole estate'),
      find.byTooltip('Back to the whole estate  Esc').last,
    ]) {
      await focusOnMap(tester, 'orders-exp-api');
      expect(tester.takeException(), isNull);
      expect(find.text('Estate'), findsOneWidget);
      expect(find.text('Affects'), findsOneWidget);
      expect(find.text('Depends on'), findsOneWidget);
      expect(find.text('Both'), findsOneWidget);

      await tester.tap(way);
      await settle(tester);
      expect(find.byType(FocusPanel), findsNothing);
      expect(find.text('Affects'), findsNothing);
      expect(FocusState.instance.api, isNull);
    }
  });

  testWidgets('the top bar stays visible and usable in focus mode at 1440', (tester) async {
    await pumpShell(tester, size: const Size(1440, 900));
    await focusOnMap(tester, 'orders-exp-api');

    for (final dest in ['Estate', 'API hub', 'Changelog', 'Sources']) {
      expect(find.text(dest).hitTestable(), findsOneWidget, reason: '$dest gone in focus mode');
    }
    await tester.tap(find.text('Sources'));
    await settle(tester);
    expect(find.text('Anypoint Platform'), findsOneWidget);
  });

  testWidgets('the navigation stays visible and usable in focus mode at 390', (tester) async {
    await pumpShell(tester, size: const Size(390, 844));
    await tester.tap(find.text('Which API are you changing?'));
    await settle(tester);
    await tester.tap(find.text('orders-exp-api').hitTestable().last);
    await settle(tester);
    expect(find.byType(FocusPanel), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (final dest in ['Estate', 'API hub', 'Changelog', 'Sources']) {
      expect(find.text(dest).hitTestable(), findsOneWidget, reason: '$dest gone in focus mode');
    }
    expect(find.byTooltip('Check a change').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Sources'));
    await settle(tester);
    expect(find.text('Anypoint Platform'), findsOneWidget);
  });

  testWidgets('Esc leaves focus', (tester) async {
    await pumpShell(tester);
    await focusOnMap(tester, 'orders-exp-api');
    expect(FocusState.instance.api, 'orders-exp-api');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);

    expect(find.byType(FocusPanel), findsNothing);
    expect(find.text('Which API are you changing?'), findsOneWidget);
    expect(FocusState.instance.api, isNull);
  });

  testWidgets('the direction control changes what the focused view reaches', (tester) async {
    await pumpShell(tester);
    await focusOnMap(tester, 'orders-exp-api');
    Finder inPanel(String s) =>
        find.descendant(of: find.byType(FocusPanel), matching: find.text(s));

    expect(inPanel('web-checkout-app'), findsOneWidget);
    expect(inPanel('orders-proc-api'), findsNothing);

    await tester.tap(find.text('Depends on'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(inPanel('orders-proc-api'), findsOneWidget);
    expect(inPanel('web-checkout-app'), findsNothing);

    await tester.tap(find.text('Both'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(inPanel('web-checkout-app'), findsOneWidget);
    expect(inPanel('orders-proc-api'), findsOneWidget);
  });

  testWidgets('switching tabs keeps every surface alive', (tester) async {
    await pumpShell(tester);
    await tester.tap(find.byTooltip('Zoom in'));
    await settle(tester);
    final before = tester.getRect(mapNode('orders-exp-api'));

    await tester.tap(find.text('Sources'));
    await settle(tester);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Estate'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    // The zoom is kept, so the map was not rebuilt.
    expect(tester.getRect(mapNode('orders-exp-api')), before);
  });

  testWidgets('a findings failure offers Retry, never an empty panel', (tester) async {
    var down = true;
    final canned = fakeApiClient();
    final api = ApiClient(client: MockClient((req) async {
      if (req.url.path == '/api/insights' && down) {
        return http.Response('{"error":"synthetic failure"}', 500);
      }
      return http.Response.fromStream(await canned.send(http.Request(req.method, req.url)));
    }));
    await pumpShell(tester, api: api);

    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Which API are you changing?'), findsOneWidget);
    expect(find.text('Needs a decision'), findsNothing);

    down = false;
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Needs a decision'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('the theme menu drives ThemeController and the app follows it', (tester) async {
    addTearDown(() => ThemeController.instance.choose(ThemeMode.system));
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(ApiGuardApp(api: fakeApi()));
    await settle(tester);

    Brightness shown() => Theme.of(tester.element(find.byType(HomeShell))).brightness;
    Future<void> choose(String label) async {
      await tester.tap(find.byTooltip('Theme'));
      await settle(tester);
      await tester.tap(find.widgetWithText(PopupMenuItem<ThemeMode>, label));
      await settle(tester);
    }

    expect(shown(), Brightness.light);
    await choose('Dark');
    expect(ThemeController.instance.value, ThemeMode.dark);
    expect(shown(), Brightness.dark);

    await choose('Light');
    expect(ThemeController.instance.value, ThemeMode.light);
    expect(shown(), Brightness.light);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await choose('System');
    expect(ThemeController.instance.value, ThemeMode.system);
    expect(shown(), Brightness.dark);
  });
}
