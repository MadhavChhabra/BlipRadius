import 'dart:io';

import 'package:apiguard_dashboard/api.dart';
import 'package:flutter_test/flutter_test.dart';

/// A check is filed under the version its spec declares, so History names real versions.
void main() {
  test('reads info.version from OpenAPI YAML, whatever order or quoting it uses', () {
    expect(specVersion('openapi: 3.0.3\ninfo:\n  title: A\n  version: 1.4.0\npaths: {}'), '1.4.0');
    expect(specVersion("openapi: 3.0.3\ninfo:\n  version: '2.0' # next\n  title: A\n"), '2.0');
    expect(specVersion('openapi: 3.0.3\r\ninfo:\r\n  title: A\r\n  version: "3.1.0"\r\n'), '3.1.0');
  });

  test('reads OpenAPI JSON and RAML', () {
    expect(specVersion('{"openapi":"3.0.3","info":{"title":"A","version":"5.0.1"}}'), '5.0.1');
    expect(specVersion('#%RAML 1.0\ntitle: A\nversion: v3\n/orders:\n'), 'v3');
  });

  test('ignores versions that belong to something else', () {
    expect(
        specVersion('openapi: 3.0.3\ninfo:\n  title: A\n  x-build:\n    version: 9\n'
            'components:\n  version: 8\n'),
        isNull);
    expect(specVersion('openapi: 3.0.3\npaths: {}'), isNull);
    expect(specVersion('not a spec'), isNull);
  });

  test('reads the bundled samples', () {
    for (final f in ['v1', 'v2']) {
      final spec = File('../samples/orders-api/openapi-$f.yaml').readAsStringSync();
      expect(specVersion(spec), matches(RegExp(r'^\d+\.\d+\.\d+$')), reason: f);
    }
  });

  test('a placeholder label is not shown as a version', () {
    ChangelogEntry entry(String? label) => ChangelogEntry.fromJson(
        {'id': 1, 'api': 'a', 'versionLabel': label, 'markdown': '', 'publishedAt': null});
    expect(entry('after').versionLabel, isNull);
    expect(entry('before').versionLabel, isNull);
    expect(entry('v2.0.0').versionLabel, 'v2.0.0');
  });
}
