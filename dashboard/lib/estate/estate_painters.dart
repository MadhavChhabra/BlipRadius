import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../api.dart';
import '../theme.dart';
import 'estate_layout.dart';

/// Caller to provider. Lines leave the side facing where they are going, so a call that runs
/// against the layers visibly runs backwards.
(Path, Offset, bool) edgePath(Placed from, Placed to) {
  final a = from.rect, b = to.rect;
  final path = Path();
  if (b.left >= a.right) {
    final start = a.centerRight, end = b.centerLeft;
    final bend = math.max((end.dx - start.dx) / 2, 26.0);
    path
      ..moveTo(start.dx, start.dy)
      ..cubicTo(start.dx + bend, start.dy, end.dx - bend, end.dy, end.dx, end.dy);
    return (path, end, true);
  }
  if (b.right <= a.left) {
    final start = a.centerLeft, end = b.centerRight;
    final bend = math.max((start.dx - end.dx) / 2, 26.0);
    path
      ..moveTo(start.dx, start.dy)
      ..cubicTo(start.dx - bend, start.dy, end.dx + bend, end.dy, end.dx, end.dy);
    return (path, end, false);
  }
  // Within a lane, longer hops bow further out so parallel calls stay apart.
  final start = a.centerRight, end = b.centerRight;
  final bow = (18 + (end.dy - start.dy).abs() * 0.09).clamp(18.0, 58.0);
  path
    ..moveTo(start.dx, start.dy)
    ..cubicTo(start.dx + bow, start.dy, end.dx + bow, end.dy, end.dx, end.dy);
  return (path, end, false);
}

Path _dashed(Path source, {double on = 5, double off = 4}) {
  final out = Path();
  for (final metric in source.computeMetrics()) {
    for (double d = 0; d < metric.length; d += on + off) {
      out.addPath(metric.extractPath(d, math.min(d + on, metric.length)), Offset.zero);
    }
  }
  return out;
}

void _arrow(Canvas canvas, Offset tip, bool rightwards, Color color) {
  final s = rightwards ? -1.0 : 1.0;
  canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(tip.dx + s * 7, tip.dy - 4)
        ..lineTo(tip.dx + s * 7, tip.dy + 4)
        ..close(),
      Paint()..color = color);
}

Paint _stroke(Color color, double width) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..color = color;

/// Lanes and every line at rest. Painted once per view and never per frame.
class EstateBasePainter extends CustomPainter {
  final EstateLayout layout;
  final List<GraphEdge> edges;
  final Set<GraphEdge>? onPath;
  final AppPalette c;
  EstateBasePainter(
      {required this.layout, required this.edges, required this.onPath, required this.c});

  @override
  void paint(Canvas canvas, Size size) {
    final lane = Paint()..color = Color.lerp(c.canvas, c.surface, c.isDark ? 0.42 : 0.6)!;
    for (final l in layout.lanes) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(l.rect, const Radius.circular(AppRadius.panel)), lane);
    }
    // Past a few hundred lines the dashes cannot be told apart, and they are slow to draw.
    final dash = edges.length <= 320;
    final path = onPath;
    for (final breaking in const [false, true]) {
      for (final e in edges) {
        if ((e.risk == 'breaking') != breaking) continue;
        if (path != null && path.contains(e)) continue;
        final from = layout.nodes[e.from], to = layout.nodes[e.to];
        if (from == null || to == null) continue;
        final (line, tip, right) = edgePath(from, to);
        if (path != null) {
          canvas.drawPath(line, _stroke(c.line.withOpacity(0.7), 1));
          continue;
        }
        final color = breaking ? c.breaking : (e.risk == 'safe' ? c.safe : c.lineStrong);
        canvas.drawPath(dash && !e.endpointLevel ? _dashed(line) : line,
            _stroke(color, breaking ? 1.8 : 1.2));
        if (breaking) _arrow(canvas, tip, right, color);
      }
    }
  }

  @override
  bool shouldRepaint(covariant EstateBasePainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.c != c ||
      !listEquals(oldDelegate.edges, edges) ||
      !identical(oldDelegate.onPath, onPath);
}

