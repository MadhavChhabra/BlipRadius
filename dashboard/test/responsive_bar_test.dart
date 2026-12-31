import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/pins.dart';

import 'support/fake_api.dart';

/// The four destinations and the main action stay reachable at every width.
void main() {
  setUp(() => FocusState.instance.set(null));

  // Uses the bundled font, because the test font is much wider.
  setUpAll(() async {
    final sans = FontLoader('IBMPlexSans');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('fonts/IBMPlexSans-$weight.ttf').readAsBytesSync();
      sans.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await sans.load();
  });

  const widths = [1600.0, 1366.0, 1280.0, 1024.0, 900.0, 768.0, 720.0, 719.0, 600.0, 390.0];

  Future<void> pumpAt(WidgetTester tester, double width) =>
      pumpShell(tester, size: Size(width, 900));

  /// Reachable by its label, or by the tooltip that replaces the label when space runs out.
  bool reachable(String label) =>
      find.text(label).hitTestable().evaluate().isNotEmpty ||
      find.byTooltip(label).hitTestable().evaluate().isNotEmpty;

  for (final w in widths) {
    testWidgets('every destination stays reachable at ${w.toInt()}px', (tester) async {
      await pumpAt(tester, w);

      expect(tester.takeException(), isNull, reason: 'the bar threw at ${w.toInt()}px');
      for (final dest in ['Estate', 'API hub', 'Changelog', 'Sources']) {
        expect(reachable(dest), isTrue, reason: '$dest unreachable at ${w.toInt()}px');
      }
      expect(reachable('Check a change'), isTrue,
          reason: 'the primary action must survive every width');
    });
  }

  for (final scale in [1.3, 1.5, 2.0]) {
    testWidgets('the bar still fits with text at ${scale}x', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final w in [1440.0, 1280.0, 1024.0, 900.0, 720.0, 390.0]) {
        await pumpAt(tester, w);
        expect(tester.takeException(), isNull, reason: '${w.toInt()}px at ${scale}x');
        for (final dest in ['Estate', 'API hub', 'Changelog', 'Sources', 'Check a change']) {
          expect(reachable(dest), isTrue, reason: '$dest at ${w.toInt()}px, ${scale}x');
        }
      }
    });
  }

  testWidgets('the narrow bar still opens each surface when tapped', (tester) async {
    await pumpAt(tester, 600);

    await tester.tap(find.text('Sources'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Anypoint Platform'), findsOneWidget);

    await tester.tap(find.text('Estate'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Which API are you changing?'), findsOneWidget);
  });

  testWidgets('search, server key and shortcuts stay reachable at 768', (tester) async {
    await pumpAt(tester, 768);

    expect(find.byTooltip(RegExp('^Search')).hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await settle(tester);

    expect(find.text('Server access'), findsOneWidget);
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
  });
}
