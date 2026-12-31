import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/theme.dart';
import 'package:apiguard_dashboard/widgets/global_search.dart';
import 'package:apiguard_dashboard/widgets/shortcuts_help.dart';

import 'support/fake_api.dart';

http.Response _results(List<String> apis) => http.Response(
    jsonEncode({
      'apis': [
        for (final a in apis) {'api': a}
      ]
    }),
    200,
    headers: {'content-type': 'application/json'});

Future<List<SearchSelection?>> _open(WidgetTester tester, ApiClient api,
    {Size size = const Size(1280, 720), Brightness brightness = Brightness.light}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final picked = <SearchSelection?>[];
  await tester.pumpWidget(MaterialApp(
    theme: buildTheme(brightness),
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async => picked.add(await showGlobalSearch(context, api)),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return picked;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Finder _text(String s) => find.text(s, findRichText: true);

void main() {
  testWidgets('groups results and moves through them with arrows and Ctrl+J/K', (tester) async {
    final picked = await _open(tester, fakeApi());
    expect(find.text('APIs and apps'), findsOneWidget);
    expect(find.text('Endpoints'), findsOneWidget);
    expect(find.text('Fields'), findsOneWidget);

    await _key(tester, LogicalKeyboardKey.arrowUp);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await _key(tester, LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(picked.single!.endpoint, 'GET /orders');
    expect(picked.single!.field, isNull);
  });

  testWidgets('Enter opens the first row and Esc closes with nothing', (tester) async {
    var picked = await _open(tester, fakeApi());
    await _key(tester, LogicalKeyboardKey.enter);
    expect(picked.single!.api, 'orders-exp-api');
    expect(picked.single!.endpoint, isNull);

    picked = await _open(tester, fakeApi());
    await _key(tester, LogicalKeyboardKey.escape);
    expect(picked, [null]);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a slow earlier answer never replaces a newer one', (tester) async {
    final pending = <String, Completer<http.Response>>{};
    final api = ApiClient(client: MockClient((req) {
      final q = req.url.queryParameters['q']!;
      if (q.isEmpty) return Future.value(_results(['start-api']));
      return (pending[q] = Completer<http.Response>()).future;
    }));
    await _open(tester, api);

    await tester.enterText(find.byType(TextField), 'ol');
    await tester.pump(const Duration(milliseconds: 200));
    expect(_text('start-api'), findsOneWidget, reason: 'previous results stay while loading');
    await tester.enterText(find.byType(TextField), 'new');
    await tester.pump(const Duration(milliseconds: 200));

    pending['new']!.complete(_results(['new-api']));
    await tester.pumpAndSettle();
    pending['ol']!.complete(_results(['old-api']));
    await tester.pumpAndSettle();

    expect(_text('new-api'), findsOneWidget);
    expect(_text('old-api'), findsNothing);
  });

  testWidgets('Enter before the answer arrives opens a match for what was typed', (tester) async {
    final api = ApiClient(client: MockClient((req) async => _results(
        req.url.queryParameters['q']!.isEmpty ? ['start-api'] : ['billing-api'])));
    final picked = await _open(tester, api);
    await tester.enterText(find.byType(TextField), 'bill');
    await _key(tester, LogicalKeyboardKey.enter);
    expect(picked.single!.api, 'billing-api');
  });

  testWidgets('names the query when nothing matches, and retries after an error', (tester) async {
    var fail = false;
    final api = ApiClient(client: MockClient((req) async {
      if (fail) return http.Response('{"error":"synthetic failure"}', 500);
      return _results(req.url.queryParameters['q'] == 'zzz' ? [] : ['start-api']);
    }));
    await _open(tester, api);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('No matches for "zzz".'), findsOneWidget);

    fail = true;
    await tester.enterText(find.byType(TextField), 'boom');
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('Retry'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(_text('start-api'), findsOneWidget);
  });

  for (final width in [1440.0, 390.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('long names fit at $width ${brightness.name}', (tester) async {
        final long = 'orders-${'very-long-name-' * 8}api';
        final api = ApiClient(client: MockClient((req) async => http.Response(
            jsonEncode({
              'apis': [
                {'api': long}
              ],
              'fields': [
                {'api': long, 'endpoint': 'GET /$long', 'field': long}
              ]
            }),
            200,
            headers: {'content-type': 'application/json'})));
        await _open(tester, api, size: Size(width, 600), brightness: brightness);
        expect(tester.takeException(), isNull);
        expect(find.text('Esc'), width < 480 ? findsNothing : findsOneWidget);
      });
    }
  }

  testWidgets('shortcuts help fits at 1280x720 and shows one platform', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
              onPressed: () => showShortcutsHelp(context), child: const Text('help')),
        ),
      ),
    ));
    await tester.tap(find.text('help'));
    await tester.pumpAndSettle();
    expect(find.text('Show these shortcuts'), findsOneWidget);
    expect(find.text('Ctrl'), findsNWidgets(2));
    expect(find.text('Cmd'), findsNothing);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    expect(position.maxScrollExtent, 0);
    expect(tester.takeException(), isNull);
  });
}
