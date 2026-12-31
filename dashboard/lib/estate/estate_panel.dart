import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api.dart';
import '../pins.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/connection_row.dart';
import '../widgets/skeleton.dart';
import 'estate_layout.dart';

const _side = EdgeInsets.symmetric(horizontal: 18);

/// Beside the map when nothing is in focus: an API picker and what needs attention.
class OverviewPanel extends StatelessWidget {
  final GraphDto graph;
  final Future<List<InsightFinding>> insights;
  final VoidCallback onRetryInsights;
  final ValueChanged<String> onFocus;
  final VoidCallback onShowBreaking;
  final VoidCallback onSeen;

  /// Set when a refresh failed and the estate on screen is the last one that loaded.
  final Object? refreshError;
  final VoidCallback onRefresh;

  /// Set when a link named an API this estate does not have.
  final String? missing;

  const OverviewPanel({
    super.key,
    required this.graph,
    required this.insights,
    required this.onRetryInsights,
    required this.onFocus,
    required this.onShowBreaking,
    required this.onSeen,
    required this.onRefresh,
    this.refreshError,
    this.missing,
  });

  @override
  Widget build(BuildContext context) {
    final ids = [
      for (final n in graph.nodes)
        if (n.api) n.id,
    ];
    final delta = EstateDelta.since(ids);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 18, bottom: 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (refreshError != null)
          Padding(
            padding: _side.copyWith(bottom: 16),
            child: InlineError(error: refreshError!, onRetry: onRefresh),
          ),
        if (missing != null)
          Padding(
            padding: _side.copyWith(bottom: 16),
            child: Callout(
              tone: Tone.unknown,
              title: '$missing is not in this estate',
              message: 'It may have been renamed or removed since this link was shared. '
                  'Search for it below, or sync your sources.',
            ),
          ),
        _Finder(graph: graph, onFocus: onFocus),
        const _Rule(),
        _Health(graph: graph, onShowBreaking: onShowBreaking),
        FutureBuilder<List<InsightFinding>>(
          future: insights,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                  padding: EdgeInsets.only(top: 18),
                  child: SkeletonList(rows: 3, padding: _side));
            }
            if (snap.hasError) {
              return Column(children: [
                const _Rule(),
                Padding(
                    padding: _side,
                    child: InlineError(error: snap.error!, onRetry: onRetryInsights)),
              ]);
            }
            final findings = snap.data!;
            if (findings.isEmpty) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _Rule(),
              _Findings(findings: findings, graph: graph, onFocus: onFocus),
            ]);
          },
        ),
        if (!delta.isEmpty) ...[
          const _Rule(),
          _Delta(
            delta: delta,
            onFocus: onFocus,
            onSeen: () {
              EstateDelta.remember(ids);
              onSeen();
            },
          ),
        ],
      ]),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule();
  @override
  Widget build(BuildContext context) =>
      const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Divider());
}

/// A row naming one API: layer, name, and one fact about it.
class ApiRow extends StatelessWidget {
  final GraphNode? node;
  final String name;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  const ApiRow(
      {super.key, required this.name, this.node, this.detail, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Tappable(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(children: [
              LayerMark(node?.layer ?? 'UNKNOWN'),
              const SizedBox(width: 10),
              Expanded(
                child: Text(name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.label),
              ),
              if (detail != null) ...[
                const SizedBox(width: 8),
                Text(detail!, style: context.t.caption),
              ],
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ]),
          ),
        ),
      );
}

class _Finder extends StatefulWidget {
  final GraphDto graph;
  final ValueChanged<String> onFocus;
  const _Finder({required this.graph, required this.onFocus});

  @override
  State<_Finder> createState() => _FinderState();
}

