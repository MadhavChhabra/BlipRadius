import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/estate/estate_panel.dart';
import 'package:apiguard_dashboard/main.dart';
import 'package:apiguard_dashboard/screens/api_hub_screen.dart';
import 'package:apiguard_dashboard/screens/changelog_screen.dart';
import 'package:apiguard_dashboard/screens/sources_screen.dart';
import 'package:apiguard_dashboard/theme.dart';

import 'support/fake_api.dart';

const _sizes = [
  Size(1440, 900),
  Size(1280, 720),
  Size(1024, 768),
  Size(768, 1024),
  Size(600, 900),
  Size(390, 780),
  Size(390, 600),
];

final _main = 'orders-experience-${'extremely-long-asset-name-' * 3}api';
String _other(int i) => 'consumer-$i-${'another-very-long-asset-name-' * 3}app';
final _team = 'Payments ${'and Settlement Platform ' * 3}Team';
final _reviewers = [for (var i = 0; i < 12; i++) 'gh:reviewer-with-a-long-handle-$i'];
final _endpoints = [
  for (var i = 0; i < 12; i++)
    'GET /organisations/{organisationId}/customers/{customerId}/orders/{orderId}/lines-$i'
];
String _fieldName(int i) => 'response.items.shippingAddress.geoCoordinates.latitude$i'
    .padRight(60, 'x');
final _repos = [
  for (var i = 0; i < 6; i++)
    'https://github.com/a-very-long-organisation-name/repository-$i-'.padRight(120, 'r')
];
final _longTitle = 'A System API depends on an Experience API, ${'which inverts the layering ' * 4}';

