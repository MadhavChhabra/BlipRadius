import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/nav.dart';
import 'package:apiguard_dashboard/screens/changelog_screen.dart';
import 'package:apiguard_dashboard/theme.dart';
import 'package:apiguard_dashboard/widgets/changelog_view.dart';

final _long = 'customer-order-fulfilment-and-returns-orchestration-process-api-${'x' * 20}';

const _markdown = '# Changelog\n\n## v2.0.0\n\n_2 changes, 1 breaking._\n\n'
    '### Breaking changes\n\n- **`GET /orders/{id}`**: Response field `customer_id` removed\n'
    '  - _Ship it safely:_ Keep returning the field until consumers stop reading it, see '
    'https://example.com/a/very/long/path/that/goes/on/and/on/and/on/for/a/while/yet\n\n'
    '### Added\n\n- **`POST /orders`**: New optional request field\n';

ChangelogEntry _entry(int id, String api, String day) =>
    ChangelogEntry(id, api, 'v$id.0.0', _markdown, '2026-08-${day}T10:00:00Z');

String _json(List<ChangelogEntry> entries) => jsonEncode([
      for (final e in entries)
        {
          'id': e.id,
          'api': e.api,
          'versionLabel': e.versionLabel,
          'markdown': e.markdown,
          'publishedAt': e.publishedAt,
        }
    ]);

ApiClient _api(List<ChangelogEntry> Function() entries) =>
    ApiClient(client: MockClient((req) async => http.Response(_json(entries()), 200,
        headers: {'content-type': 'application/json; charset=utf-8'})));

Future<void> _pump(WidgetTester tester, Widget child,
    {Size size = const Size(1440, 900), Brightness brightness = Brightness.light}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
      MaterialApp(theme: buildTheme(brightness), home: Scaffold(body: child)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Finder _row(int id) => find.byKey(ValueKey('changelog-row-$id'));
Finder _detail(int id) => find.byKey(ValueKey('changelog-detail-$id'));

void main() {
  final entries = [_entry(1, 'alpha-api', '01'), _entry(2, _long, '09')];

  for (final width in [1440.0, 1024.0, 768.0, 390.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('no overflow at $width ${brightness.name}', (tester) async {
        await _pump(tester, ChangelogScreen(api: _api(() => entries), open: _open),
            size: Size(width, 600), brightness: brightness);
        expect(tester.takeException(), isNull);
        if (width < 860) {
          await tester.tap(_row(2));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  testWidgets('newest is selected first and arrows move the selection', (tester) async {
    await _pump(tester, ChangelogView(entries: entries));
    expect(_detail(2), findsOneWidget);
    await tester.tap(_row(2));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_detail(1), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(_detail(2), findsOneWidget);
  });

  testWidgets('selection survives a reload that adds a newer entry', (tester) async {
    var data = entries;
    await _pump(tester, ChangelogScreen(api: _api(() => data)));
    await tester.tap(_row(1));
    await tester.pump();
    data = [...entries, _entry(3, 'gamma-api', '20')];
    ApiClient.estateRevision.value++;
    await tester.pump();
    expect(_row(1), findsOneWidget, reason: 'the old list stays up while reloading');
    await tester.pumpAndSettle();
    expect(_row(3), findsOneWidget);
    expect(_detail(1), findsOneWidget);
  });

  testWidgets('narrow rows expand in place and collapse again', (tester) async {
    await _pump(tester, ChangelogView(entries: entries), size: const Size(390, 800));
    expect(find.byType(ChangelogBody), findsNothing);
    await tester.tap(_row(1));
    await tester.pumpAndSettle();
    expect(find.byType(ChangelogBody), findsOneWidget);
    expect(find.text('Copy Markdown'), findsOneWidget);
    await tester.tap(_row(1));
    await tester.pumpAndSettle();
    expect(find.byType(ChangelogBody), findsNothing);
  });

  testWidgets('the body shows headings and inline marks without Markdown syntax', (tester) async {
    await _pump(tester,
        const SingleChildScrollView(child: ChangelogBody(markdown: _markdown, version: 'v2.0.0')));
    expect(find.text('Breaking changes'), findsOneWidget);
    expect(find.text('Added'), findsOneWidget);
    expect(find.textContaining('customer_id', findRichText: true), findsOneWidget);
    expect(find.textContaining('**', findRichText: true), findsNothing);
    expect(find.textContaining('`', findRichText: true), findsNothing);
    expect(find.textContaining('_Ship', findRichText: true), findsNothing);
    expect(find.textContaining('v2.0.0', findRichText: true), findsNothing);
  });

  testWidgets('text filter narrows by API name or version, and clears', (tester) async {
    await _pump(tester, ChangelogScreen(api: _api(() => entries)));
    await tester.enterText(find.byType(TextField), 'ALPHA');
    await tester.pump();
    expect(_row(1), findsOneWidget);
    expect(_row(2), findsNothing);
    await tester.enterText(find.byType(TextField), 'v2.0');
    await tester.pump();
    expect(_row(1), findsNothing);
    expect(_row(2), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nothing like this');
    await tester.pump();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pump();
    expect(_row(1), findsOneWidget);
    expect(_row(2), findsOneWidget);
  });

  testWidgets('empty state and detail header lead back to the API hub', (tester) async {
    final calls = <(int, String?, bool)>[];
    void open(int i, {String? api, String? endpoint, String? field, bool check = false}) =>
        calls.add((i, api, check));

    await _pump(tester, ChangelogScreen(api: _api(() => const []), open: open));
    await tester.tap(find.text('Check a change'));
    expect(calls.single, (Tabs.apiHub, null, true));

    calls.clear();
    await _pump(tester,
        ChangelogScreen(key: const ValueKey('full'), api: _api(() => entries), open: open));
    await tester.tap(find.text('Open API'));
    expect(calls.single, (Tabs.apiHub, _long, false));
  });
}

void _open(int index, {String? api, String? endpoint, String? field, bool check = false}) {}