class _FinderState extends State<_Finder> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<GraphNode> _matches(String q) {
    final hits = [
      for (final n in widget.graph.nodes)
        if (n.label.toLowerCase().contains(q)) n,
    ];
    hits.sort((a, b) {
      final starts = (b.label.toLowerCase().startsWith(q) ? 1 : 0) -
          (a.label.toLowerCase().startsWith(q) ? 1 : 0);
      if (starts != 0) return starts;
      final byUse = b.dependedOnBy.compareTo(a.dependedOnBy);
      return byUse != 0 ? byUse : a.id.compareTo(b.id);
    });
    return hits;
  }

  void _pick(String id) {
    _query.clear();
    widget.onFocus(id);
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.text.trim().toLowerCase();
    final hits = q.isEmpty ? const <GraphNode>[] : _matches(q);
    final byId = {for (final n in widget.graph.nodes) n.id: n};
    final pinned = [
      for (final id in Pins.instance.pinned)
        if (byId[id] != null) byId[id]!,
    ];
    final busiest = widget.graph.nodes.where((n) => n.api && n.dependedOnBy > 0).toList()
      ..sort((a, b) {
        final byUse = b.dependedOnBy.compareTo(a.dependedOnBy);
        return byUse != 0 ? byUse : a.id.compareTo(b.id);
      });
    final quick = pinned.isNotEmpty ? pinned : busiest.take(4).toList();

    Widget row(GraphNode n) => ApiRow(
          node: n,
          name: n.label,
          detail: n.dependedOnBy > 0
              ? '${n.dependedOnBy} consumer${n.dependedOnBy == 1 ? '' : 's'}'
              : null,
          onTap: () => _pick(n.id),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: _side,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
              header: true,
              child: Text('Which API are you changing?', style: context.t.section)),
          const SizedBox(height: 3),
          Text('Pick it to see who breaks and who to tell.', style: context.t.small),
          const SizedBox(height: 12),
          FilterField(
            controller: _query,
            hint: 'Find an API',
            onChanged: () => setState(() {}),
            onSubmitted: () {
              if (hits.isNotEmpty) _pick(hits.first.id);
            },
          ),
        ]),
      ),
      const SizedBox(height: 10),
      if (q.isEmpty) ...[
        if (quick.isNotEmpty)
          Padding(
            padding: _side.copyWith(bottom: 2),
            child: Text(pinned.isNotEmpty ? 'Pinned' : 'Most depended on',
                style: context.t.caption),
          ),
        for (final n in quick) row(n),
      ] else if (hits.isEmpty)
        Padding(
          padding: _side.copyWith(top: 4),
          child: Text('Nothing here matches “${_query.text.trim()}”.', style: context.t.small),
        )
      else ...[
        for (final n in hits.take(8)) row(n),
        if (hits.length > 8)
          Padding(
            padding: _side.copyWith(top: 6),
            child: Text('${hits.length - 8} more. Keep typing to narrow it down.',
                style: context.t.caption),
          ),
      ],
    ]);
  }
}

class _Health extends StatelessWidget {
  final GraphDto graph;
  final VoidCallback onShowBreaking;
  const _Health({required this.graph, required this.onShowBreaking});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final breaking = graph.edges.where((e) => e.risk == 'breaking').length;
    final depth = graph.coverage;
    final assumed = depth.shallow;
    return Padding(
      padding: _side,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (breaking > 0)
          Row(children: [
            Text('$breaking', style: context.t.stat.copyWith(color: c.breaking)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                  breaking == 1
                      ? 'dependency has a breaking change in flight'
                      : 'dependencies have a breaking change in flight',
                  style: context.t.small.copyWith(color: c.textSecondary)),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: onShowBreaking, child: const Text('Show')),
          ])
        else
          Row(children: [
            const VerdictIcon(Tone.safe, size: 20),
            const SizedBox(width: 10),
            Expanded(
                child: Text('No breaking changes in flight',
                    style: context.t.label.copyWith(color: c.text))),
          ]),
        if (depth.dependencies > 0) ...[
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: Text('Answer depth', style: context.t.label)),
            Text('${(depth.ratio * 100).round()}%', style: context.t.label),
          ]),
          const SizedBox(height: 8),
          DepthBar(coverage: depth),
          const SizedBox(height: 8),
          Text(
              assumed == 0
                  ? 'Every dependency is known by endpoint, so answers here are precise.'
                  : '$assumed of ${depth.dependencies} dependencies are known only app to app. '
                      'Questions about those come back as unknown.',
              style: context.t.caption),
        ],
      ]),
    );
  }
}

