import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets.dart';

enum DiffOp { context, add, remove }

class DiffLine {
  final DiffOp op;
  final String text;
  final int? oldNo;
  final int? newNo;
  const DiffLine(this.op, this.text, this.oldNo, this.newNo);
}

const _maxCells = 4000000;

/// Line diff using the longest common subsequence.
List<DiffLine> computeLineDiff(String oldText, String newText) => _diff(oldText, newText).$1;

/// The flag is true when the changed region was too big to match and is shown as a block swap.
(List<DiffLine>, bool) _diff(String oldText, String newText) {
  final a = _splitLines(oldText);
  final b = _splitLines(newText);

  var head = 0;
  while (head < a.length && head < b.length && a[head] == b[head]) {
    head++;
  }
  var tail = 0;
  while (tail < a.length - head &&
      tail < b.length - head &&
      a[a.length - 1 - tail] == b[b.length - 1 - tail]) {
    tail++;
  }
  final m = a.length - head - tail;
  final n = b.length - head - tail;
  final tooBig = m * n > _maxCells;

  final out = <DiffLine>[
    for (var k = 0; k < head; k++) DiffLine(DiffOp.context, a[k], k + 1, k + 1),
  ];
  var i = 0, j = 0;
  if (!tooBig && m > 0 && n > 0) {
    // With m * n capped, no common subsequence can exceed 2000, so 16 bits are enough.
    final lcs = List.generate(m + 1, (_) => Uint16List(n + 1), growable: false);
    for (var x = m - 1; x >= 0; x--) {
      final row = lcs[x], below = lcs[x + 1], line = a[head + x];
      for (var y = n - 1; y >= 0; y--) {
        row[y] = line == b[head + y] ? below[y + 1] + 1 : math.max(below[y], row[y + 1]);
      }
    }
    while (i < m && j < n) {
      if (a[head + i] == b[head + j]) {
        out.add(DiffLine(DiffOp.context, a[head + i], head + i + 1, head + j + 1));
        i++;
        j++;
      } else if (lcs[i + 1][j] >= lcs[i][j + 1]) {
        out.add(DiffLine(DiffOp.remove, a[head + i], head + i + 1, null));
        i++;
      } else {
        out.add(DiffLine(DiffOp.add, b[head + j], null, head + j + 1));
        j++;
      }
    }
  }
  for (; i < m; i++) {
    out.add(DiffLine(DiffOp.remove, a[head + i], head + i + 1, null));
  }
  for (; j < n; j++) {
    out.add(DiffLine(DiffOp.add, b[head + j], null, head + j + 1));
  }
  for (var k = tail; k > 0; k--) {
    out.add(DiffLine(DiffOp.context, a[a.length - k], a.length - k + 1, b.length - k + 1));
  }
  return (out, tooBig);
}

List<String> _splitLines(String s) {
  if (s.isEmpty) return const [];
  return s.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
}

List<bool> _nearChange(List<DiffLine> lines, int pad) {
  final keep = List<bool>.filled(lines.length, false);
  for (var k = 0; k < lines.length; k++) {
    if (lines[k].op != DiffOp.context) {
      for (var d = -pad; d <= pad; d++) {
        final idx = k + d;
        if (idx >= 0 && idx < lines.length) keep[idx] = true;
      }
    }
  }
  return keep;
}

class _Gap {
  final int start, end;
  const _Gap(this.start, this.end);
}

/// Fills a bounded height with its own virtualised list; in an unbounded one it sizes to content.
class SpecDiffView extends StatefulWidget {
  final String oldText;
  final String newText;
  final bool collapse;
  const SpecDiffView(
      {super.key, required this.oldText, required this.newText, this.collapse = true});

  @override
  State<SpecDiffView> createState() => _SpecDiffViewState();
}

class _SpecDiffViewState extends State<SpecDiffView> {
  List<DiffLine> _lines = const [];
  List<Object> _rows = const [];
  final Set<int> _expanded = {};
  int _added = 0, _removed = 0;
  int _digits = 1;
  bool _tooBig = false;

