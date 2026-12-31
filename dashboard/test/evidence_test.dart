import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/nav.dart';
import 'package:apiguard_dashboard/screens/api_hub_screen.dart';
import 'package:apiguard_dashboard/screens/graph_screen.dart';
import 'package:apiguard_dashboard/widgets/connection_row.dart';

import 'support/fake_api.dart';

/// A breaking change is in flight on orders. One consumer is proven to read its fields, the other
/// is only known to call it, so only the first may be called broken.
ApiClient _client() => ApiClient(
      client: MockClient((req) async {
        Map<String, Object?> node(String id, String layer) => {
              'id': id, 'label': id, 'layer': layer, 'api': true, //
              'dependsOn': 1, 'dependedOnBy': 0,
            };
        Map<String, Object?> edge(String from, bool proven) => {
              'from': from, 'to': 'orders', 'label': '', 'risk': 'breaking', //
              'via': proven ? ['GET /orders · total'] : [],
              'endpointLevel': proven, 'fieldLevel': proven,
            };
        final body = switch (req.url.path) {
          '/api/graph' => {
              'nodes': [
                node('orders', 'PROCESS'),
                node('proven', 'EXPERIENCE'),
                node('assumed', 'EXPERIENCE'),
              ],
              'edges': [edge('proven', true), edge('assumed', false)],
            },
          '/api/endpoint' => {'api': 'orders', 'endpoints': []},
          '/api/anypoint/links' => {},
          _ => [],
        };
        return http.Response(jsonEncode(body), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );

void main() {
  void expectToldApart(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    for (final (name, tag) in [('proven', 'Breaking'), ('assumed', 'May break')]) {
      expect(
          find.descendant(of: find.widgetWithText(ConnectionRow, name), matching: find.text(tag)),
          findsOneWidget,
          reason: '$name should be tagged $tag');
    }
  }

  testWidgets('the hub tells a proven break from an assumed one', (tester) async {
    await pumpScreen(
        tester,
        ApiHubScreen(
            api: _client(), open: noopOpen, target: const HubTarget(api: 'orders')));
    await settle(tester);
    expectToldApart(tester);
  });

  testWidgets('so does the blast radius panel', (tester) async {
    await pumpScreen(
        tester, GraphScreen(api: _client(), open: noopOpen, initialFocus: 'orders'));
    await settle(tester);
    expectToldApart(tester);
  });
}
