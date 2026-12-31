import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/main.dart';
import 'package:apiguard_dashboard/screens/api_hub_screen.dart';
import 'package:apiguard_dashboard/screens/changelog_screen.dart';
import 'package:apiguard_dashboard/screens/graph_screen.dart';
import 'package:apiguard_dashboard/screens/sources_screen.dart';
import 'package:apiguard_dashboard/theme.dart';
import 'package:apiguard_dashboard/widgets.dart';
import 'package:apiguard_dashboard/widgets/skeleton.dart';

import 'support/fake_api.dart';

/// Unusual window sizes, unusual data and servers that do not answer.
void main() {
  // Uses the bundled font, because the test font is much wider.
  setUpAll(() async {
    for (final (family, face, weights) in const [
      ('IBMPlexSans', 'IBMPlexSans', ['Light', 'Regular', 'Medium', 'SemiBold', 'Bold']),
      ('IBMPlexMono', 'IBMPlexMono', ['Regular', 'Medium', 'SemiBold']),
    ]) {
      final loader = FontLoader(family);
      for (final weight in weights) {
        final bytes = File('fonts/$face-$weight.ttf').readAsBytesSync();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
      await loader.load();
    }
  });

  Future<void> pumpAt(WidgetTester tester, Widget child, Size size) async {
    tester.view.physicalSize = size;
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

  group('window sizes', () {
    const sizes = <String, Size>{
      'laptop 1366x768': Size(1366, 768),
      'small laptop 1280x720': Size(1280, 720),
      'half screen 1024x768': Size(1024, 768),
      'tablet landscape 900x600': Size(900, 600),
      'tablet portrait 768x1024': Size(768, 1024),
      'phone 390x844': Size(390, 844),
    };

    sizes.forEach((name, size) {
      testWidgets('the shell survives $name', (tester) async {
        await pumpAt(tester, HomeShell(api: fakeApi()), size);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: 'shell threw at $name');
      });
    });

    sizes.forEach((name, size) {
      testWidgets('sources survives $name', (tester) async {
        await pumpAt(tester, SourcesScreen(api: fakeApi(), open: noopOpen), size);
        expect(tester.takeException(), isNull, reason: 'sources threw at $name');
      });
    });

    sizes.forEach((name, size) {
      testWidgets('the estate survives $name', (tester) async {
        await pumpAt(tester, GraphScreen(api: fakeApi(), open: noopOpen), size);
        expect(tester.takeException(), isNull, reason: 'estate threw at $name');
      });
    });

    sizes.forEach((name, size) {
      testWidgets('changelog survives $name', (tester) async {
        await pumpAt(tester, ChangelogScreen(api: fakeApi()), size);
        expect(tester.takeException(), isNull, reason: 'changelog threw at $name');
      });
    });

    sizes.forEach((name, size) {
      testWidgets('the hub survives $name', (tester) async {
        for (final view in HubView.values) {
          await pumpAt(
              tester,
              ApiHubScreen(
                  key: ValueKey(view),
                  api: fakeApi(),
                  open: noopOpen,
                  target: HubTarget(api: 'orders-exp-api', view: view)),
              size);
          expect(tester.takeException(), isNull, reason: 'hub ${view.label} threw at $name');
        }
      });
    });
  });

  group('a dead server', () {
    ApiClient dead() => fakeApi(failPaths: {'/api/graph', '/api/sources', '/api/changelog'});
    final surfaces = <String, Widget Function()>{
      'estate': () => GraphScreen(api: dead(), open: noopOpen),
      'sources': () => SourcesScreen(api: dead(), open: noopOpen),
      'changelog': () => ChangelogScreen(api: dead()),
      'hub list': () => ApiHubScreen(api: dead(), open: noopOpen),
      'hub page': () => ApiHubScreen(
          api: dead(), open: noopOpen, target: const HubTarget(api: 'orders-exp-api')),
    };

    surfaces.forEach((name, surface) {
      testWidgets('$name reports it instead of loading forever', (tester) async {
        await pumpAt(tester, surface(), const Size(1440, 900));
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        expect(find.text('Retry'), findsWidgets);
        expect(find.byType(Shimmer), findsNothing, reason: 'still shows a loading skeleton');
        expect(find.byType(SkeletonList), findsNothing, reason: 'still shows a loading skeleton');
        expect(find.byWidgetPredicate((w) => w is BrandMark && w.live), findsNothing,
            reason: 'still shows the loading mark');
      });
    });
  });
}
