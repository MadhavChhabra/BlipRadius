import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/nav.dart';
import 'package:apiguard_dashboard/screens/first_run.dart';

import 'support/fake_api.dart';

void main() {
  Future<void> pumpFirstRun(WidgetTester tester, ApiClient api,
      {Size size = const Size(1400, 1000), OpenFn open = noopOpen}) async {
    await pumpScreen(tester, FirstRun(api: api, open: open, onDone: () {}), size: size);
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('An empty estate explains itself and offers the three steps', (tester) async {
    final opened = <int>[];
    await pumpFirstRun(tester, fakeApi(emptyGraph: true),
        open: (i, {api, endpoint, field, check = false}) => opened.add(i));

    expect(tester.takeException(), isNull);
    expect(find.text('Map your estate'), findsOneWidget);
    expect(find.text('Connect Anypoint'), findsWidgets);
    expect(find.text('Add repositories'), findsWidgets);
    expect(find.text('First sync'), findsWidgets);
    await tester.tap(find.text('Set up in Sources'));
    expect(opened, [Tabs.sources]);
  });

  testWidgets('It starts on the step the estate actually needs', (tester) async {
    await pumpFirstRun(tester, fakeApi(emptyGraph: true));

    // The fake has a repository but no Anypoint connection, so it opens on the sync step.
    expect(find.text('Start sync'), findsOneWidget);
    expect(find.text('Client ID'), findsNothing);
  });

  testWidgets('Registered repos are shown so the user knows what will be scanned',
      (tester) async {
    await pumpFirstRun(tester, fakeApi(emptyGraph: true));

    expect(tester.takeException(), isNull);
    expect(find.textContaining('orders-exp-api'), findsWidgets);
  });

  testWidgets('nothing connected starts on Anypoint and cannot continue without a source',
      (tester) async {
    await pumpFirstRun(tester, _empty());

    expect(find.text('Client ID'), findsOneWidget);
    await tester.tap(find.text('Skip for now'));
    await tester.pump(const Duration(milliseconds: 100));

    final go = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'));
    expect(go.onPressed, isNull);

    // Earlier steps can be opened again.
    await tester.tap(find.text('Connect Anypoint').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Client ID'), findsOneWidget);
  });

  testWidgets('fits 1280x664 without scrolling on every step', (tester) async {
    void fits(String step) {
      expect(tester.takeException(), isNull, reason: step);
      for (final s in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
        expect(s.position.maxScrollExtent, 0, reason: step);
      }
    }

    const size = Size(1280, 664);
    await pumpFirstRun(tester, _empty(), size: size);
    fits('Anypoint');
    await tester.tap(find.text('Optional settings'));
    await tester.pump(const Duration(milliseconds: 100));
    fits('Anypoint with optional settings');

    await tester.tap(find.text('Skip for now'));
    await tester.pump(const Duration(milliseconds: 100));
    fits('repositories, empty');

    await tester.pumpWidget(const SizedBox());
    await pumpFirstRun(tester, _empty(repos: _manyRepos, candidates: 9), size: size);
    fits('first sync');
    await tester.tap(find.text('Add repositories'));
    await tester.pump(const Duration(milliseconds: 100));
    fits('repositories, full');
  });

  testWidgets('a narrow phone gets one scrolling page with no overflow', (tester) async {
    await pumpFirstRun(tester, _empty(repos: _manyRepos, candidates: 9),
        size: const Size(390, 700));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Add repositories'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });
}

final _manyRepos = [
  for (var i = 0; i < 12; i++)
    'https://github.com/a-very-long-organisation-name/an-extremely-long-mule-application-repository-name-$i',
];

ApiClient _empty({List<String> repos = const [], int candidates = 0}) =>
    ApiClient(client: MockClient((req) async {
      final Object body = switch (req.url.path) {
        '/api/sources' => {'anypointConfigured': false, 'repos': repos},
        '/api/sources/local-candidates' => [
            for (var i = 0; i < candidates; i++)
              {'path': 'C:/work/mule/project-$i', 'name': 'project-$i', 'projects': 2}
          ],
        _ => {'state': 'idle'},
      };
      return http.Response(jsonEncode(body), 200);
    }));
