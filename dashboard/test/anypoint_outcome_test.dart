import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/screens/sources_screen.dart';

import 'support/fake_api.dart';

const _gap = 'The Connected App cannot read API Manager in PROD, '
    'so consumers there are not on the map.';

/// A server with only Anypoint connected, whose sync ends with [result].
ApiClient _server(Map<String, Object?> result, {Map<String, Object?> test = const {}}) {
  var state = 'idle';
  return ApiClient(client: MockClient((req) async {
    final Object body = switch (req.url.path) {
      '/api/sources' => {
          'anypointConfigured': true,
          'anypointEnv': '',
          'anypointBaseUrl': 'https://anypoint.mulesoft.com',
          'repos': <String>[],
        },
      '/api/sources/sync/start' || '/api/sources/sync/status' => {
          'state': state = req.url.path.endsWith('start') ? 'done' : state,
          'startedAt': DateTime.now().millisecondsSinceEpoch,
          'result': state == 'done' ? result : null,
        },
      '/api/sources/anypoint/test' => test,
      '/api/audit' || '/api/sources/local-candidates' => <Object>[],
      _ => <String, Object>{},
    };
    return http.Response(jsonEncode(body), 200);
  }));
}

Future<void> _sync(WidgetTester tester, Map<String, Object?> result) async {
  await pumpScreen(tester, SourcesScreen(api: _server(result), open: noopOpen),
      size: const Size(1200, 1000));
  await tester.tap(find.text('Sync now'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a sync says which environments it read and what it could not', (tester) async {
    await _sync(tester, {
      'anypointRan': true,
      'anypoint': {
        'environmentName': 'DEV and TEST',
        'exchangeAssets': 1202,
        'contracts': 140,
        'consumersIngested': 123,
        'specs': 1,
        'note': _gap,
      },
      'repos': <Object>[],
    });

    expect(
        find.text('Anypoint in DEV and TEST: 1202 Exchange APIs, 140 contracts, 123 consumers, '
            '1 new spec'),
        findsOneWidget);
    expect(find.text(_gap), findsOneWidget);
    expect(find.textContaining('0 repositories'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed Anypoint sync says why', (tester) async {
    const why = 'There is no environment called Productoin. This organization has DEV and PROD.';
    await _sync(tester,
        {'anypointRan': true, 'anypoint': null, 'anypointError': why, 'repos': <Object>[]});

    expect(find.text('Anypoint could not be synced'), findsOneWidget);
    expect(find.text(why), findsOneWidget);
  });

  testWidgets('testing the connection warns about environments it cannot read', (tester) async {
    const message = 'Connected. API Manager is readable in DEV, but not in PROD.';
    await pumpScreen(
        tester,
        SourcesScreen(
            api: _server(const {}, test: const {
              'ok': true,
              'environments': 1,
              'denied': ['PROD'],
              'message': message,
            }),
            open: noopOpen),
        size: const Size(1200, 1000));
    expect(find.text('All'), findsOneWidget, reason: 'no environment set means every environment');

    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();

    expect(find.text(message), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsNothing);
  });
}
