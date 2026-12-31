import 'dart:math' as math;
import 'dart:ui';

import '../api.dart';

/// One API or app at its place on the map.
class Placed {
  static const width = 196.0;
  static const height = 56.0;

  final GraphNode node;
  final double x;
  final double y;
  const Placed(this.node, this.x, this.y);

  Rect get rect => Rect.fromLTWH(x, y, width, height);
  Offset get centre => Offset(x + width / 2, y + height / 2);
}

/// A lane holding one API-led layer.
class Lane {
  final String layer;
  final Rect rect;
  final int count;
  const Lane(this.layer, this.rect, this.count);
}

/// Where everything sits: a lane per layer, callers on the left and systems of record on the right.
///
/// A layer too tall for its lane wraps into more columns, so a large estate stays roughly
/// window-shaped.
class EstateLayout {
  static const layers = ['APP', 'EXPERIENCE', 'PROCESS', 'SYSTEM', 'BACKEND'];
  static const _pitch = 72.0;
  static const _loosePitch = 100.0;
  static const _lanePad = 10.0;
  static const _laneGap = 40.0;
  static const _columnGap = 28.0;
  static const _header = 44.0;
  static const _margin = 8.0;

  final Map<String, Placed> nodes;
  final List<Lane> lanes;
  final Size size;
  const EstateLayout._(this.nodes, this.lanes, this.size);

  static int _rowsFor(int total) => math.sqrt(1.8 * total).ceil().clamp(12, 60);

  /// Rows spread out towards [aspect], the shape of the window, when there is height to spare.
  factory EstateLayout.of(GraphDto graph, bool Function(GraphNode) shown, {double? aspect}) {
    final byLayer = <String, List<GraphNode>>{for (final l in layers) l: [], 'UNKNOWN': []};
    int total = 0;
    for (final n in graph.nodes) {
      if (!shown(n)) continue;
      total++;
      (byLayer[n.layer] ?? byLayer['UNKNOWN']!).add(n);
    }
    final groups = [
      for (final e in byLayer.entries)
        if (e.value.isNotEmpty) (e.key, e.value),
    ];
    for (final (_, members) in groups) {
      // List.sort is not stable, so the id breaks ties or the map would reshuffle on every load.
      members.sort((a, b) {
        final byConsumers = b.dependedOnBy.compareTo(a.dependedOnBy);
        if (byConsumers != 0) return byConsumers;
        // Apps have no consumers, so what they call decides, and unconnected ones come last.
        final byCalls = b.dependsOn.compareTo(a.dependsOn);
        return byCalls != 0 ? byCalls : a.id.compareTo(b.id);
      });
    }

    final rows = _rowsFor(total);
    if (groups.every((g) => g.$2.length <= rows)) {
      _untangle([for (final g in groups) g.$2], graph.edges);
    }

    final tallest = groups.fold<int>(1, (m, g) => math.max(m, math.min(g.$2.length, rows)));
    double width = 2 * _margin - _laneGap;
    for (final (_, members) in groups) {
      final columns = (members.length / rows).ceil();
      width += columns * Placed.width + (columns - 1) * _columnGap + 2 * _lanePad + _laneGap;
    }
    final pitch = aspect == null
        ? _pitch
        : ((width / aspect - 2 * _margin - _header - _lanePad) / tallest)
            .clamp(_pitch, _loosePitch);
    final height = _header + tallest * pitch + _lanePad;
    final placed = <String, Placed>{};
    final lanes = <Lane>[];
    double x = _margin;
    for (final (layer, members) in groups) {
      final columns = (members.length / rows).ceil();
      final width = columns * Placed.width + (columns - 1) * _columnGap + 2 * _lanePad;
      final offset = columns == 1 ? (tallest - members.length) * pitch / 2 : 0.0;
      for (int k = 0; k < members.length; k++) {
        placed[members[k].id] = Placed(
          members[k],
          x + _lanePad + (k ~/ rows) * (Placed.width + _columnGap),
          _margin + _header + offset + (k % rows) * pitch + (pitch - Placed.height) / 2,
        );
      }
      lanes.add(Lane(layer, Rect.fromLTWH(x, _margin, width, height), members.length));
      x += width + _laneGap;
    }
    return EstateLayout._(
        placed, lanes, Size(math.max(x - _laneGap + _margin, 1), height + 2 * _margin));
  }