/// Lights up the lines of whatever the pointer is over.
class HoverPainter extends CustomPainter {
  final ValueNotifier<String?> hovered;
  final EstateLayout layout;
  final List<GraphEdge> edges;
  final AppPalette c;
  HoverPainter(
      {required this.hovered, required this.layout, required this.edges, required this.c})
      : super(repaint: hovered);

  @override
  void paint(Canvas canvas, Size size) {
    final id = hovered.value;
    if (id == null) return;
    for (final e in edges) {
      if (e.from != id && e.to != id) continue;
      final from = layout.nodes[e.from], to = layout.nodes[e.to];
      if (from == null || to == null) continue;
      final (line, tip, right) = edgePath(from, to);
      final color = e.risk == 'breaking' ? c.breaking : c.accent;
      canvas.drawPath(e.endpointLevel ? line : _dashed(line), _stroke(color, 2));
      _arrow(canvas, tip, right, color);
    }
  }

  @override
  bool shouldRepaint(covariant HoverPainter oldDelegate) =>
      oldDelegate.layout != layout || oldDelegate.c != c || !listEquals(oldDelegate.edges, edges);
}

/// When each part of a blast radius lights up, following the ripple outwards.
class BlastTiming {
  final Map<String, double> litAt;
  final double radius;
  final Offset origin;
  const BlastTiming._(this.litAt, this.radius, this.origin);

  static const start = 0.06;
  static const travel = 0.72;

  factory BlastTiming.of(EstateLayout layout, BlastPath path) {
    final origin = layout.nodes[path.root]?.centre ?? Offset.zero;
    final distance = <String, double>{
      for (final id in path.steps.keys)
        if (layout.nodes[id] != null) id: (layout.nodes[id]!.centre - origin).distance,
    };
    final radius = math.max(distance.values.fold<double>(0, math.max), 240.0);
    final byStep = path.steps.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    final stepFloor = <int, double>{0: 0};
    final lit = <String, double>{};
    for (final e in byStep) {
      final reached = start + travel * (distance[e.key] ?? 0) / radius;
      final floor = (stepFloor[e.value - 1] ?? 0) + (e.value == 0 ? 0 : 0.06);
      final at = math.max(reached, floor).clamp(0.0, 0.86);
      lit[e.key] = e.value == 0 ? 0 : at;
      stepFloor[e.value] = math.min(stepFloor[e.value] ?? 1, lit[e.key]!);
    }
    return BlastTiming._(lit, radius, origin);
  }
}

/// Rings spreading from the picked API, with its lines drawn behind them.
class BlastPainter extends CustomPainter {
  final Animation<double> reveal;
  final EstateLayout layout;
  final BlastPath path;
  final BlastTiming timing;
  final AppPalette c;
  BlastPainter(
      {required this.reveal,
      required this.layout,
      required this.path,
      required this.timing,
      required this.c})
      : super(repaint: reveal);