class _Findings extends StatefulWidget {
  final List<InsightFinding> findings;
  final GraphDto graph;
  final ValueChanged<String> onFocus;
  const _Findings({required this.findings, required this.graph, required this.onFocus});

  @override
  State<_Findings> createState() => _FindingsState();
}

class _FindingsState extends State<_Findings> {
  static const _few = 4;
  bool _all = false;
  int? _open;

  static IconData _icon(String rule) => switch (rule) {
        'upward-call' => Icons.north_west,
        'layer-skip' => Icons.redo,
        'dependency-cycle' => Icons.loop,
        'change-hotspot' => Icons.device_hub,
        _ => Icons.info_outline,
      };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final known = {for (final n in widget.graph.nodes) n.id: n};
    final shown = _all ? widget.findings : widget.findings.take(_few).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: _side.copyWith(bottom: 6),
        child: Row(children: [
          Expanded(child: Text('Needs a decision', style: context.t.heading)),
          Text('${widget.findings.length}', style: context.t.small),
        ]),
      ),
      for (final (i, f) in shown.indexed)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Tappable(
            selected: false,
            onTap: () => setState(() => _open = _open == i ? null : i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(_icon(f.rule),
                        size: 16,
                        color: switch (f.severity) {
                          'high' => c.breaking,
                          'medium' => c.unknown,
                          _ => c.textMuted,
                        }),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(f.title,
                        maxLines: _open == i ? null : 2,
                        overflow: _open == i ? null : TextOverflow.ellipsis,
                        style: context.t.label.copyWith(height: 1.4)),
                  ),
                  const SizedBox(width: 6),
                  AnimatedRotation(
                    turns: _open == i ? 0.5 : 0,
                    duration: context.reduceMotion ? Duration.zero : AppMotion.fast,
                    child: Icon(Icons.expand_more, size: 18, color: c.textMuted),
                  ),
                ]),
                AnimatedSize(
                  duration: context.reduceMotion ? Duration.zero : AppMotion.base,
                  curve: AppMotion.curve,
                  alignment: Alignment.topCenter,
                  child: _open != i
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(left: 26, top: 6, bottom: 4),
                          child:
                              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(f.detail, style: context.t.small),
                            const SizedBox(height: 8),
                            Wrap(spacing: 6, runSpacing: 6, children: [
                              for (final id in f.apis.where(known.containsKey).take(6))
                                _ApiChip(known[id]!, onTap: () => widget.onFocus(id)),
                            ]),
                          ]),
                        ),
                ),
              ]),
            ),
          ),
        ),
      if (widget.findings.length > _few)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Show fewer' : 'Show all ${widget.findings.length}'),
            ),
          ),
        ),
    ]);
  }
}

class _ApiChip extends StatelessWidget {
  final GraphNode node;
  final VoidCallback onTap;
  const _ApiChip(this.node, {required this.onTap});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: context.c.surface,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: context.c.lineStrong),
        ),
        child: Tappable(
          onTap: onTap,
          tooltip: 'Show its blast radius',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              LayerMark(node.layer, size: 8),
              const SizedBox(width: 6),
              Flexible(
                child: Text(node.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.caption.copyWith(color: context.c.text)),
              ),
            ]),
          ),
        ),
      );
}

