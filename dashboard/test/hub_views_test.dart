import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/nav.dart';
import 'package:apiguard_dashboard/screens/api_hub_screen.dart';

import 'support/fake_api.dart';

const _api = 'orders-api';
const _recordedSpec = 'openapi: 3.0.0\ninfo: {title: orders, version: 1.4.0}';
const _changedSpec = 'openapi: 3.0.0\ninfo: {title: orders, version: 2.0.0}';

Map<String, Object?> _node(String id, String layer, int on, int by) =>
    {'id': id, 'label': id, 'layer': layer, 'api': layer != 'APP', 'dependsOn': on, 'dependedOnBy': by};

Map<String, Object?> _edge(String from, String to) => {
      'from': from,
      'to': to,
      'label': '',
      'risk': 'none',
      'via': ['GET /orders'],
      'endpointLevel': true,
      'fieldLevel': true,
    };

Map<String, Object?> _reader(String name, {bool confirmed = true}) =>
    {'consumer': name, 'reviewers': <String>[], 'fieldConfirmed': confirmed};

Map<String, Object?> _field(String endpoint, String name, List<String> readers) => {
      'endpoint': endpoint,
      'field': name,
      'side': 'response',
      'consumerCount': readers.length,
      'confirmedCount': readers.length,
      'downstream': [for (final r in readers) _reader(r)],
    };

/// An analysis result; [readers] maps each consumer of the breaking change to whether it is proven.
Map<String, Object?> _analysis({int breaking = 1, Map<String, bool> readers = const {}}) => {
      'api': _api,
      'summary': {
        'total': 1,
        'breaking': breaking,
        'safe': 1 - breaking,
        'additive': 0,
        'impactedConsumers': readers.length,
      },
      'impacts': [
        {
          'change': {
            'classification': breaking > 0 ? 'BREAKING' : 'NON_BREAKING',
            'kind': 'FIELD_REMOVED',
            'endpoint': 'GET /orders',
            'description': 'total was removed',
          },
          'downstream': [
            for (final e in readers.entries) _reader(e.key, confirmed: e.value)
          ],
        }
      ],
      'changelog': '',
    };

class _Server {
  String? spec = _recordedSpec;
  Map<String, Object?> analysis = _analysis(readers: {'web-app': true});
  bool failAnalyze = false;
  List<Map<String, Object?>> fields = [
    _field('GET /orders', 'total', ['web-app']),
    _field('POST /refunds', 'reason', ['refund-desk-app']),
    _field('GET /orders', 'internalNote', []),
  ];
  final propagated = <Map<String, dynamic>>[];
  final analyzed = <Map<String, dynamic>>[];

  ApiClient get client => ApiClient(client: MockClient((req) async {
        http.Response ok(Object body) => http.Response(jsonEncode(body), 200,
            headers: {'content-type': 'application/json'});
        final p = req.url.path;
        if (p == '/api/graph') {
          return ok({
            'nodes': [
              _node(_api, 'EXPERIENCE', 1, 1),
              _node('web-app', 'APP', 1, 0),
              _node('billing-sys-api', 'SYSTEM', 0, 1),
            ],
            'edges': [_edge('web-app', _api), _edge(_api, 'billing-sys-api')],
          });
        }
        if (p == '/api/endpoint') {
          final one = req.url.queryParameters['endpoint'];
          return ok({
            'api': _api,
            'layer': 'EXPERIENCE',
            'endpoint': one,
            'endpoints': ['GET /orders', 'POST /refunds'],
            'calledBy': one == null
                ? []
                : [
                    {
                      'consumer': 'refund-desk-app',
                      'layer': 'APP',
                      'viaEndpoint': one,
                      'fields': ['reason'],
                    }
                  ],
          });
        }
        if (p.endsWith('/spec/latest')) {
          return spec == null
              ? http.Response('', 204)
              : ok({'spec': spec, 'versionLabel': '1.4.0', 'savedAt': '2026-07-01T10:00:00Z'});
        }
        if (p == '/api/propagation') {
          propagated.add(jsonDecode(req.body));
          return ok({
            'api': _api,
            'fields': 3,
            'items': fields,
          });
        }
        if (p == '/api/analyze') {
          analyzed.add(jsonDecode(req.body));
          if (failAnalyze) {
            return http.Response('{"error":"synthetic failure"}', 500,
                headers: {'content-type': 'application/json'});
          }
          return ok(analysis);
        }
        if (p == '/api/changelog' || p == '/api/manifests' || p == '/api/insights') return ok([]);
        return ok({});
      }));
}

Future<List<HubTarget>> _pump(WidgetTester tester, _Server server,
    {HubView view = HubView.connections, String? endpoint, String? field}) async {
  final moves = <HubTarget>[];
  await pumpScreen(
    tester,
    ApiHubScreen(
      api: server.client,
      open: noopOpen,
      target: HubTarget(api: _api, view: view, endpoint: endpoint, field: field),
      onTarget: moves.add,
    ),
    size: const Size(1440, 900),
  );
  await _settle(tester);
  return moves;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Finder _rich(String s) => find.text(s, findRichText: true);

String _spec(WidgetTester tester, int i) =>
    tester.widget<TextField>(find.byType(TextField).at(i)).controller!.text;

Future<void> _check(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).at(1), _changedSpec);
  await tester.pump();
  await tester.tap(find.text('Check this change'));
  await _settle(tester);
}

