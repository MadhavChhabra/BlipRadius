import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/screens/sources_screen.dart';
import 'package:apiguard_dashboard/theme.dart';

import 'support/fake_api.dart';

const _long = 'https://github.com/a-very-long-organisation-name/'
    'an-extremely-long-mule-application-repository-name-that-keeps-going-on';

class _Server {
  var repos = <String>['https://github.com/acme/orders', _long];
  var anypoint = true;
  var sync = 'idle';
  var events = 0;
  final posts = <String>[];

  Map<String, Object?> get _status => {
        'anypointConfigured': anypoint,
        'anypointOrg': 'an-organisation-identifier-that-is-really-rather-long-0123456789',
        'anypointEnv': 'Production',
        'anypointBaseUrl': 'https://anypoint.mulesoft.com',
        'repos': repos,
        'repoDetails': [
          {'url': _long, 'lastSyncedAt': '2026-07-22T10:00:00Z', 'lastError': 'no access ' * 20}
        ],
      };

  Map<String, Object?> get _progress => {
        'state': sync,
        'phase': 'Scanning 2 repo(s)',
        'reposDone': 1,
        'reposTotal': 2,
        'startedAt': DateTime.now().millisecondsSinceEpoch,
        'result': sync == 'done'
            ? {
                'anypointRan': true,
                'anypoint': {
                  'environmentName': 'DEV, PERF, PROD, QA, STAGE and TEST',
                  'exchangeAssets': 1202,
                  'contracts': 140,
                  'consumersIngested': 123,
                  'specs': 1158,
                  'note': 'The Connected App cannot read API Manager in PERF and PROD. ' * 3,
                },
                'repos': [
                  {'url': _long, 'apps': 0, 'error': 'could not clone ' * 10},
                  {'url': 'https://github.com/acme/orders', 'apps': 4},
                ],
                'totalApps': 4,
              }
            : null,
      };

  ApiClient client() => ApiClient(client: MockClient((req) async {
        if (req.method == 'POST') posts.add(req.url.path);
        Object body = <String, Object>{};
        switch (req.url.path) {
          case '/api/sources':
            body = _status;
          case '/api/sources/repos':
            repos = [...repos, jsonDecode(req.body)['url'] as String];
            body = _status;
          case '/api/sources/repos/remove':
            repos = repos.where((r) => r != jsonDecode(req.body)['url']).toList();
            body = _status;
          case '/api/sources/anypoint/disconnect':
            anypoint = false;
            body = _status;
          case '/api/sources/sync/start':
            sync = 'running';
            body = _progress;
          case '/api/sources/sync/status':
            body = _progress;
          case '/api/sources/local-candidates':
            body = [
              {'path': 'C:/work/$_long', 'name': 'project-' * 10, 'projects': 3}
            ];
          case '/api/audit':
            body = [
              for (var i = 0; i < events; i++)
                {'id': i, 'ts': '2026-07-22T10:00:00Z', 'action': 'analyze', 'subject': 'api-$i'}
            ];
        }
        return http.Response(jsonEncode(body), 200);
      }));
}

void main() {
  testWidgets('Sources tells recent activity as sentences', (tester) async {
    await pumpScreen(tester, SourcesScreen(api: fakeApi(), open: noopOpen),
        size: const Size(1200, 1000));

    expect(find.text('Recent activity'), findsOneWidget);
    expect(find.text('Synced all sources'), findsOneWidget);
    expect(find.text('Added repository acme/orders'), findsOneWidget);
    expect(find.textContaining('sources.'), findsNothing);
    // A named actor is shown, a caller on the local machine is not.
    expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').contains('synchronous')),
        findsOneWidget);
    expect(find.textContaining('api-key:'), findsOneWidget);
    expect(find.textContaining('anon@127.0.0.1'), findsNothing);
  });

  testWidgets('Show more reveals the rest of the activity', (tester) async {
    final server = _Server()..events = 11;
    await pumpScreen(tester, SourcesScreen(api: server.client(), open: noopOpen),
        size: const Size(1200, 2000));

    expect(find.textContaining('Checked a change on'), findsNWidgets(8));
    await tester.tap(find.text('Show more'));
    await tester.pump();
    expect(find.textContaining('Checked a change on'), findsNWidgets(11));
  });

  testWidgets('a removed repository can be brought back with Undo', (tester) async {
    final server = _Server();
    await pumpScreen(tester, SourcesScreen(api: server.client(), open: noopOpen));

    await tester.tap(find.byTooltip('Remove repository').first);
    await tester.pumpAndSettle();
    expect(server.repos, [_long]);
    expect(find.text('Removed orders'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(server.repos, contains('https://github.com/acme/orders'));
    expect(find.text('https://github.com/acme/orders'), findsOneWidget);
  });

  testWidgets('a repository saved with a token asks first, because Undo cannot restore the token',
      (tester) async {
    const private = 'https://***@github.com/acme/private';
    final server = _Server()..repos = [private];
    await pumpScreen(tester, SourcesScreen(api: server.client(), open: noopOpen));

    await tester.tap(find.byTooltip('Remove repository'));
    await tester.pumpAndSettle();
    expect(find.text('Remove private?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.repos, [private]);

    await tester.tap(find.byTooltip('Remove repository'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(server.repos, isEmpty);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('disconnecting Anypoint asks first', (tester) async {
    final server = _Server();
    await pumpScreen(tester, SourcesScreen(api: server.client(), open: noopOpen));

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Disconnect Anypoint?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.posts, isEmpty);

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tester.pumpAndSettle();
    expect(server.posts, ['/api/sources/anypoint/disconnect']);
    expect(find.text('Not connected'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    for (final width in [1440.0, 1024.0, 768.0, 390.0]) {
      testWidgets('Sources has no overflow at $width, ${brightness.name}', (tester) async {
        tester.view.physicalSize = Size(width, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        for (final connected in [true, false]) {
          final server = _Server()
            ..events = 10
            ..anypoint = connected;
          await tester.pumpWidget(MaterialApp(
            key: ValueKey(connected),
            theme: buildTheme(brightness),
            home: Scaffold(body: SourcesScreen(api: server.client(), open: noopOpen)),
          ));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull, reason: 'idle');

          await tester.tap(find.text('Sync now'));
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text('Cancel'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'running');

          server.sync = 'done';
          await tester.pump(const Duration(milliseconds: 1100));
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('See the estate'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'finished');
        }
      });
    }
  }
}