class _Delta extends StatelessWidget {
  final EstateDelta delta;
  final ValueChanged<String> onFocus;
  final VoidCallback onSeen;
  const _Delta({required this.delta, required this.onFocus, required this.onSeen});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final added = delta.added.take(4).toList();
    final removed = delta.removed.take(math.max(1, 5 - added.length)).toList();
    final rest =
        delta.added.length + delta.removed.length - added.length - removed.length;

    Widget row(IconData icon, String id, {VoidCallback? onTap}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Tappable(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(children: [
                Icon(icon, size: 16, color: c.textMuted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.label
                          .copyWith(color: onTap == null ? c.textMuted : c.text)),
                ),
                Text(onTap == null ? 'Removed' : 'New', style: context.t.caption),
              ]),
            ),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: _side.copyWith(bottom: 4),
        child: Row(children: [
          Expanded(child: Text('Since you last looked', style: context.t.heading)),
          TextButton(onPressed: onSeen, child: const Text('Mark as seen')),
        ]),
      ),
      for (final id in added) row(Icons.add, id, onTap: () => onFocus(id)),
      for (final id in removed) row(Icons.remove, id),
      if (rest > 0)
        Padding(
            padding: _side.copyWith(top: 4), child: Text('and $rest more', style: context.t.caption)),
    ]);
  }
}

/// Beside the map when an API is in focus: its reach, who to tell and what to do next.
class FocusPanel extends StatelessWidget {
  final GraphDto graph;
  final GraphNode node;
  final BlastPath path;
  final FocusDirection direction;
  final ValueChanged<FocusDirection> onDirection;
  final ValueChanged<String> onFocus;
  final VoidCallback onClose;
  final VoidCallback onCheck;
  final VoidCallback onOpen;

  const FocusPanel({
    super.key,
    required this.graph,
    required this.node,
    required this.path,
    required this.direction,
    required this.onDirection,
    required this.onFocus,
    required this.onClose,
    required this.onCheck,
    required this.onOpen,
  });

  static String _steps(int n) => '$n step${n == 1 ? '' : 's'}';

  String get _summary {
    final n = path.reached;
    if (n == 0) {
      return switch (direction) {
        FocusDirection.downstream => 'Nothing in this estate depends on it.',
        FocusDirection.upstream => 'It does not call anything in this estate.',
        FocusDirection.both => 'Nothing in this estate is connected to it.',
      };
    }
    final what = '$n API${n == 1 ? '' : 's'} and app${n == 1 ? '' : 's'}';
    return switch (direction) {
      FocusDirection.downstream =>
        'A change here can reach $what, up to ${_steps(path.furthest)} away.',
      FocusDirection.upstream => 'It relies on $what, up to ${_steps(path.furthest)} away.',
      FocusDirection.both => 'It is connected to $what, up to ${_steps(path.furthest)} away.',
    };
  }

