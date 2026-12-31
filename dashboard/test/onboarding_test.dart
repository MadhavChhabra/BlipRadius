import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/estate/estate_panel.dart';
import 'package:apiguard_dashboard/pins.dart';
import 'package:apiguard_dashboard/screens/graph_screen.dart';

import 'support/fake_api.dart';

/// What a first-time user sees on the estate.
void main() {
  setUp(() => FocusState.instance.set(null));

  Finder inPanel(Finder f) => find.descendant(of: find.byType(FocusPanel), matching: f);

  testWidgets('the estate opens by asking the question the product answers', (tester) async {
    await pumpShell(tester);

    expect(find.text('Which API are you changing?'), findsOneWidget);
    expect(find.textContaining('who breaks and who to tell'), findsOneWidget);
    expect(find.text('Find an API'), findsOneWidget);
    // The map is already there beside it.
    expect(mapNode('orders-exp-api').hitTestable(), findsOneWidget);
  });

  testWidgets('answering the question goes straight to the blast radius', (tester) async {
    await pumpShell(tester);

    await tester.enterText(find.byType(TextField), 'exp');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    expect(find.text('Which API are you changing?'), findsNothing);
    expect(FocusState.instance.api, 'orders-exp-api');
    expect(find.text('Who to tell'), findsOneWidget);

    // Esc puts the question back.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text('Which API are you changing?'), findsOneWidget);
  });

  testWidgets('a shared blast-radius link is never interrupted by onboarding',
      (tester) async {
    // A shared link opens on its API, so the question is not shown.
    await pumpScreen(tester,
        GraphScreen(api: fakeApi(), open: noopOpen, initialFocus: 'orders-exp-api'),
        size: const Size(1600, 1000));
    await settle(tester);

    expect(find.text('Which API are you changing?'), findsNothing);
    expect(find.text('Who to tell'), findsOneWidget);
  });

  testWidgets('focus mode names the next step rather than only a destination', (tester) async {
    await pumpShell(tester);
    await tester.tap(mapNode('orders-exp-api'));
    await settle(tester);

    // Checking the change is the primary button, opening the hub the secondary one.
    expect(inPanel(find.widgetWithText(FilledButton, 'Check a change')), findsOneWidget);
    expect(inPanel(find.widgetWithText(OutlinedButton, 'Open in hub')), findsOneWidget);
  });

  testWidgets('the map hands the user to the hub, on the question they were asking',
      (tester) async {
    await pumpShell(tester);

    // Pick the API, see who breaks, check the change.
    await tester.tap(mapNode('orders-exp-api'));
    await settle(tester);
    await tester.tap(inPanel(find.text('Check a change')));
    await settle(tester);

    // Opens on the same API, in the comparison view.
    expect(find.text('orders-exp-api').hitTestable(), findsOneWidget);
    expect(find.text('Before').hitTestable(), findsOneWidget);
    expect(find.text('After').hitTestable(), findsOneWidget);
    expect(find.text('Check this change'), findsOneWidget);
    for (final view in ['Connections', 'Fields', 'History']) {
      expect(find.text(view), findsOneWidget);
    }
  });
}
