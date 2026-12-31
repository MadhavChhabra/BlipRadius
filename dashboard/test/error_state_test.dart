import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/theme.dart';
import 'package:apiguard_dashboard/widgets.dart';

void main() {
  test('describeApiError distinguishes auth, offline and generic failures', () {
    final auth = describeApiError(Exception('This server requires an API key'));
    expect(auth.title, contains('API key'));
    expect(auth.offline, isFalse);

    final offline = describeApiError(Exception('ClientException: Failed to fetch'));
    expect(offline.offline, isTrue);

    final generic = describeApiError(Exception('GET /api/graph failed: 500 boom'));
    expect(generic.offline, isFalse);
    expect(generic.title, 'Something went wrong');
  });

  test('an unreadable spec says where it breaks and does not offer a pointless retry', () {
    final info = describeApiError(Exception(
        'Failed to parse OpenAPI spec from <string>: mapping values are not allowed here\n'
        " in 'reader', line 12, column 26:\n      - name: idopenapi: 3.0.3\n                ^"));
    expect(info.title, 'That spec could not be read');
    expect(info.detail, 'Line 12, column 26: Mapping values are not allowed here.');
    expect(info.retryable, isFalse);
  });

  test('a failed estate load is retried by the next screen that asks', () async {
    var up = false;
    final api = ApiClient(
        client: MockClient((_) async =>
            up ? http.Response('{"nodes":[],"edges":[]}', 200) : http.Response('{}', 500)));
    await expectLater(api.graph(), throwsA(anything));
    up = true;
    expect((await api.graph()).nodes, isEmpty);
  });

  testWidgets('ApiErrorState shows a Retry button and fires the callback', (tester) async {
    var retried = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: ApiErrorState(
          error: Exception('Failed to fetch'),
          onRetry: () => retried++,
        ),
      ),
    ));

    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, 1);
  });

  testWidgets('ApiErrorState omits Retry when no callback is given', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: ApiErrorState(error: Exception('boom'))),
    ));

    expect(find.text('Retry'), findsNothing);
  });
}
