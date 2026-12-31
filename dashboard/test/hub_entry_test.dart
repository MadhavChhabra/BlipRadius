import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/nav.dart';
import 'package:apiguard_dashboard/screens/api_hub_screen.dart';

import 'support/fake_api.dart';

/// Opening the hub without an API asks which one.
void main() {
  testWidgets('the hub asks which API rather than opening an arbitrary one', (tester) async {
    await pumpScreen(tester, ApiHubScreen(api: fakeApi(), open: noopOpen));
    await tester.pump(const Duration(milliseconds: 200));

    // No API is opened by default.
    expect(find.text('Connections'), findsNothing);
    expect(find.text('API hub'), findsOneWidget);
    expect(find.textContaining('Pick an API to see who calls it'), findsOneWidget);

    // Every API with the breaking one marked, and a filter for breaking.
    expect(find.text('All 3'), findsOneWidget);
    expect(find.text('Filter by API or team'), findsOneWidget);
    expect(find.text('Breaking'), findsNWidgets(2), reason: 'the filter and the tag on the row');
    double y(String id) => tester.getCenter(find.text(id)).dy;
    expect(y('orders-exp-api'), lessThan(y('orders-proc-api')));
    expect(y('orders-proc-api'), lessThan(y('orders-sys-api')));
  });

  testWidgets('picking an API from the list opens it', (tester) async {
    await pumpScreen(tester, ApiHubScreen(api: fakeApi(), open: noopOpen));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('orders-exp-api').first);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Connections'), findsOneWidget);
    expect(find.text('Who calls it'), findsOneWidget);
  });

  testWidgets('an explicit API still opens straight away', (tester) async {
    await pumpScreen(
        tester,
        ApiHubScreen(
            api: fakeApi(), open: noopOpen, target: const HubTarget(api: 'orders-proc-api')));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Who calls it'), findsOneWidget);
    expect(find.textContaining('Pick an API to see who calls it'), findsNothing);
  });
}