  @override
  void initState() {
    super.initState();
    _compute();
  }

  @override
  void didUpdateWidget(covariant SpecDiffView old) {
    super.didUpdateWidget(old);
    if (old.oldText != widget.oldText ||
        old.newText != widget.newText ||
        old.collapse != widget.collapse) {
      _expanded.clear();
      _compute();
    }
  }

  void _compute() {
    final (lines, tooBig) = _diff(widget.oldText, widget.newText);
    _lines = lines;
    _tooBig = tooBig;
    _added = lines.where((l) => l.op == DiffOp.add).length;
    _removed = lines.where((l) => l.op == DiffOp.remove).length;
    _digits = '${math.max(lines.length, 1)}'.length;
    _layout();
  }

  void _layout() {
    if (!widget.collapse) {
      _rows = _lines;
      return;
    }
    final keep = _nearChange(_lines, 3);
    final rows = <Object>[];
    var k = 0;
    while (k < _lines.length) {
      if (keep[k]) {
        rows.add(_lines[k++]);
        continue;
      }
      var end = k;
      while (end < _lines.length && !keep[end]) {
        end++;
      }
      if (_expanded.contains(k)) {
        rows.addAll(_lines.getRange(k, end));
      } else {
        rows.add(_Gap(k, end));
      }
      k = end;
    }
    _rows = rows;
  }

  @override
  Widget build(BuildContext context) {
    final header = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Tag('+$_added', tone: Tone.safe, mono: true),
        Tag('-$_removed', tone: Tone.breaking, mono: true),
        Text(_tooBig ? 'Too large to match. Old lines first, then new.' : 'Line by line',
            style: context.t.caption),
      ],
    );
    return LayoutBuilder(builder: (context, box) {
      final bounded = box.hasBoundedHeight;
      final well = Container(
        decoration: BoxDecoration(
          color: context.c.inset,
          border: Border.all(color: context.c.line),
          borderRadius: BorderRadius.circular(AppRadius.control + 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: SelectionArea(
          child: bounded
              ? ListView.builder(
                  itemCount: _rows.length,
                  itemBuilder: (context, i) => _row(context, _rows[i]),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final r in _rows) _row(context, r)],
                ),
        ),
      );
      return Column(
        mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 8),
          bounded ? Expanded(child: well) : well,
        ],
      );
    });
  }

  Widget _row(BuildContext context, Object row) {
    final c = context.c;
    if (row is _Gap) {
      final n = row.end - row.start;
      return SelectionContainer.disabled(
        child: Tappable(
          tooltip: 'Show these lines',
          radius: 0,
          onTap: () => setState(() {
            _expanded.add(row.start);
            _layout();
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Text('$n unchanged ${n == 1 ? 'line' : 'lines'}',
                textAlign: TextAlign.center, style: context.t.caption),
          ),
        ),
      );
    }
    final line = row as DiffLine;
    final (bg, sign, signColor) = switch (line.op) {
      DiffOp.add => (c.safeSoft, '+', c.safe),
      DiffOp.remove => (c.breakingSoft, '-', c.breaking),
      DiffOp.context => (Colors.transparent, ' ', c.textMuted),
    };
    Widget number(int? n) => SizedBox(
          width: _digits * 7.5 + 4,
          child: Text(n?.toString() ?? '', textAlign: TextAlign.right, style: context.t.monoSmall),
        );
    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SelectionContainer.disabled(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            number(line.oldNo),
            const SizedBox(width: 6),
            number(line.newNo),
            const SizedBox(width: 8),
            SizedBox(
              width: 12,
              child: Text(sign,
                  style: context.t.monoSmall
                      .copyWith(color: signColor, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
        Expanded(
          child: Text(line.text, style: context.t.monoSmall.copyWith(color: c.text)),
        ),
      ]),
    );
  }
}