Object _bodyFor(http.BaseRequest req, bool empty) {
  final r = req as http.Request;
  final p = r.url.path;
  List<Map<String, Object?>> readers() => [
        for (var i = 0; i < 6; i++)
          {
            'consumer': _other(i),
            'ownerTeam': _team,
            'reviewers': _reviewers,
            'slackChannel': '#a-very-long-slack-channel-name-for-the-owning-team',
            'sourceRepo': _repos[i],
            'fieldConfirmed': i.isEven,
          }
      ];
  if (p == '/api/graph') {
    if (empty) return {'nodes': [], 'edges': []};
    Map<String, Object?> node(String id, String layer, int on, int by) => {
          'id': id,
          'label': id,
          'layer': layer,
          'api': layer != 'APP',
          'dependsOn': on,
          'dependedOnBy': by,
          'ownerTeam': _team,
          'reviewers': _reviewers,
        };
    Map<String, Object?> edge(String from, String to, int i) => {
          'from': from,
          'to': to,
          'label': '',
          'risk': i == 0 ? 'breaking' : 'none',
          'via': _endpoints,
          'endpointLevel': i.isEven,
          'fieldLevel': i % 3 == 0,
        };
    return {
      'nodes': [
        node(_main, 'EXPERIENCE', 3, 6),
        for (var i = 0; i < 6; i++) node(_other(i), 'APP', 1, 0),
        for (var i = 6; i < 9; i++) node(_other(i), 'PROCESS', 1, 1),
        for (var i = 9; i < 12; i++) node(_other(i), 'SYSTEM', 0, 1),
      ],
      'edges': [
        for (var i = 0; i < 6; i++) edge(_other(i), _main, i),
        for (var i = 6; i < 9; i++) edge(_main, _other(i), i),
        for (var i = 9; i < 12; i++) edge(_other(i - 3), _other(i), i),
      ],
      'coverage': {'dependencies': 12, 'endpointLevel': 6, 'fieldLevel': 4},
    };
  }
  if (p == '/api/insights') {
    return [
      for (var i = 0; i < 15; i++)
        {
          'rule': 'upward-call',
          'severity': i.isEven ? 'high' : 'medium',
          'title': '$i $_longTitle',
          'detail': _longTitle * 2,
          'apis': [_main, _other(1), _other(2)],
        }
    ];
  }
  if (p == '/api/sources') {
    return {
      'anypointConfigured': !empty,
      'anypointOrg': empty ? null : 'organisation-identifier-' * 4,
      'anypointEnv': empty ? null : 'Production-environment-' * 3,
      'repos': empty ? [] : _repos,
      'repoDetails': [
        if (!empty)
          for (final url in _repos)
            {
              'url': url,
              'lastSyncedAt': '2026-07-22T10:00:00Z',
              'lastApps': 3,
              'lastError': 'authentication failed for $url ' * 2,
            }
      ],
    };
  }
  if (p == '/api/sources/local-candidates') {
    return [
      for (var i = 0; i < 4; i++)
        {'path': '/srv/${'deeply/nested/' * 8}$i', 'name': 'mule-projects-' * 6, 'projects': 12}
    ];
  }
  if (p == '/api/sources/sync/status') return {'state': 'idle'};
  if (p == '/api/health') return {'status': 'UP'};
  if (p == '/api/audit') {
    return [
      for (var i = 0; i < 12; i++)
        {
          'id': i,
          'ts': '2026-07-22T10:00:00Z',
          'actor': 'api-key:${'long-actor-name-' * 5}',
          'action': 'sources.repo.add',
          'subject': _repos[i % 6],
          'detail': _repos[i % 6],
        }
    ];
  }
  if (p == '/api/endpoint') {
    return {
      'api': _main,
      'layer': 'EXPERIENCE',
      'endpoint': r.url.queryParameters['endpoint'],
      'endpoints': _endpoints,
      'calls': [
        {
          'api': _other(6),
          'layer': 'PROCESS',
          'endpoint': _endpoints[0],
          'fields': [_fieldName(0), _fieldName(1)],
        }
      ],
      'calledBy': [
        for (final c in readers())
          {...c, 'layer': 'APP', 'viaEndpoint': _endpoints[0], 'fields': [_fieldName(0)]}
      ],
    };
  }
  if (p.endsWith('/spec/latest')) {
    return {
      'spec': 'openapi: 3.0.0\n# ${'x' * 300}',
      'versionLabel': '12.345.6789-SNAPSHOT-with-a-long-qualifier',
      'savedAt': '2026-07-01T10:00:00Z',
    };
  }
  if (p == '/api/propagation') {
    return {
      'api': _main,
      'fields': 40,
      'unknownConsumers': 3,
      'items': [
        for (var i = 0; i < 40; i++)
          {
            'endpoint': _endpoints[i % 12],
            'field': _fieldName(i),
            'side': i % 5 == 4 ? 'request' : 'response',
            'consumerCount': 6,
            'confirmedCount': 3,
            'downstream': readers(),
            'upstream': [
              {'api': _other(6), 'endpoint': _endpoints[1], 'field': _fieldName(i)}
            ],
          }
      ],
    };
  }
  if (p == '/api/analyze') {
    return {
      'api': _main,
      'summary': {
        'total': 30,
        'breaking': 12,
        'safe': 9,
        'additive': 9,
        'impactedConsumers': 6,
      },
      'advisory': {
        'recommendedBump': 'MAJOR',
        'currentVersion': '12.345.6789-SNAPSHOT-with-a-long-qualifier',
        'nextVersion': '13.0.0-SNAPSHOT-with-a-long-qualifier',
        'riskScore': 100,
        'riskLevel': 'CRITICAL',
      },
      'impacts': [
        for (var i = 0; i < 6; i++)
          {
            'change': {
              'classification': 'BREAKING',
              'kind': 'FIELD_REMOVED',
              'endpoint': _endpoints[i],
              'description': 'Removed ${_fieldName(i)} from the response',
              'remediation': _longTitle,
            },
            'downstream': readers(),
            'upstream': [
              {'api': _other(6), 'endpoint': _endpoints[1], 'field': _fieldName(i)}
            ],
          }
      ],
      'changelog': '## Breaking changes\n- `${_endpoints[0]}` removed `${_fieldName(0)}`',
    };
  }
  if (p == '/api/changelog') {
    return [
      for (var i = 0; i < 20; i++)
        {
          'id': i,
          'api': _main,
          'versionLabel': '$i.0.0-${'long-qualifier-' * 3}',
          'publishedAt': '2026-07-${(i + 1).toString().padLeft(2, '0')}T10:00:00Z',
          'markdown': '## Breaking changes\n_3 changes, 1 breaking._\n'
              '- `${_endpoints[i % 12]}` removed `${_fieldName(i)}`',
        }
    ];
  }
  if (p == '/api/manifests') {
    return [
      for (var i = 0; i < 6; i++)
        {'consumer': _other(i), 'slackChannel': '#${'channel-' * 8}', 'sourceRepo': _repos[i]}
    ];
  }
  if (p == '/api/anypoint/links') return {'exchange': 'https://anypoint.mulesoft.com/x'};
  return {};
}

ApiClient _hostile({bool empty = false}) => ApiClient(
    client: MockClient((req) async => http.Response(jsonEncode(_bodyFor(req, empty)), 200,
        headers: {'content-type': 'application/json'})));

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

void _resize(WidgetTester tester, Size size) => tester.view.physicalSize = size;

Finder _in<T>(Finder matching) => find.descendant(of: find.byType(T), matching: matching);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.tap(target.first);
  await _settle(tester);
}

Future<void> _openHubView(WidgetTester tester, String view) async {
  await _tap(tester, find.text('API hub'));
  await _tap(tester, _in<ApiHubScreen>(find.text(_main)));
  if (view != 'Connections') await _tap(tester, _in<ApiHubScreen>(find.text(view)));
}

