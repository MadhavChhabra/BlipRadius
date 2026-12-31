import 'dart:convert';
import 'dart:io';

/// Prints each failed test as a GitHub error annotation, so the run page names it.
///
///     flutter test --file-reporter json:test-results.json
///     dart tool/report_failed_tests.dart test-results.json
void main(List<String> args) {
  final suites = <int, String>{};
  final tests = <int, ({String name, int suite})>{};
  final output = <int, StringBuffer>{};

  for (final line in File(args.single).readAsLinesSync()) {
    if (!line.startsWith('{')) continue;
    final event = jsonDecode(line) as Map<String, dynamic>;
    final id = event['testID'] as int?;
    switch (event['type']) {
      case 'suite':
        final suite = event['suite'] as Map<String, dynamic>;
        suites[suite['id'] as int] = suite['path'] as String? ?? '';
      case 'testStart':
        final test = event['test'] as Map<String, dynamic>;
        tests[test['id'] as int] =
            (name: test['name'] as String, suite: test['suiteID'] as int);
      case 'print':
        output.putIfAbsent(id!, StringBuffer.new).writeln(event['message']);
      case 'error':
        output.putIfAbsent(id!, StringBuffer.new)
          ..writeln(event['error'])
          ..writeln(event['stackTrace']);
      case 'testDone' when event['result'] != 'success':
        final test = tests[id]!;
        final file = suites[test.suite]!.split(RegExp(r'[/\\]')).last;
        final details = output[id]?.toString() ?? '';
        final short = details.length > 3000 ? '${details.substring(0, 3000)}...' : details;
        stdout.writeln('::error title=Failed test in $file::${_escape('${test.name}\n$short')}');
    }
  }
}

String _escape(String text) =>
    text.replaceAll('%', '%25').replaceAll('\r', '%0D').replaceAll('\n', '%0A');
