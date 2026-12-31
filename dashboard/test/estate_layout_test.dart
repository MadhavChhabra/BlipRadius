import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/api.dart';
import 'package:apiguard_dashboard/estate/estate_layout.dart';

import 'support/big_estate.dart';

GraphNode _node(String id, String layer, [int callers = 0]) =>
    GraphNode(id, id, layer, true, 0, callers, null, const []);

/// [from] calls [to].
GraphEdge _edge(String from, String to) =>
    GraphEdge(from, to, '', 'none', const [], false, false);

GraphDto _graph(List<GraphNode> nodes, [List<GraphEdge> edges = const []]) =>
    GraphDto(nodes, edges, const GraphCoverage(0, 0, 0));

GraphDto _calls(List<String> ids, List<String> calls) => _graph(
    [for (final id in ids) _node(id, 'PROCESS')],
    [for (final c in calls) _edge(c.split('>')[0], c.split('>')[1])]);

GraphDto _small() => _graph([
      _node('web', 'APP'),
      _node('exp-a', 'EXPERIENCE', 1),
      _node('exp-b', 'EXPERIENCE', 1),
      _node('proc', 'PROCESS', 2),
      _node('sys', 'SYSTEM', 1),
      _node('erp', 'BACKEND', 1),
      _node('odd', 'MYSTERY'),
    ], [
      _edge('web', 'exp-a'),
      _edge('web', 'exp-b'),
      _edge('exp-a', 'proc'),
      _edge('exp-b', 'proc'),
      _edge('proc', 'sys'),
      _edge('sys', 'erp'),
    ]);

GraphDto _big() => GraphDto.fromJson(jsonDecode(bigEstateJson(apis: 1000)));

EstateLayout _layout(GraphDto g, {double? aspect, bool Function(GraphNode)? shown}) =>
    EstateLayout.of(g, shown ?? (_) => true, aspect: aspect);

void _expectNoOverlap(EstateLayout l) {
  final rects = l.nodes.values.toList()..sort((a, b) => a.x.compareTo(b.x));
  for (var i = 0; i < rects.length; i++) {
    for (var j = i + 1; j < rects.length && rects[j].x < rects[i].x + Placed.width; j++) {
      expect(rects[i].rect.overlaps(rects[j].rect), isFalse,
          reason: '${rects[i].node.id} overlaps ${rects[j].node.id}');
    }
  }
}

void _expectInLanes(EstateLayout l) {
  final lanes = {for (final lane in l.lanes) lane.layer: lane};
  for (final p in l.nodes.values) {
    final layer = EstateLayout.layers.contains(p.node.layer) ? p.node.layer : 'UNKNOWN';
    final r = lanes[layer]!.rect;
    expect(r.left <= p.rect.left && r.right >= p.rect.right, isTrue,
        reason: '${p.node.id} sticks out of the $layer lane sideways');
    expect(r.top <= p.rect.top && r.bottom >= p.rect.bottom, isTrue,
        reason: '${p.node.id} sticks out of the $layer lane vertically');
    expect(p.rect.right <= l.size.width && p.rect.bottom <= l.size.height, isTrue);
  }
  for (final lane in l.lanes) {
    expect(lane.count,
        l.nodes.values.where((p) => lane.rect.contains(p.centre)).length);
  }
}