/// Each place is reached at desktop width, then the same app is resized through every size.
final _places = <String, Future<void> Function(WidgetTester)>{
  'estate': (tester) async {
    await _tap(tester, find.textContaining('Show all'));
    await _tap(tester, find.textContaining('0 A System API'));
  },
  'estate focused': (tester) async {
    await _tap(tester, _in<ApiRow>(find.text(_main)));
    expect(find.text('Who to tell'), findsOneWidget);
  },
  'hub list': (tester) async => _tap(tester, find.text('API hub')),
  'hub connections': (tester) async => _openHubView(tester, 'Connections'),
  'hub connections for one endpoint': (tester) async {
    await _openHubView(tester, 'Connections');
    await _tap(tester, find.text(_endpoints[0], findRichText: true));
  },
  'hub fields': (tester) async {
    await _openHubView(tester, 'Fields');
    await _tap(tester, _in<ApiHubScreen>(find.text(_fieldName(0))));
  },
  'hub check': (tester) async => _openHubView(tester, 'Check a change'),
  'hub check result': (tester) async {
    await _openHubView(tester, 'Check a change');
    await tester.enterText(_in<ApiHubScreen>(find.byType(TextField)).last, 'openapi: 3.0.1');
    await tester.pump();
    await _tap(tester, find.text('Check this change'));
    expect(find.text('This breaks 3 consumers'), findsOneWidget);
  },
  'hub history': (tester) async => _openHubView(tester, 'History'),
  'changelog': (tester) async {
    await _tap(tester, find.text('Changelog'));
    expect(find.byType(ChangelogScreen), findsOneWidget);
  },
  'sources': (tester) async {
    await _tap(tester, find.text('Sources'));
    expect(find.byType(SourcesScreen), findsOneWidget);
  },
  'first run': (tester) async => expect(find.text('Map your estate'), findsOneWidget),
};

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

  for (final MapEntry(key: place, value: reach) in _places.entries) {
    group(place, () {
      for (final brightness in Brightness.values) {
        testWidgets('$place has no layout errors in ${brightness.name}', (tester) async {
          tester.view.devicePixelRatio = 1.0;
          _resize(tester, _sizes.first);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final problems = <String>[];
          var where = '';
          final report = FlutterError.onError;
          FlutterError.onError = (details) {
            final text = details.toString();
            final at = RegExp(r'file:///\S*/lib/\S+').firstMatch(text)?.group(0) ?? '';
            problems.add('$place, $where, ${brightness.name}: '
                '${details.exceptionAsString().split('\n').first} $at');
          };
          try {
            where = 'reaching it';
            await tester.pumpWidget(MaterialApp(
              theme: buildTheme(brightness),
              home: HomeShell(api: _hostile(empty: place == 'first run')),
            ));
            await _settle(tester);
            await reach(tester);

            for (final size in _sizes) {
              where = '${size.width.toInt()}x${size.height.toInt()}';
              _resize(tester, size);
              await _settle(tester);
              // Below 900 wide the estate panel is a sheet, so look at it open as well.
              final sheet = find.text('Which API are you changing?');
              if (place == 'estate' && size.width < 900 && sheet.evaluate().isNotEmpty) {
                where = '$where with the sheet open';
                await _tap(tester, sheet);
              }
            }
          } finally {
            FlutterError.onError = report;
          }
          expect(problems, isEmpty, reason: problems.join('\n'));
        });
      }
    });
  }

  group('no pointless scrolling at 1440x900', () {
    Iterable<String> scrolling(WidgetTester tester) sync* {
      for (final element in find.byType(Scrollable).evaluate()) {
        final state = (element as StatefulElement).state as ScrollableState;
        if (axisDirectionToAxis(state.axisDirection) != Axis.vertical) continue;
        if (element.findAncestorWidgetOfExactType<EditableText>() != null) continue;
        final extent = state.position.maxScrollExtent;
        if (extent > 0) yield 'scrolls by $extent: ${element.debugGetCreatorChain(8)}';
      }
    }

    for (final (place, empty, reach) in <(String, bool, Future<void> Function(WidgetTester))>[
      (
        'hub connections',
        false,
        (t) async {
          await _tap(t, find.text('API hub'));
          await _tap(t, _in<ApiHubScreen>(find.text('orders-exp-api')));
          expect(find.text('Who calls it'), findsOneWidget);
        }
      ),
      (
        'hub check',
        false,
        (t) async {
          await _tap(t, find.text('Check a change'));
          await _tap(t, _in<ApiHubScreen>(find.text('orders-exp-api')));
          await _tap(t, _in<ApiHubScreen>(find.text('Check a change')));
          expect(find.text('Check this change'), findsOneWidget);
        }
      ),
      ('sources', false, (t) async => _tap(t, find.text('Sources'))),
      ('first run', true, (t) async => expect(find.text('Map your estate'), findsOneWidget)),
    ]) {
      testWidgets('$place fits the window', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        _resize(tester, _sizes.first);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: HomeShell(api: fakeApi(emptyGraph: empty)),
        ));
        await _settle(tester);
        await reach(tester);

        expect(tester.takeException(), isNull);
        expect(scrolling(tester).toList(), isEmpty);
      });
    }
  });
}