void main() {
  testWidgets('connections cover the whole API until an endpoint is picked', (tester) async {
    final moves = await _pump(tester, _Server());

    expect(find.text('web-app'), findsOneWidget);
    expect(find.text('billing-sys-api'), findsOneWidget);
    expect(find.text('refund-desk-app'), findsNothing);

    await tester.tap(_rich('POST /refunds'));
    await _settle(tester);

    expect(moves.last, const HubTarget(api: _api, endpoint: 'POST /refunds'));
    expect(find.text('refund-desk-app'), findsOneWidget);
    expect(find.text('web-app'), findsNothing);

    await tester.tap(find.text('Whole API'));
    await _settle(tester);
    expect(moves.last, const HubTarget(api: _api));
    expect(find.text('web-app'), findsOneWidget);
  });

  testWidgets('fields run from the recorded spec without any paste, and filter', (tester) async {
    final server = _Server();
    await _pump(tester, server, view: HubView.fields);

    expect(server.propagated.single['spec'], _recordedSpec);
    expect(find.text('2 of 3 fields are confirmed in use.'), findsOneWidget);
    expect(find.text('reason'), findsOneWidget);
    expect(find.text('internalNote'), findsNothing);

    await tester.enterText(find.byType(TextField), 'reas');
    await _settle(tester);
    expect(find.text('total'), findsNothing);
    expect(find.text('reason'), findsWidgets);

    await tester.enterText(find.byType(TextField), 'nothing-like-this');
    await _settle(tester);
    expect(find.textContaining('No field matches'), findsOneWidget);
  });

  testWidgets('an app with only a contract is never said to send a field', (tester) async {
    await _pump(
        tester,
        _Server()
          ..fields = [
            {
              ..._field('POST /orders', 'total', []),
              'side': 'request',
              'consumerCount': 1,
              'downstream': [_reader('web-app', confirmed: false)],
            }
          ],
        view: HubView.fields);

    expect(find.text('No app is confirmed to use any of these 3 fields.'), findsOneWidget);
    expect(find.text('Has access. Ask whether they call this endpoint.'), findsOneWidget);
    expect(find.text('1 unknown'), findsOneWidget);
    expect(find.text('Confirmed'), findsNothing);
    expect(find.textContaining('send it'), findsNothing);
  });

  testWidgets('a field named by the target is the one that opens', (tester) async {
    await _pump(tester, _Server(),
        view: HubView.fields, endpoint: 'POST /refunds', field: 'reason');

    // Once in the list and once as the heading of the open detail.
    expect(find.text('reason'), findsNWidgets(2));
    expect(find.text('total'), findsOneWidget);
    expect(find.text('refund-desk-app'), findsOneWidget);
    expect(find.text('web-app'), findsNothing);
  });

  testWidgets('with no recorded spec, fields ask for one', (tester) async {
    final server = _Server()..spec = null;
    await _pump(tester, server, view: HubView.fields);

    expect(find.text('No spec recorded for this API yet'), findsOneWidget);
    expect(server.propagated, isEmpty);

    await tester.enterText(find.byType(TextField), _changedSpec);
    await tester.pump();
    await tester.tap(find.text('Show who reads each field'));
    await _settle(tester);
    expect(server.propagated.single['spec'], _changedSpec);
    expect(find.text('total'), findsWidgets);
  });

  testWidgets('check prefills Before and names a confirmed break', (tester) async {
    final server = _Server();
    await _pump(tester, server, view: HubView.check);

    expect(_spec(tester, 0), _recordedSpec);
    await _check(tester);

    expect(server.analyzed.single['oldSpec'], _recordedSpec);
    expect(server.analyzed.single['newSpec'], _changedSpec);
    expect(find.text('This breaks 1 consumer'), findsOneWidget);
  });

  testWidgets('only unconfirmed readers means it might break someone', (tester) async {
    final server = _Server()..analysis = _analysis(readers: {'web-app': false});
    await _pump(tester, server, view: HubView.check);
    await _check(tester);

    expect(find.text('This might break someone'), findsOneWidget);
    expect(find.textContaining('This breaks'), findsNothing);
    expect(find.text('Safe to ship'), findsNothing);
  });

  testWidgets('nothing breaking is safe to ship', (tester) async {
    final server = _Server()..analysis = _analysis(breaking: 0);
    await _pump(tester, server, view: HubView.check);
    await _check(tester);

    expect(find.text('Safe to ship'), findsOneWidget);
    expect(find.text('Who to tell'), findsNothing);
  });

  testWidgets('a pasted spec survives a trip to History and back', (tester) async {
    await _pump(tester, _Server(), view: HubView.check);
    await tester.enterText(find.byType(TextField).at(1), _changedSpec);
    await tester.pump();

    await tester.tap(find.text('History'));
    await _settle(tester);
    expect(find.text('No changes recorded yet'), findsOneWidget);
    expect(find.text('Check this change'), findsNothing);

    await tester.tap(find.text('Check a change').first);
    await _settle(tester);
    expect(_spec(tester, 0), _recordedSpec);
    expect(_spec(tester, 1), _changedSpec);
  });

  testWidgets('a failed analysis keeps the specs and offers Retry', (tester) async {
    final server = _Server()..failAnalyze = true;
    await _pump(tester, server, view: HubView.check);
    await _check(tester);

    expect(find.text('synthetic failure'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(_spec(tester, 0), _recordedSpec);
    expect(_spec(tester, 1), _changedSpec);

    server.failAnalyze = false;
    await tester.tap(find.text('Retry'));
    await _settle(tester);
    expect(server.analyzed.last['newSpec'], _changedSpec);
    expect(find.text('This breaks 1 consumer'), findsOneWidget);
  });

  testWidgets('empty history leads to checking a change', (tester) async {
    final moves = await _pump(tester, _Server(), view: HubView.history);

    expect(find.text('No changes recorded yet'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Check a change'));
    await _settle(tester);

    expect(moves.last, const HubTarget(api: _api, view: HubView.check));
    expect(find.text('Check this change'), findsOneWidget);
  });
}