void main() {
  group('layout', () {
    test('an app that calls something comes before unconnected ones', () {
      final l = _layout(_graph([
        for (var i = 0; i < 9; i++) _node('a-idle-$i', 'APP'),
        GraphNode('z-busy', 'z-busy', 'APP', false, 2, 0, null, const []),
      ]));
      final first = l.nodes.values.reduce((a, b) => a.y <= b.y ? a : b);
      expect(first.node.id, 'z-busy');
    });

    test('no two cards overlap and every card sits inside its lane', () {
      for (final aspect in [null, 0.5, 1.6]) {
        for (final g in [_small(), _big()]) {
          final l = _layout(g, aspect: aspect);
          expect(l.nodes.length, g.nodes.length);
          _expectNoOverlap(l);
          _expectInLanes(l);
          for (var i = 1; i < l.lanes.length; i++) {
            expect(l.lanes[i].rect.left, greaterThan(l.lanes[i - 1].rect.right));
          }
        }
      }
    });

    test('a layer too tall for one column wraps', () {
      final l = _layout(_big());
      expect(l.nodes.values.where((p) => p.node.layer == 'SYSTEM').map((p) => p.x).toSet().length,
          greaterThan(1));
    });

    test('the same estate lands in the same places whatever order the nodes arrive in', () {
      Map<String, (double, double)> positions(GraphDto g) =>
          {for (final p in _layout(g).nodes.values) p.node.id: (p.x, p.y)};
      for (final g in [_small(), _big()]) {
        final shuffled =
            GraphDto(g.nodes.reversed.toList()..shuffle(), g.edges, g.coverage);
        expect(positions(shuffled), positions(g));
        expect(positions(g), positions(g));
      }
    });

    test('an unknown layer gets its own lane', () {
      final l = _layout(_small());
      expect([for (final lane in l.lanes) lane.layer],
          ['APP', 'EXPERIENCE', 'PROCESS', 'SYSTEM', 'BACKEND', 'UNKNOWN']);
      expect(l.lanes.last.rect.contains(l.nodes['odd']!.centre), isTrue);
    });

    test('hidden nodes are left out, and so is a lane with nothing in it', () {
      final l = _layout(_small(), shown: (n) => n.layer != 'SYSTEM' && n.id != 'exp-a');
      expect(l.nodes.keys, isNot(contains('sys')));
      expect(l.nodes.keys, isNot(contains('exp-a')));
      expect(l.nodes.length, 5);
      expect([for (final lane in l.lanes) lane.layer], isNot(contains('SYSTEM')));
    });
  });

  group('blast path', () {
    const down = FocusDirection.downstream, up = FocusDirection.upstream;
    const both = FocusDirection.both;
    Set<String> pairs(BlastPath p) => {for (final e in p.edges) '${e.from}>${e.to}'};

    test('a chain counts each step', () {
      final g = _calls(['a', 'b', 'c', 'd'], ['a>b', 'b>c', 'c>d']);
      final p = BlastPath.trace(g, 'd', down);
      expect(p.steps, {'d': 0, 'c': 1, 'b': 2, 'a': 3});
      expect(p.furthest, 3);
      expect(p.reached, 3);
      expect(pairs(p), {'a>b', 'b>c', 'c>d'});
    });

    test('a diamond keeps both edges and the shortest distance', () {
      final g = _calls(['top', 'l', 'r', 'mid', 'root'],
          ['l>root', 'r>mid', 'mid>root', 'top>l', 'top>r']);
      final p = BlastPath.trace(g, 'root', down);
      expect(p.steps['top'], 2, reason: 'two steps through l, three through r and mid');
      expect(p.furthest, 2);
      expect(pairs(p), containsAll(['top>l', 'top>r']));
    });

    test('a cycle terminates', () {
      final g = _calls(['a', 'b', 'c'], ['a>b', 'b>c', 'c>a']);
      for (final d in FocusDirection.values) {
        final p = BlastPath.trace(g, 'a', d);
        expect(p.steps['a'], 0);
        expect(p.reached, 2);
        expect(p.edges.length, 3);
      }
    });

    test('upstream, downstream and both, without the siblings of neighbours', () {
      // root's caller also calls "cousin"; root's dependency is also called by "other".
      final g = _calls(['caller', 'root', 'dep', 'cousin', 'other'],
          ['caller>root', 'root>dep', 'caller>cousin', 'other>dep']);
      final callers = BlastPath.trace(g, 'root', down);
      final calls = BlastPath.trace(g, 'root', up);
      final all = BlastPath.trace(g, 'root', both);

      expect(callers.steps.keys, unorderedEquals(['root', 'caller']));
      expect(calls.steps.keys, unorderedEquals(['root', 'dep']));
      expect(all.steps.keys.toSet(), {...callers.steps.keys, ...calls.steps.keys});
      expect(pairs(all), pairs(callers).union(pairs(calls)));
    });

    test('a node with no edges reaches nothing', () {
      final g = _calls(['alone', 'a', 'b'], ['a>b']);
      for (final d in FocusDirection.values) {
        final p = BlastPath.trace(g, 'alone', d);
        expect(p.reached, 0);
        expect(p.furthest, 0);
        expect(p.edges, isEmpty);
      }
    });
  });
}