  String _headsUp(List<GraphEdge> callers, Map<String, GraphNode> byId) {
    final b = StringBuffer('Heads-up: ${node.label} is changing\n\nTell these first:\n');
    for (final e in callers) {
      final who = byId[e.from];
      b.write('- [ ] ${e.from}');
      if (who?.ownerTeam != null) b.write(' (${who!.ownerTeam})');
      b.writeln(e.fieldLevel ? ': uses ${knownUses(e.via).join('; ')}' : ': no field data, confirm impact');
    }
    final further = BlastPath.trace(graph, node.id, FocusDirection.downstream).at((s) => s > 1);
    if (further.isNotEmpty) {
      b.writeln('\nAffected only if the change is passed on:');
      for (final id in further) {
        b.writeln('- $id');
      }
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final byId = {for (final n in graph.nodes) n.id: n};
    final callers = _distinct(graph.edges.where((e) => e.to == node.id), (e) => e.from);
    final calls = _distinct(graph.edges.where((e) => e.from == node.id), (e) => e.to);
    final further = path.steps.entries.where((e) => e.value > 1).toList()
      ..sort((a, b) {
        final byStep = a.value.compareTo(b.value);
        return byStep != 0 ? byStep : a.key.compareTo(b.key);
      });
    final down = direction != FocusDirection.upstream;
    final up = direction != FocusDirection.downstream;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 10, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(
                  header: true,
                  child: Text(node.label,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: context.t.section),
                ),
                const SizedBox(height: 4),
                Row(children: [
                  LayerMark(node.layer),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                        [layerName(node.layer), if (node.ownerTeam != null) node.ownerTeam!]
                            .join(', '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.small),
                  ),
                ]),
              ]),
            ),
          ),
          PinButton(api: node.id),
          IconButton(
              tooltip: 'Back to the whole estate  Esc',
              onPressed: onClose,
              icon: const Icon(Icons.close, size: 19)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
        child: Segmented<FocusDirection>(
          expand: true,
          value: direction,
          onChanged: onDirection,
          options: [for (final d in FocusDirection.values) (d, d.label)],
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          key: ValueKey(node.id),
          padding: const EdgeInsets.only(top: 14, bottom: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
                padding: _side,
                child: Text(_summary, style: context.t.body.copyWith(color: c.text))),
            if (down && callers.isNotEmpty) ...[
              const SizedBox(height: 18),
              Padding(
                padding: _side.copyWith(right: 10),
                child: Row(children: [
                  Expanded(child: Text('Who to tell', style: context.t.heading)),
                  CopyButton(
                      compact: true,
                      label: 'Copy heads-up message',
                      text: () => _headsUp(callers, byId)),
                ]),
              ),
              for (final e in callers) _link(e, byId[e.from], e.from),
            ],
            if (up && calls.isNotEmpty) ...[
              const SizedBox(height: 18),
              Padding(
                  padding: _side.copyWith(bottom: 4),
                  child: Text('What it calls', style: context.t.heading)),
              for (final e in calls) _link(e, byId[e.to], e.to),
            ],
            if (further.isNotEmpty) ...[
              const SizedBox(height: 18),
              Padding(
                padding: _side.copyWith(bottom: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Further away', style: context.t.heading),
                  if (direction == FocusDirection.downstream)
                    Text('Affected only if the change is passed on.', style: context.t.small),
                ]),
              ),
              for (final e in further)
                ApiRow(
                  node: byId[e.key],
                  name: byId[e.key]?.label ?? e.key,
                  detail: _steps(e.value),
                  onTap: () => onFocus(e.key),
                ),
            ],
          ]),
        ),
      ),
      if (node.api)
        Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
          child: Row(children: [
            Expanded(
                child: FilledButton(onPressed: onCheck, child: const Text('Check a change'))),
            const SizedBox(width: 8),
            Expanded(
                child: OutlinedButton(onPressed: onOpen, child: const Text('Open in hub'))),
          ]),
        ),
    ]);
  }

  Widget _link(GraphEdge e, GraphNode? other, String id) => ConnectionRow(
        name: other?.label ?? id,
        layer: other?.layer ?? 'UNKNOWN',
        evidence: Evidence.of(atRisk: e.risk == 'breaking', proven: e.fieldLevel),
        uses: knownUses(e.via),
        maxUses: 2,
        note: knownUses(e.via).isNotEmpty
            ? null
            : (id == e.to
                ? 'Which endpoints it uses is not known.'
                : 'No field data. Ask them what they use.'),
        team: other?.ownerTeam,
        reviewers: other?.reviewers ?? const [],
        onTap: () => onFocus(id),
      );

  static List<GraphEdge> _distinct(Iterable<GraphEdge> edges, String Function(GraphEdge) id) {
    final seen = <String>{};
    return edges.where((e) => seen.add(id(e))).toList()
      ..sort((a, b) {
        int rank(GraphEdge e) => e.risk == 'breaking' ? 0 : (e.fieldLevel ? 1 : 2);
        final byRisk = rank(a).compareTo(rank(b));
        return byRisk != 0 ? byRisk : id(a).compareTo(id(b));
      });
  }
}
