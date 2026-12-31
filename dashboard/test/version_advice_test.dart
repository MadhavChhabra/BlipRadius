import 'package:apiguard_dashboard/hub/check_view.dart';
import 'package:flutter_test/flutter_test.dart';

/// The advice judges the version the changed spec already declares against the live one, so a team
/// that bumped correctly is not told to bump again.
void main() {
  String? text(String? before, String? after, String bump) =>
      versionAdvice(before, after, bump)?.text;

  test('a version that is already a big enough step is confirmed', () {
    expect(text('1.0.0', '2.0.0', 'MAJOR'), '1.0.0 to 2.0.0 (major)');
    expect(text('1.4.2', '1.5.0', 'MINOR'), '1.4.2 to 1.5.0 (minor)');
    expect(text('v1', 'v2', 'MAJOR'), 'v1 to v2 (major)');
    expect(text('1.9.0', '1.10.0', 'MINOR'), '1.9.0 to 1.10.0 (minor)');
  });

  test('an unchanged or missing version says which one is needed', () {
    expect(text('1.4.2', '1.4.2', 'MAJOR'), 'Needs a major version, 2.0.0');
    expect(text('1.4.2', null, 'PATCH'), 'Needs a patch version, 1.4.3');
    expect(versionAdvice('1.4.2', '1.4.2', 'MAJOR')!.release, '1.4.2 to 2.0.0');
  });

  test('a step that is too small says so', () {
    expect(text('1.4.2', '1.5.0', 'MAJOR'), '1.5.0 is too small a step from 1.4.2. Needs 2.0.0');
  });

  test('no live version still says how big a step it is, and no change needs none', () {
    expect(text(null, '2.0.0', 'MAJOR'), 'Needs a major version');
    expect(versionAdvice(null, '2.0.0', 'MAJOR')!.release, isNull);
    expect(versionAdvice('1.0.0', '1.0.0', 'NONE'), isNull);
  });
}
