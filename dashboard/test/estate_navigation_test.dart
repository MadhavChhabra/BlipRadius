import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/estate/estate_panel.dart';
import 'package:apiguard_dashboard/pins.dart';
import 'package:apiguard_dashboard/screens/graph_screen.dart';

import 'support/big_estate.dart';
import 'support/fake_api.dart';

/// Panning, zooming and the docked panel.
void main() {
  const size = Size(1440, 900);
  setUp(() => FocusState.instance.set(null));

  Future<void> pumpEstate(WidgetTester tester, {int apis = 400, String? focus}) async {
    await pumpScreen(tester,
        GraphScreen(api: bigEstateApi(apis: apis), open: noopOpen, initialFocus: focus),
        size: size);
    await settle(tester);
  }

  Finder theMap() => find.byType(InteractiveViewer);

  /// A mouse drag on the map, held just past the point where it is recognised as a pan.
  Future<TestGesture> grab(WidgetTester tester, Offset toward) async {
    final g = await tester.startGesture(tester.getCenter(theMap()), kind: PointerDeviceKind.mouse);
    await g.moveBy(toward / toward.distance * 40);
    await tester.pump();
    return g;
  }

  /// Every card built on the map, with where it is.
  Iterable<(String, Rect)> cards(WidgetTester tester) sync* {
    final texts = find.descendant(of: theMap(), matching: find.byType(Text));
    for (final element in texts.evaluate()) {
      final name = (element.widget as Text).data;
      if (name == null || !name.contains('-api-')) continue;
      yield (name, tester.getRect(find.byWidget(element.widget)));
    }
  }

  testWidgets('the map pans on both axes at once', (tester) async {
    await pumpEstate(tester, apis: 120);
    expect(theMap(), findsOneWidget);

    final viewport = tester.getRect(theMap());
    // Use the node nearest the middle, so the drag does not move it out of the built area.
    final probe = cards(tester).reduce((a, b) =>
        (a.$2.center - viewport.center).distance <= (b.$2.center - viewport.center).distance
            ? a
            : b);

    // One diagonal drag moves the map both ways.
    final drag = await grab(tester, const Offset(-160, -90));
    final from = tester.getRect(mapNode(probe.$1));
    await drag.moveBy(const Offset(-160, -90));
    await tester.pump(const Duration(milliseconds: 60));
    final after = tester.getRect(mapNode(probe.$1));

    expect(after.left, closeTo(from.left - 160, 2),
        reason: 'the canvas did not pan horizontally');
    expect(after.top, closeTo(from.top - 90, 2),
        reason: 'the canvas did not pan vertically');
    expect(tester.getRect(theMap()), viewport, reason: 'the viewport itself must not move');
    await drag.up();
  });

  testWidgets('the docked panel covers none of the map, and off-screen columns can be reached',
      (tester) async {
    await pumpEstate(tester, apis: 120);

    final map = tester.getRect(theMap());
    final panel = tester.getRect(find.byType(OverviewPanel));
    expect(map.right, lessThanOrEqualTo(panel.left));

    final beyond = cards(tester).where((c) => c.$2.left > map.right);
    expect(beyond, isNotEmpty,
        reason: 'the estate should run past the map');
    final (name, before) = beyond.first;

    final drag = await grab(tester, const Offset(-1, 0));
    final held = tester.getRect(mapNode(name));
    await drag.moveBy(Offset(map.center.dx - before.center.dx, 0));
    await tester.pump(const Duration(milliseconds: 60));

    final moved = tester.getRect(mapNode(name));
    expect(moved.right, lessThan(panel.left));
    expect(moved.center.dx, closeTo(held.center.dx + map.center.dx - before.center.dx, 2));
    await drag.up();
  });

  testWidgets('the panel folds away and comes back', (tester) async {
    await pumpEstate(tester, apis: 40);
    final wide = tester.getRect(theMap()).width;

    await tester.tap(find.byTooltip('Hide panel'));
    await settle(tester);
    expect(find.byType(OverviewPanel), findsNothing);
    expect(tester.getRect(theMap()).width, greaterThan(wide));

    await tester.tap(find.byTooltip('Show panel'));
    await settle(tester);
    expect(find.byType(OverviewPanel), findsOneWidget);
    expect(tester.getRect(theMap()).width, wide);
  });

  testWidgets('focusing a node brings it into view instead of leaving it off screen',
      (tester) async {
    // At the bottom of the last column, far from where the map opens.
    await pumpEstate(tester, apis: 120, focus: 'system-api-118');

    expect(find.text('Who to tell'), findsOneWidget);
    final card = mapNode('system-api-118');
    expect(card, findsOneWidget);
    final r = tester.getRect(card);
    final map = tester.getRect(theMap());
    expect(r.left, greaterThan(map.left));
    expect(r.right, lessThan(map.right));
    expect(r.top, greaterThan(map.top));
    expect(r.bottom, lessThan(map.bottom));
  });

  testWidgets('a huge estate says how much of itself it is showing', (tester) async {
    await pumpEstate(tester, apis: 1000);
    // The map opens at a readable zoom, so it says what is off screen and how to get there.
    expect(find.textContaining('of 1000 in view'), findsOneWidget);
    expect(find.text('Find an API'), findsOneWidget);
  });

  testWidgets('nodes stay clickable when the map draws plates instead of cards',
      (tester) async {
    await pumpEstate(tester, apis: 1000);
    expect(find.byType(FocusPanel), findsNothing);

    // Zoom out just far enough for plates.
    for (var i = 0; i < 8; i++) {
      if (find.text('Zoom in to read names').evaluate().isNotEmpty) break;
      await tester.tap(find.byTooltip('Zoom out'));
      await settle(tester);
    }
    expect(find.text('Zoom in to read names'), findsOneWidget,
        reason: 'zooming out far enough must reach plate mode');

    // Try a grid of points, since a single line could miss every plate.
    final map = tester.getRect(theMap());
    outer:
    for (double dx = -120; dx <= 120; dx += 30) {
      for (double dy = -90; dy <= 90; dy += 9) {
        await tester.tapAt(Offset(map.center.dx + dx, map.center.dy + dy));
        await tester.pump(const Duration(milliseconds: 60));
        if (find.byType(FocusPanel).evaluate().isNotEmpty) break outer;
      }
    }

    expect(find.byType(FocusPanel), findsOneWidget,
        reason: 'a painted node must still select on click');
  });
}
