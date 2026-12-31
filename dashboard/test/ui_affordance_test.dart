import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/pins.dart';

import 'support/fake_api.dart';

/// Controls that do nothing, and navigation that goes missing.
void main() {
  setUp(() => FocusState.instance.set(null));

  testWidgets('focus mode keeps a way to reach the other surfaces', (tester) async {
    await pumpShell(tester);

    await tester.tap(mapNode('orders-exp-api'));
    await settle(tester);

    expect(find.text('Sources').hitTestable(), findsOneWidget,
        reason: 'focus mode must not strip global navigation');
    expect(find.text('Changelog').hitTestable(), findsOneWidget);
    expect(find.text('Search').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Estate map').hitTestable(), findsOneWidget);
  });

  testWidgets('the map toolbar offers no control that cannot do anything', (tester) async {
    await pumpShell(tester);

    // The way out only appears once something is in focus.
    expect(find.text('Whole estate'), findsNothing);
    for (final label in ['Breaking only', 'Layers', 'Key']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }

    await tester.tap(mapNode('orders-exp-api'));
    await settle(tester);
    // Focus mode removes the filters, which would hide parts of the path.
    expect(find.text('Whole estate').hitTestable(), findsOneWidget);
    expect(find.text('Breaking only'), findsNothing);
    expect(find.text('Layers'), findsNothing);
  });

  testWidgets('the estate explains what its colours and dashes mean', (tester) async {
    await pumpShell(tester);
    expect(find.textContaining('dashed'), findsNothing);
    expect(find.text('Reading the map'), findsNothing);

    await tester.tap(find.text('Key'));
    await settle(tester);

    expect(find.text('Reading the map'), findsOneWidget);
    for (final meaning in [
      'confirmed field by field',
      'only assumed',
      'breaking change is in flight',
      'no endpoint detail',
      'Field impact here is unknown',
      'Callers are on the left',
    ]) {
      expect(find.textContaining(meaning), findsOneWidget, reason: 'the key omits: $meaning');
    }
  });
}
