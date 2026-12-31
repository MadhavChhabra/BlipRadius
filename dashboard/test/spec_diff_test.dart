import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apiguard_dashboard/theme.dart';
import 'package:apiguard_dashboard/widgets/spec_diff.dart';

void main() {
  group('computeLineDiff', () {
    test('identical text is all context', () {
      final d = computeLineDiff('a\nb\nc', 'a\nb\nc');
      expect(d.every((l) => l.op == DiffOp.context), isTrue);
      expect(d.length, 3);
      expect(d[0].oldNo, 1);
      expect(d[0].newNo, 1);
    });

    test('a removed line is marked remove with an old number only', () {
      final d = computeLineDiff('a\nb\nc', 'a\nc');
      final removed = d.where((l) => l.op == DiffOp.remove).toList();
      expect(removed.length, 1);
      expect(removed.first.text, 'b');
      expect(removed.first.oldNo, 2);
      expect(removed.first.newNo, isNull);
    });

    test('an added line is marked add with a new number only', () {
      final d = computeLineDiff('a\nc', 'a\nb\nc');
      final added = d.where((l) => l.op == DiffOp.add).toList();
      expect(added.length, 1);
      expect(added.first.text, 'b');
      expect(added.first.newNo, 2);
      expect(added.first.oldNo, isNull);
    });

    test('a changed line becomes one remove plus one add', () {
      final d = computeLineDiff('name: old', 'name: new');
      expect(d.where((l) => l.op == DiffOp.remove).length, 1);
      expect(d.where((l) => l.op == DiffOp.add).length, 1);
    });

    test('empty old text makes every new line an add', () {
      final d = computeLineDiff('', 'x\ny');
      expect(d.length, 2);
      expect(d.every((l) => l.op == DiffOp.add), isTrue);
    });

    test('handles CRLF without spurious diffs', () {
      final d = computeLineDiff('a\r\nb', 'a\nb');
      expect(d.every((l) => l.op == DiffOp.context), isTrue);
    });
  });

  group("large input", () {
    test("two different 6000 line texts finish quickly and keep every line", () {
      final a = List.generate(6000, (i) => "old $i").join("\n");
      final b = List.generate(6000, (i) => "new $i").join("\n");
      final watch = Stopwatch()..start();
      final d = computeLineDiff(a, b);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(d.where((l) => l.op == DiffOp.remove).length, 6000);
      expect(d.where((l) => l.op == DiffOp.add).length, 6000);
      expect(d.first.op, DiffOp.remove);
      expect(d.last.newNo, 6000);
    });

    test("a small edit in a large file is still matched line by line", () {
      final a = List.generate(20000, (i) => "line$i").join("\n");
      final d = computeLineDiff(a, a.replaceFirst("line10000\n", "changed\n"));
      expect(d.where((l) => l.op != DiffOp.context).length, 2);
      expect(d.length, 20001);
      expect(d.last.oldNo, 20000);
      expect(d.last.newNo, 20000);
    });
  });

  group("SpecDiffView", () {
    final oldText = List.generate(40, (i) => "line$i").join("\n");
    final newText = oldText.replaceFirst("line20", "line20-changed ${"x" * 300}");

    Future<void> pump(WidgetTester tester, Widget child, {double width = 1440}) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light), home: Scaffold(body: child)));
    }

    testWidgets("an unchanged run expands when clicked", (tester) async {
      await pump(tester, SpecDiffView(oldText: oldText, newText: newText), width: 390);
      expect(find.text("17 unchanged lines"), findsOneWidget);
      expect(find.text("line0"), findsNothing);
      await tester.tap(find.text("17 unchanged lines"));
      await tester.pump();
      expect(find.text("line0"), findsOneWidget);
      expect(find.text("17 unchanged lines"), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("sizes to content in a scrolling parent and follows new text", (tester) async {
      await pump(tester,
          SingleChildScrollView(child: SpecDiffView(oldText: oldText, newText: newText)));
      expect(find.text("+1"), findsOneWidget);
      expect(find.byType(ListView), findsNothing);
      await pump(tester,
          SingleChildScrollView(child: SpecDiffView(oldText: oldText, newText: oldText)));
      expect(find.text("+0"), findsOneWidget);
      expect(find.text("40 unchanged lines"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
