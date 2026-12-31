import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../estate/estate_layout.dart';
import '../estate/estate_map.dart';
import '../estate/estate_panel.dart';
import '../nav.dart';
import '../pins.dart';
import '../theme.dart';
import '../widgets.dart';
import 'first_run.dart';

export '../estate/estate_layout.dart' show FocusDirection;

/// Home: the estate map with a panel beside it.
class GraphScreen extends StatefulWidget {
  final ApiClient api;
  final OpenFn? open;

  /// The API in focus, from the address bar or another screen.
  final String? initialFocus;

  const GraphScreen({super.key, required this.api, this.open, this.initialFocus});

  @override
  State<GraphScreen> createState() => _GraphScreenState();
}

class _GraphScreenState extends State<GraphScreen> {
  GraphDto? _graph;
  Object? _error;
  late Future<List<InsightFinding>> _insights;
  int _load = 0;

  String? _focused;
  FocusDirection _direction = FocusDirection.downstream;
  BlastPath? _path;

  bool _breakingOnly = false;
  Set<String> _hidden = const {};
  bool _panel = true;
  bool _sheet = false;

  @override
  void initState() {
    super.initState();
    ApiClient.estateRevision.addListener(_refresh);
    HardwareKeyboard.instance.addHandler(_onKey);
    _focused = widget.initialFocus;
    _fetch();
  }

  @override
  void didUpdateWidget(covariant GraphScreen old) {
    super.didUpdateWidget(old);
    if (widget.initialFocus != old.initialFocus && widget.initialFocus != _focused) {
      _setFocus(widget.initialFocus);
    }
  }

