import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/nav.dart';
import 'package:apiguard_dashboard/screens/api_hub_screen.dart';
import 'package:apiguard_dashboard/theme.dart';

import 'support/fake_api.dart';

/// Leaving a view while its request is still running.
void main() {
  http.Response json(String body) =>
      http.Response(body, 200, headers: {'content-type': 'application/json'});

  Future<void> pump(WidgetTester tester, ApiClient api, HubView view) async {
    tester.view.physicalSize = const Size(1440, 950);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Scaffold(
        body: ApiHubScreen(
            api: api, open: noopOpen, target: HubTarget(api: 'orders-exp-api', view: view)),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: const Scaffold(body: SizedBox.shrink()),
    ));
    await tester.pump();
  }

  const graph =
      '{"nodes":[],"edges":[],"coverage":{"dependencies":0,"endpointLevel":0,"fieldLevel":0}}';

  testWidgets('navigating away mid-check does not throw', (tester) async {
    // A server that has not answered yet.
    final slow = Completer<http.Response>();
    var asked = 0;
    final api = ApiClient(client: MockClient((req) async {
      if (req.url.path == '/api/analyze') {
        asked++;
        return slow.future;
      }
      return json(req.url.path == '/api/graph' ? graph : '{}');
    }));
    await pump(tester, api, HubView.check);

    await tester.enterText(find.byType(TextField).first, 'openapi: 3.0.0');
    await tester.enterText(find.byType(TextField).at(1), 'openapi: 3.0.1');
    await tester.pump();
    await tester.tap(find.text('Check this change'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(asked, 1);

    await leave(tester);
    slow.complete(json('{"api":"x","summary":{"total":0,"breaking":0,"safe":0,'
        '"additive":0,"impactedConsumers":0},"impacts":[],"changelog":""}'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
  });

  testWidgets('navigating away while field readers load does not throw', (tester) async {
    final slow = Completer<http.Response>();
    var asked = 0;
    final api = ApiClient(client: MockClient((req) async {
      if (req.url.path == '/api/propagation') {
        asked++;
        return slow.future;
      }
      if (req.url.path.endsWith('/spec/latest')) return json('{"spec":"openapi: 3.0.0"}');
      return json(req.url.path == '/api/graph' ? graph : '{}');
    }));
    await pump(tester, api, HubView.fields);
    expect(asked, 1);

    await leave(tester);
    slow.complete(json('{"api":"x","items":[]}'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
  });
}
