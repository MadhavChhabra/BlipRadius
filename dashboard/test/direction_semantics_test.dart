import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/pins.dart';

import 'support/fake_api.dart';

/// Which way 'Affects' and 'Depends on' trace.
///
/// Estate: web-checkout-app calls orders-exp-api, which calls orders-proc-api, which calls
/// orders-sys-api.
void main() {
  setUp(() => FocusState.instance.set(null));

  Future<void> focusExp(WidgetTester tester) async {
    await pumpShell(tester);
    await tester.tap(mapNode('orders-exp-api'));
    await settle(tester);
  }

  testWidgets('Affects traces the consumers, Depends on traces what it calls', (tester) async {
    await focusExp(tester);

    // Default direction.
    expect(FocusState.instance.direction, 0);
    expect(FocusState.instance.nodes, 2,
        reason: 'Affects from orders-exp-api reaches only its consumer web-checkout-app');
    expect(FocusState.instance.hops, 1);

    await tester.tap(find.text('Depends on'));
    await settle(tester);
    expect(FocusState.instance.direction, 1);
    expect(FocusState.instance.nodes, 3,
        reason: 'Depends on reaches orders-proc-api and orders-sys-api');
    expect(FocusState.instance.hops, 2);

    await tester.tap(find.text('Both'));
    await settle(tester);
    expect(FocusState.instance.direction, 2);
    expect(FocusState.instance.nodes, 4);
    expect(FocusState.instance.hops, 2, reason: 'hops is the furthest step either way');
  });

  testWidgets('the panel matches the direction being traced', (tester) async {
    await focusExp(tester);

    expect(find.text('Who to tell'), findsOneWidget);
    expect(find.text('What it calls'), findsNothing);

    await tester.tap(find.text('Depends on'));
    await settle(tester);
    expect(find.text('Who to tell'), findsNothing);
    expect(find.text('What it calls'), findsOneWidget);

    await tester.tap(find.text('Both'));
    await settle(tester);
    expect(find.text('Who to tell'), findsOneWidget);
    expect(find.text('What it calls'), findsOneWidget);
  });
}