  @override
  void dispose() {
    ApiClient.estateRevision.removeListener(_refresh);
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) return false;
    if (!mounted || _focused == null || !TickerMode.of(context)) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    setState(() => _setFocus(null));
    return true;
  }

  void _refresh() {
    if (mounted) setState(_fetch);
  }

  /// Keeps the current estate on screen until the new one arrives.
  void _fetch() {
    final load = ++_load;
    _insights = widget.api.insights();
    _insights.ignore();
    widget.api.graph().then((g) {
      if (!mounted || load != _load) return;
      setState(() {
        _graph = g;
        _error = null;
        EstateDelta.rememberFirstLook([
          for (final n in g.nodes)
            if (n.api) n.id,
        ]);
        _setFocus(_focused);
      });
    }).catchError((Object e) {
      if (!mounted || load != _load) return;
      setState(() => _error = e);
    });
  }

  void _retry() {
    widget.api.invalidateGraph();
  }

  GraphNode? _node(String? id) {
    for (final n in _graph?.nodes ?? const <GraphNode>[]) {
      if (n.id == id) return n;
    }
    return null;
  }

  void _setFocus(String? id) {
    final changed = id != _focused;
    _focused = id;
    final node = _node(id);
    if (node == null) {
      _path = null;
    } else {
      if (changed) {
        // Nothing calls an app, so show what it calls instead.
        _direction = node.dependedOnBy == 0 && node.dependsOn > 0
            ? FocusDirection.upstream
            : FocusDirection.downstream;
      }
      _path = BlastPath.trace(_graph!, node.id, _direction);
      // A filter must not hide part of the path.
      _breakingOnly = false;
      _hidden = const {};
    }
    _publish();
  }

  void _publish() {
    final focused = _focused;
    final hops = _path?.furthest ?? 0;
    final nodes = _path?.steps.length ?? 0;
    final direction = _direction.index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FocusState.instance.set(focused, hops: hops, nodes: nodes, direction: direction);
      }
    });
  }

  void _focus(String? id) => setState(() => _setFocus(id));

  void _turn(FocusDirection d) => setState(() {
        _direction = d;
        _path = BlastPath.trace(_graph!, _focused!, d);
        _publish();
      });

  /// After the first sync, open on the API with the most consumers.
  void _afterFirstSync() {
    widget.api.invalidateGraph();
    widget.api.graph().then((g) {
      if (!mounted || _focused != null) return;
      final ranked = g.nodes.where((n) => n.api && n.dependedOnBy > 0).toList()
        ..sort((a, b) {
          final byUse = b.dependedOnBy.compareTo(a.dependedOnBy);
          return byUse != 0 ? byUse : a.id.compareTo(b.id);
        });
      if (ranked.isEmpty) return;
      setState(() {
        _graph = g;
        _setFocus(ranked.first.id);
      });
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final graph = _graph;
    if (graph == null) {
      if (_error != null) return ApiErrorState(error: _error!, onRetry: _retry);
      return const _Loading();
    }
    if (graph.nodes.isEmpty) {
      return FirstRun(
        api: widget.api,
        open: widget.open ?? (_, {api, endpoint, field, check = false}) {},
        onDone: _afterFirstSync,
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 900;
      final focusing = _path != null;

      final map = EstateMap(
        graph: graph,
        path: _path,
        onFocus: _focus,
        onOpen: (id) => widget.open?.call(Tabs.apiHub, api: id),
        breakingOnly: _breakingOnly,
        hiddenLayers: _hidden,
        onBreakingOnly: (v) => setState(() => _breakingOnly = v),
        onHiddenLayers: (v) => setState(() => _hidden = v),
        trailing: wide && !focusing
            ? _PanelToggle(open: _panel, onTap: () => setState(() => _panel = !_panel))
            : null,
      );

      final panel = focusing
          ? FocusPanel(
              graph: graph,
              node: _node(_focused)!,
              path: _path!,
              direction: _direction,
              onDirection: _turn,
              onFocus: _focus,
              onClose: () => _focus(null),
              onCheck: () => widget.open?.call(Tabs.apiHub, api: _focused, check: true),
              onOpen: () => widget.open?.call(Tabs.apiHub, api: _focused),
            )
          : OverviewPanel(
              graph: graph,
              insights: _insights,
              onRetryInsights: _retry,
              onFocus: _focus,
              onShowBreaking: () => setState(() {
                _breakingOnly = true;
                _sheet = false;
              }),
              onSeen: () => setState(() {}),
              refreshError: _error,
              onRefresh: _retry,
              missing: _focused,
            );

      if (wide) {
        final width = box.maxWidth >= 1200 ? 348.0 : 320.0;
        final open = _panel || focusing || _focused != null;
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: map),
          if (open)
            Container(
              width: width,
              decoration: BoxDecoration(
                color: context.c.surface,
                border: Border(left: BorderSide(color: context.c.line)),
              ),
              child: panel,
            ),
        ]);
      }

      final expanded = focusing || _sheet || _focused != null;
      final height = expanded ? math.max(box.maxHeight * 0.56, 260.0) : 49.0;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: map),
        AnimatedContainer(
          duration: context.reduceMotion ? Duration.zero : AppMotion.base,
          curve: AppMotion.curve,
          height: height,
          clipBehavior: Clip.hardEdge,
          decoration: BoxDecoration(
            color: context.c.surface,
            border: Border(top: BorderSide(color: context.c.line)),
          ),
          // Laid out at its final height while the sheet slides.
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: height - 1,
            maxHeight: height - 1,
            child: focusing
                ? panel
                : _Sheet(
                    open: expanded,
                    onToggle: () => setState(() {
                      if (_focused != null) _setFocus(null);
                      _sheet = !expanded;
                    }),
                    child: panel,
                  ),
          ),
        ),
      ]);
    });
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const BrandMark(size: 52, live: true),
          const SizedBox(height: 16),
          Text('Loading your estate', style: context.t.small),
        ]),
      );
}

class _PanelToggle extends StatelessWidget {
  final bool open;
  final VoidCallback onTap;
  const _PanelToggle({required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: context.c.surface,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: context.c.lineStrong),
        ),
        child: SizedBox(
          width: 36,
          height: 34,
          child: IconButton(
            tooltip: open ? 'Hide panel' : 'Show panel',
            onPressed: onTap,
            icon: Icon(open ? Icons.last_page : Icons.first_page, size: 19),
          ),
        ),
      );
}

/// The panel on a narrow window: a bar at the foot of the map that opens upward.
class _Sheet extends StatelessWidget {
  final bool open;
  final VoidCallback onToggle;
  final Widget child;
  const _Sheet({required this.open, required this.onToggle, required this.child});

  @override
  Widget build(BuildContext context) => Column(children: [
        Tappable(
          radius: 0,
          onTap: onToggle,
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(children: [
                Expanded(
                  child: Text(open ? 'Your estate' : 'Which API are you changing?',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.heading),
                ),
                Icon(open ? Icons.expand_more : Icons.expand_less, color: context.c.textMuted),
              ]),
            ),
          ),
        ),
        Expanded(child: ClipRect(child: open ? child : const SizedBox.shrink())),
      ]);
}