  @override
  void paint(Canvas canvas, Size size) {
    final now = reveal.value;
    final travelled = (now - BlastTiming.start) / BlastTiming.travel;

    for (final (i, r) in const [150.0, 290.0, 450.0].indexed) {
      final shown = ((travelled * timing.radius - r) / 80).clamp(0.0, 1.0);
      final settled = now >= 1 ? 1.0 : shown;
      if (settled > 0) {
        canvas.drawCircle(timing.origin, r,
            _stroke(c.accent.withOpacity((c.isDark ? 0.2 : 0.16) * (1 - i * 0.27) * settled), 1.2));
      }
    }
    if (now < 1 && travelled > 0) {
      for (final (i, lag) in const [0.0, 46.0, 104.0].indexed) {
        final r = travelled * timing.radius * 1.12 - lag;
        if (r <= 0) continue;
        canvas.drawCircle(timing.origin, r,
            _stroke(c.accent.withOpacity((0.55 - i * 0.17) * (1 - now)), 3 - i * 0.8));
      }
    }

    for (final e in path.edges) {
      final from = layout.nodes[e.from], to = layout.nodes[e.to];
      if (from == null || to == null) continue;
      final a = timing.litAt[e.from] ?? 0, b = timing.litAt[e.to] ?? 0;
      final begin = math.min(a, b);
      final end = math.max(math.max(a, b), begin + 0.1);
      final drawn = now >= 1 ? 1.0 : ((now - begin) / (end - begin)).clamp(0.0, 1.0);
      if (drawn <= 0) continue;

      final (line, tip, right) = edgePath(from, to);
      final confirmed = e.fieldLevel;
      final color = e.risk == 'breaking' ? c.breaking : (confirmed ? c.accent : c.unknown);
      final outward = drawn >= 1 ? line : _part(line, drawn, fromStart: a <= b);
      canvas.drawPath(confirmed ? outward : _dashed(outward),
          _stroke(color, e.risk == 'breaking' ? 2.2 : 1.8));
      if (drawn >= 1 || (b < a)) _arrow(canvas, tip, right, color);
    }
  }

  static Path _part(Path source, double t, {required bool fromStart}) {
    final out = Path();
    for (final m in source.computeMetrics()) {
      out.addPath(
          fromStart
              ? m.extractPath(0, m.length * t)
              : m.extractPath(m.length * (1 - t), m.length),
          Offset.zero);
    }
    return out;
  }

  @override
  bool shouldRepaint(covariant BlastPainter oldDelegate) =>
      oldDelegate.layout != layout || oldDelegate.path != path || oldDelegate.c != c;
}

/// When zoomed out, an API is drawn as a plate: same place, layer and verdict, no widget.
class PlatePainter extends CustomPainter {
  final List<Placed> nodes;
  final Set<String> breaking;
  final BlastPath? path;
  final AppPalette c;
  final String Function(GraphNode) describe;
  final ValueChanged<String> onTap;
  PlatePainter(
      {required this.nodes,
      required this.breaking,
      required this.path,
      required this.c,
      required this.describe,
      required this.onTap});

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in nodes) {
      final lit = path == null || path!.steps.containsKey(p.node.id);
      final root = path?.root == p.node.id;
      final box = RRect.fromRectAndRadius(p.rect, const Radius.circular(AppRadius.node));
      canvas.drawRRect(box, Paint()..color = lit ? c.surface : c.surface.withOpacity(0.35));
      canvas.drawRRect(
          box,
          _stroke(
              root
                  ? c.accent
                  : (breaking.contains(p.node.id) ? c.breaking : c.lineStrong)
                      .withOpacity(lit ? 1 : 0.3),
              root ? 4 : (breaking.contains(p.node.id) ? 2.5 : 1)));
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(p.x + 12, p.y + 16, 24, 24), const Radius.circular(6)),
          Paint()..color = c.layer(p.node.layer).withOpacity(lit ? 1 : 0.25));
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(p.x + 48, p.y + 23, 116, 10), const Radius.circular(5)),
          Paint()..color = c.textDisabled.withOpacity(lit ? 0.55 : 0.2));
    }
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (_) => [
        for (final p in nodes)
          CustomPainterSemantics(
            rect: p.rect,
            properties: SemanticsProperties(
              label: describe(p.node),
              button: true,
              textDirection: TextDirection.ltr,
              onTap: () => onTap(p.node.id),
            ),
          ),
      ];

  @override
  bool shouldRepaint(covariant PlatePainter oldDelegate) =>
      !listEquals(oldDelegate.nodes, nodes) || oldDelegate.path != path || oldDelegate.c != c || oldDelegate.breaking != breaking;
}