  /// Pulls each API towards the ones it talks to, so lines cross as little as possible.
  static void _untangle(List<List<GraphNode>> lanes, List<GraphEdge> edges) {
    final neighbours = <String, List<String>>{};
    for (final e in edges) {
      (neighbours[e.from] ??= []).add(e.to);
      (neighbours[e.to] ??= []).add(e.from);
    }
    final row = <String, double>{};
    final laneOf = <String, int>{};
    void number(int lane) {
      final members = lanes[lane];
      for (int i = 0; i < members.length; i++) {
        row[members[i].id] = i - (members.length - 1) / 2;
        laneOf[members[i].id] = lane;
      }
    }

    for (int l = 0; l < lanes.length; l++) {
      number(l);
    }
    for (int sweep = 0; sweep < 6; sweep++) {
      final forward = sweep.isEven;
      for (int k = 0; k < lanes.length; k++) {
        final l = forward ? k : lanes.length - 1 - k;
        final want = <String, double>{};
        for (final n in lanes[l]) {
          double sum = 0;
          int count = 0;
          for (final id in neighbours[n.id] ?? const <String>[]) {
            if (laneOf[id] == null || laneOf[id] == l) continue;
            sum += row[id]!;
            count++;
          }
          want[n.id] = count == 0 ? row[n.id]! : sum / count;
        }
        final before = {for (final n in lanes[l]) n.id: row[n.id]!};
        lanes[l].sort((a, b) {
          final byWant = want[a.id]!.compareTo(want[b.id]!);
          return byWant != 0 ? byWant : before[a.id]!.compareTo(before[b.id]!);
        });
        number(l);
      }
    }
  }
}

/// Which way a blast radius is traced from the API in focus.
enum FocusDirection {
  downstream('Affects'),
  upstream('Depends on'),
  both('Both');

  final String label;
  const FocusDirection(this.label);
}

/// Everything reachable from one API, and how many steps away each part is.
class BlastPath {
  final String root;
  final Map<String, int> steps;
  final List<GraphEdge> edges;
  final int furthest;
  BlastPath._(this.root, this.steps, this.edges)
      : furthest = steps.values.fold(0, math.max);

  /// How many APIs and apps are reached, not counting the start.
  int get reached => steps.length - 1;

  List<String> at(bool Function(int step) test) => [
        for (final e in steps.entries)
          if (e.value > 0 && test(e.value)) e.key,
      ];

  factory BlastPath.trace(GraphDto graph, String root, FocusDirection direction) {
    final into = <String, List<GraphEdge>>{};
    final outOf = <String, List<GraphEdge>>{};
    for (final e in graph.edges) {
      (into[e.to] ??= []).add(e);
      (outOf[e.from] ??= []).add(e);
    }
    final steps = <String, int>{root: 0};
    final edges = <GraphEdge>{};

    // Each way is walked on its own. Mixing them would reach every sibling of every neighbour.
    void walk(Map<String, List<GraphEdge>> from, String Function(GraphEdge) other) {
      final seen = {root};
      var frontier = [root];
      for (int step = 1; frontier.isNotEmpty; step++) {
        final next = <String>[];
        for (final id in frontier) {
          for (final e in from[id] ?? const <GraphEdge>[]) {
            edges.add(e);
            final to = other(e);
            if (!seen.add(to)) continue;
            steps[to] = math.min(steps[to] ?? step, step);
            next.add(to);
          }
        }
        frontier = next;
      }
    }

    if (direction != FocusDirection.upstream) walk(into, (e) => e.from);
    if (direction != FocusDirection.downstream) walk(outOf, (e) => e.to);
    return BlastPath._(root, steps, edges.toList());
  }
}
