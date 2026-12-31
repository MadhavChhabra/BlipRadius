import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Quad, Vector3;

import '../api.dart';
import '../pins.dart';
import '../theme.dart';
import '../widgets.dart';
import 'estate_layout.dart';
import 'estate_painters.dart';

/// The pannable, zoomable estate map.
class EstateMap extends StatefulWidget {
  final GraphDto graph;
  final BlastPath? path;
  final ValueChanged<String?> onFocus;
  final ValueChanged<String> onOpen;

  final bool breakingOnly;
  final Set<String> hiddenLayers;
  final ValueChanged<bool> onBreakingOnly;
  final ValueChanged<Set<String>> onHiddenLayers;

  /// Shown at the right end of the map's toolbar.
  final Widget? trailing;

  const EstateMap({
    super.key,
    required this.graph,
    required this.path,
    required this.onFocus,
    required this.onOpen,
    required this.breakingOnly,
    required this.hiddenLayers,
    required this.onBreakingOnly,
    required this.onHiddenLayers,
    this.trailing,
  });

  @override
  State<EstateMap> createState() => _EstateMapState();
}

class _EstateMapState extends State<EstateMap> with TickerProviderStateMixin {
  static const _minScale = 0.18;
  static const _maxScale = 2.0;

  /// The first view never opens smaller than this, because names could not be read.
  static const _readable = 0.66;

  /// Past this many cards on screen, plates are drawn instead.
  static const _cardBudget = 240;

  final _view = TransformationController();
  late final AnimationController _reveal =
      AnimationController(vsync: this, duration: AppMotion.blast);
  late final AnimationController _travel =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
  (double, Offset) _from = (1, Offset.zero), _to = (1, Offset.zero);

  final _hovered = ValueNotifier<String?>(null);
  final _inView = ValueNotifier<(int, bool)>((0, false));

  Size _viewport = Size.zero;
  bool _moved = false;

  late EstateLayout _layout;
  BlastTiming? _timing;
  final _breaking = <String>{};
  final _assumed = <String>{};

  Rect? _cachedArea;
  Widget? _cached;

  @override
  void initState() {
    super.initState();
    _travel.addListener(_onTravel);
    _index();
    _place();
    if (widget.path != null) {
      _timing = BlastTiming.of(_layout, widget.path!);
      WidgetsBinding.instance.addPostFrameCallback((_) => _startReveal());
    }
  }

  @override
  void didUpdateWidget(covariant EstateMap old) {
    super.didUpdateWidget(old);
    final graphChanged = !identical(old.graph, widget.graph);
    if (graphChanged) _index();
    if (graphChanged ||
        old.breakingOnly != widget.breakingOnly ||
        !setEquals(old.hiddenLayers, widget.hiddenLayers)) {
      final before = _layout.size;
      _place();
      if (before != _layout.size) _afterLayout(() => _showAll(animate: true, opening: true));
    }
    if (!identical(old.path, widget.path)) {
      _hovered.value = null;
      final path = widget.path;
      _timing = path == null ? null : BlastTiming.of(_layout, path);
      if (path == null) {
        _reveal.value = 0;
      } else if (old.path?.root != path.root || old.path?.steps.length != path.steps.length) {
        _startReveal();
        _afterLayout(() => _showPath(path));
      }
    }
  }

  @override
  void dispose() {
    _view.dispose();
    _reveal.dispose();
    _travel.dispose();
    _hovered.dispose();
    _inView.dispose();
    super.dispose();
  }

  void _afterLayout(VoidCallback run) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) run();
      });

  void _startReveal() {
    if (!mounted) return;
    if (context.reduceMotion) {
      _reveal.value = 1;
    } else {
      _reveal.forward(from: 0);
    }
  }

  void _index() {
    _breaking.clear();
    _assumed.clear();
    final known = <String>{};
    for (final e in widget.graph.edges) {
      if (e.risk == 'breaking') _breaking.addAll([e.from, e.to]);
      (e.endpointLevel ? known : _assumed).addAll([e.from, e.to]);
    }
    _assumed.removeAll(known);
  }

  void _place() {
    _layout = EstateLayout.of(
        widget.graph,
        (n) =>
            !widget.hiddenLayers.contains(n.layer) &&
            (!widget.breakingOnly || _breaking.contains(n.id)),
        aspect: _free.width > 0 && _free.height > 0 ? _free.width / _free.height : null);
  }

  // ---- the viewport ----

  static const _inset = EdgeInsets.fromLTRB(18, 62, 18, 62);

  double get _scale => _view.value.getMaxScaleOnAxis();

  Offset get _offset {
    final t = _view.value.getTranslation();
    return Offset(t.x, t.y);
  }

  void _jump(double scale, Offset offset) => _view.value = Matrix4.identity()
    ..translate(offset.dx, offset.dy)
    ..scale(scale);

  void _onTravel() {
    // Wait first, so the ripple starts where the click was.
    final t = AppMotion.curve.transform(((_travel.value - _hold) / (1 - _hold)).clamp(0.0, 1.0));
    _jump(_from.$1 + (_to.$1 - _from.$1) * t, Offset.lerp(_from.$2, _to.$2, t)!);
  }

  double _hold = 0;

  void _moveTo(double scale, Offset offset, {bool animate = true, bool pause = false}) {
    if (!animate || context.reduceMotion) {
      _travel.stop();
      _jump(scale, offset);
      return;
    }
    _from = (_scale, _offset);
    _to = (scale, offset);
    _hold = pause ? 0.42 : 0;
    _travel.forward(from: 0);
  }

  Rect get _free => _inset.deflateRect(Offset.zero & _viewport);

  void _show(Rect area,
      {required double min, required bool animate, bool pause = false, Offset? keep}) {
    final free = _free;
    if (free.width <= 0 || free.height <= 0) return;
    final s = math.min(free.width / area.width, free.height / area.height).clamp(min, 1.0);
    double place(double freeStart, double freeSize, double start, double size, double? anchor) {
      if (size * s <= freeSize) return freeStart + (freeSize - size * s) / 2 - start * s;
      if (anchor == null) return freeStart - start * s;
      return (freeStart + freeSize / 2 - anchor * s)
          .clamp(freeStart + freeSize - (start + size) * s, freeStart - start * s);
    }

    _moveTo(
        s,
        Offset(place(free.left, free.width, area.left, area.width, keep?.dx),
            place(free.top, free.height, area.top, area.height, keep?.dy)),
        animate: animate,
        pause: pause);
  }

  void _showAll({bool animate = true, bool opening = false}) {
    if (_viewport == Size.zero) return;
    _moved = false;
    _show(Offset.zero & _layout.size, min: opening ? _readable : _minScale, animate: animate);
  }

  /// Frames the whole blast radius if it can be read at that size, and otherwise the API itself.
  void _showPath(BlastPath path, {bool animate = true}) {
    if (_viewport == Size.zero) return;
    final root = _layout.nodes[path.root];
    if (root == null) return;
    Rect area = root.rect;
    for (final id in path.steps.keys) {
      final p = _layout.nodes[id];
      if (p != null) area = area.expandToInclude(p.rect);
    }
    area = area.inflate(16);
    final onScreen = MatrixUtils.transformRect(_view.value, area);
    final free = _free;
    final visible = free.inflate(8);
    if (animate && _scale >= _readable && visible.contains(onScreen.topLeft) &&
        visible.contains(onScreen.bottomRight)) {
      return;
    }
    _show(area, min: _readable, animate: animate, pause: animate, keep: root.centre);
  }

  void _zoom(double factor) {
    _moved = true;
    final next = (_scale * factor).clamp(_minScale, _maxScale);
    final pivot = _free.center;
    final v = Matrix4.inverted(_view.value).transform3(Vector3(pivot.dx, pivot.dy, 0));
    _moveTo(next, Offset(pivot.dx - v.x * next, pivot.dy - v.y * next));
  }

  void _onViewport(Size size) {
    if (size == _viewport) return;
    final first = _viewport == Size.zero;
    _viewport = size;
    // Keep a view the user arranged. An untouched one keeps fitting the window.
    if (!first && _moved) return;
    _place();
    if (widget.path != null) _timing = BlastTiming.of(_layout, widget.path!);
    _afterLayout(() {
      final path = widget.path;
      if (path != null && _layout.nodes[path.root] != null) {
        _showPath(path, animate: false);
      } else {
        _showAll(animate: false, opening: true);
      }
    });
  }

  // ---- drawing ----

  String _describe(GraphNode n) => [
        n.label,
        layerName(n.layer),
        _degree(n),
        if (_breaking.contains(n.id)) 'breaking change in flight',
        if (_assumed.contains(n.id)) 'app-level data only',
      ].join(', ');

  static String _degree(GraphNode n) {
    if (n.dependedOnBy > 0) return '${n.dependedOnBy} consumer${n.dependedOnBy == 1 ? '' : 's'}';
    if (n.dependsOn > 0) return 'Calls ${n.dependsOn} API${n.dependsOn == 1 ? '' : 's'}';
    return 'Not connected';
  }

  DateTime? _tappedAt;
  String? _tapped;

  /// Focuses at once instead of waiting to see whether a second click follows; if one does, the
  /// API opens in the hub.
  void _tap(String id) {
    final now = DateTime.now();
    final again = _tapped == id &&
        _tappedAt != null &&
        now.difference(_tappedAt!) < const Duration(milliseconds: 350);
    _tapped = id;
    _tappedAt = now;
    if (again) {
      widget.onOpen(id);
    } else {
      widget.onFocus(id);
    }
  }

  Widget _canvas(BuildContext context, Quad quad) {
    final xs = [quad.point0.x, quad.point1.x, quad.point2.x, quad.point3.x];
    final ys = [quad.point0.y, quad.point1.y, quad.point2.y, quad.point3.y];
    final view = Rect.fromLTRB(
        xs.reduce(math.min), ys.reduce(math.min), xs.reduce(math.max), ys.reduce(math.max));

    // Built a tile at a time, so most frames of a drag reuse the last build.
    const tile = 400.0;
    final area = Rect.fromLTRB(
        ((view.left - 80) / tile).floor() * tile,
        ((view.top - 80) / tile).floor() * tile,
        ((view.right + 80) / tile).ceil() * tile,
        ((view.bottom + 80) / tile).ceil() * tile);

    int seen = 0;
    for (final p in _layout.nodes.values) {
      if (view.overlaps(p.rect.deflate(12))) seen++;
    }
    final stale = _cached == null || _cachedArea != area;
    if (stale) {
      _cachedArea = area;
      _cached = _build(context, area);
    }
    final plates = _plates;
    if (_inView.value != (seen, plates)) {
      _afterLayout(() => _inView.value = (seen, plates));
    }
    return _cached!;
  }

  bool _plates = false;

  Widget _build(BuildContext context, Rect area) {
    final c = context.c;
    final path = widget.path;
    final nodes = [
      for (final p in _layout.nodes.values)
        if (area.overlaps(p.rect)) p,
    ];
    final edges = [
      for (final e in widget.graph.edges)
        if (_crosses(e, area)) e,
    ];
    _plates = nodes.length > _cardBudget;

    return SizedBox(
      width: _layout.size.width,
      height: _layout.size.height,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: path == null ? null : () => widget.onFocus(null),
            child: RepaintBoundary(
              child: CustomPaint(
                painter: EstateBasePainter(
                    layout: _layout, edges: edges, onPath: path?.edges.toSet(), c: c),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: path == null
                    ? HoverPainter(hovered: _hovered, layout: _layout, edges: edges, c: c)
                    : BlastPainter(
                        reveal: _reveal,
                        layout: _layout,
                        path: path,
                        timing: _timing!,
                        c: c),
              ),
            ),
          ),
        ),
        for (final lane in _layout.lanes)
          Positioned(
            left: lane.rect.left + 14,
            top: lane.rect.top + 12,
            width: Placed.width,
            child: IgnorePointer(
              child: Row(children: [
                LayerMark(lane.layer, size: 10),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(layerPlural(lane.layer),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.label.copyWith(color: c.textSecondary)),
                ),
                const SizedBox(width: 7),
                Text('${lane.count}', style: context.t.small),
              ]),
            ),
          ),
        if (_plates)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                for (final p in nodes) {
                  if (p.rect.contains(d.localPosition)) return _tap(p.node.id);
                }
                if (path != null) widget.onFocus(null);
              },
              child: CustomPaint(
                painter: PlatePainter(
                  nodes: nodes,
                  breaking: _breaking,
                  path: path,
                  c: c,
                  describe: _describe,
                  onTap: widget.onFocus,
                ),
              ),
            ),
          )
        else
          for (final p in nodes)
            Positioned(
              key: ValueKey(p.node.id),
              left: p.x,
              top: p.y,
              width: Placed.width,
              height: Placed.height,
              child: _card(p.node, path),
            ),
      ]),
    );
  }

  bool _crosses(GraphEdge e, Rect area) {
    final a = _layout.nodes[e.from], b = _layout.nodes[e.to];
    return a != null && b != null && area.overlaps(a.rect.expandToInclude(b.rect));
  }

  Widget _card(GraphNode node, BlastPath? path) {
    final step = path?.steps[node.id];
    final card = _NodeCard(
      node: node,
      detail: step == null || step == 0 ? _degree(node) : '$step step${step == 1 ? '' : 's'} away',
      semantics: _describe(node),
      focused: step == 0,
      dimmed: path != null && step == null,
      breaking: _breaking.contains(node.id),
      assumed: _assumed.contains(node.id),
      onTap: () => _tap(node.id),
      onHover: (over) {
        if (over) {
          _hovered.value = node.id;
        } else if (_hovered.value == node.id) {
          _hovered.value = null;
        }
      },
    );
    if (step == null || step == 0) return card;
    final at = _timing!.litAt[node.id] ?? 0;
    return FadeTransition(
      opacity: _reveal.drive(Tween<double>(begin: 0.25, end: 1)
          .chain(CurveTween(curve: Interval(at, math.min(at + 0.14, 1))))),
      child: card,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Anything that rebuilds this widget may have changed what the canvas shows.
    _cached = null;
    final focusing = widget.path != null;
    final breaking = widget.graph.edges.where((e) => e.risk == 'breaking').length;

    return ColoredBox(
      color: context.c.canvas,
      child: Stack(children: [
        Positioned.fill(
          child: LayoutBuilder(builder: (context, box) {
            _onViewport(box.biggest);
            return InteractiveViewer.builder(
              transformationController: _view,
              minScale: _minScale,
              maxScale: _maxScale,
              boundaryMargin: const EdgeInsets.all(double.infinity),
              onInteractionStart: (_) {
                _moved = true;
                _travel.stop();
              },
              // Cards are a fixed size and the map has its own zoom, so enlarged text stops here.
              builder: (context, view) => MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: Builder(builder: (context) => _canvas(context, view)),
              ),
            );
          }),
        ),
        Positioned(
          left: 14,
          right: 14,
          top: 14,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                if (focusing)
                  _MapButton(
                    icon: Icons.arrow_back,
                    label: 'Whole estate',
                    tooltip: 'Back to the whole estate  Esc',
                    onTap: () => widget.onFocus(null),
                  )
                else ...[
                  if (breaking > 0 || widget.breakingOnly)
                    _MapButton(
                      icon: Icons.error,
                      iconColor: context.c.breaking,
                      label: 'Breaking only',
                      selected: widget.breakingOnly,
                      onTap: () => widget.onBreakingOnly(!widget.breakingOnly),
                    ),
                  _LayersMenu(
                      present: {for (final n in widget.graph.nodes) n.layer},
                      hidden: widget.hiddenLayers,
                      onChanged: widget.onHiddenLayers),
                ],
                const _KeyMenu(),
              ]),
            ),
            if (widget.trailing != null) widget.trailing!,
          ]),
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: 14,
          child: Row(children: [
            AnimatedBuilder(
              animation: _view,
              builder: (context, _) => _ZoomControl(
                scale: _scale,
                onOut: _scale <= _minScale + 0.001 ? null : () => _zoom(1 / 1.25),
                onIn: _scale >= _maxScale - 0.001 ? null : () => _zoom(1.25),
                onFit: () => focusing ? _showPath(widget.path!) : _showAll(),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ValueListenableBuilder<(int, bool)>(
                valueListenable: _inView,
                builder: (context, value, _) {
                  final (seen, plates) = value;
                  final total = _layout.nodes.length;
                  if (focusing || seen == 0 || seen >= total) return const SizedBox.shrink();
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: context.c.surface,
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        border: Border.all(color: context.c.lineStrong),
                      ),
                      child: Center(
                        widthFactor: 1,
                        child: Text(plates ? 'Zoom in to read names' : '$seen of $total in view',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.small),
                      ),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _NodeCard extends StatefulWidget {
  final GraphNode node;
  final String detail;
  final String semantics;
  final bool focused, dimmed, breaking, assumed;
  final VoidCallback onTap;
  final ValueChanged<bool> onHover;
  const _NodeCard({
    required this.node,
    required this.detail,
    required this.semantics,
    required this.focused,
    required this.dimmed,
    required this.breaking,
    required this.assumed,
    required this.onTap,
    required this.onHover,
  });

  @override
  State<_NodeCard> createState() => _NodeCardState();
}

class _NodeCardState extends State<_NodeCard> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final w = widget;
    final border = w.focused
        ? c.accent
        : w.dimmed
            ? c.line.withOpacity(0.6)
            : w.breaking
                ? c.breaking.withOpacity(_over ? 1 : 0.7)
                : (_over ? c.accent : c.lineStrong);
    return Semantics(
      button: true,
      selected: w.focused,
      label: w.semantics,
      excludeSemantics: true,
      onTap: w.onTap,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.curve,
        decoration: BoxDecoration(
          color: w.dimmed
              ? Color.lerp(c.canvas, c.surface, 0.5)
              : (w.focused ? Color.alphaBlend(c.accentSoft, c.surface) : c.surface),
          borderRadius: BorderRadius.circular(AppRadius.node),
          border: Border.all(color: border, width: w.focused ? 2 : 1),
          boxShadow: _over && !w.dimmed ? c.floating : const [],
        ),
        child: Tappable(
          radius: AppRadius.node,
          onTap: w.onTap,
          onHover: (over) {
            setState(() => _over = over);
            w.onHover(over);
          },
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: w.focused ? 10 : 11),
            child: Row(children: [
              LayerMark(w.dimmed ? 'NONE' : w.node.layer, size: 10),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(w.node.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.item.copyWith(
                            height: 1.3,
                            fontWeight: w.focused ? FontWeight.w600 : FontWeight.w500,
                            color: w.dimmed ? c.textDisabled : c.text)),
                    Text(w.detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.caption
                            .copyWith(color: w.dimmed ? c.textDisabled : c.textMuted)),
                  ],
                ),
              ),
              if (!w.dimmed) ...[
                if (Pins.instance.isPinned(w.node.id))
                  Icon(Icons.push_pin, size: 14, color: c.accentText),
                if (w.breaking)
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Tooltip(
                        message: 'A breaking change is in flight here',
                        child: VerdictIcon(Tone.breaking)),
                  )
                else if (w.assumed)
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Tooltip(
                        message: 'Known only app to app, so field impact here is unknown',
                        child: VerdictIcon(Tone.unknown)),
                  ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// A control floating on the map.
class _MapButton extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final String? tooltip;
  final bool selected;
  final VoidCallback onTap;
  const _MapButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
    this.tooltip,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: selected,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? Color.alphaBlend(c.accentSoft, c.surface) : c.surface,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: selected ? c.accent : c.lineStrong),
        ),
        child: Tappable(
          onTap: onTap,
          tooltip: tooltip,
          child: SizedBox(
            height: 34,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 16, color: iconColor ?? c.textMuted),
                const SizedBox(width: 7),
                Text(label,
                    style: context.t.label.copyWith(color: selected ? c.accentText : c.text)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

MenuStyle _menuStyle(BuildContext context) => MenuStyle(
      backgroundColor: WidgetStatePropertyAll(context.c.raised),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      shadowColor: WidgetStatePropertyAll(context.c.shadow),
      elevation: const WidgetStatePropertyAll(10),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 8)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10), side: BorderSide(color: context.c.line))),
    );

class _LayersMenu extends StatelessWidget {
  final Set<String> present;
  final Set<String> hidden;
  final ValueChanged<Set<String>> onChanged;
  const _LayersMenu({required this.present, required this.hidden, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final layers = [
      ...EstateLayout.layers.where(present.contains),
      if (present.any((l) => !EstateLayout.layers.contains(l))) 'UNKNOWN',
    ];
    final shown = layers.where((l) => !hidden.contains(l)).length;
    return MenuAnchor(
      style: _menuStyle(context),
      alignmentOffset: const Offset(0, 6),
      menuChildren: [
        for (final l in layers)
          MenuItemButton(
            closeOnActivate: false,
            // Hiding the last lane would leave a blank map.
            onPressed: shown == 1 && !hidden.contains(l)
                ? null
                : () => onChanged(hidden.contains(l) ? ({...hidden}..remove(l)) : {...hidden, l}),
            leadingIcon: Icon(hidden.contains(l) ? Icons.check_box_outline_blank : Icons.check_box,
                size: 18, color: hidden.contains(l) ? context.c.textMuted : context.c.accentText),
            child: Row(children: [
              LayerMark(l),
              const SizedBox(width: 8),
              Text(layerPlural(l), style: context.t.label),
            ]),
          ),
      ],
      builder: (_, menu, __) => _MapButton(
        icon: Icons.layers_outlined,
        label: hidden.isEmpty ? 'Layers' : 'Layers, $shown of ${layers.length}',
        selected: hidden.isNotEmpty,
        onTap: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

/// What the lines and marks mean.
class _KeyMenu extends StatelessWidget {
  const _KeyMenu();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget row(Widget mark, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 34, height: 18, child: Center(child: mark)),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: context.t.small.copyWith(color: c.textSecondary))),
          ]),
        );
    Widget line(Color color, {bool dashed = false}) =>
        CustomPaint(size: const Size(32, 10), painter: _KeyLine(color, dashed));

    return MenuAnchor(
      style: _menuStyle(context),
      alignmentOffset: const Offset(0, 6),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
          child: SizedBox(
            width: 268,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Reading the map', style: context.t.heading),
              const SizedBox(height: 4),
              row(const SizedBox.shrink(), 'Callers are on the left, what they call is on the right.'),
              row(line(c.accent), 'In the blast radius, confirmed field by field'),
              row(line(c.unknown, dashed: true), 'In the blast radius, but only assumed: ask them'),
              row(line(c.breaking), 'A breaking change is in flight'),
              row(line(c.textMuted, dashed: true), 'Known only app to app, no endpoint detail'),
              row(const VerdictIcon(Tone.breaking), 'Touched by a breaking change'),
              row(const VerdictIcon(Tone.unknown), 'Field impact here is unknown'),
            ]),
          ),
        ),
      ],
      builder: (_, menu, __) => _MapButton(
        icon: Icons.info_outline,
        label: 'Key',
        onTap: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

class _KeyLine extends CustomPainter {
  final Color color;
  final bool dashed;
  const _KeyLine(this.color, this.dashed);

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    if (!dashed) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      return;
    }
    for (double x = 0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 5, size.width), y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _KeyLine oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dashed != dashed;
}

class _ZoomControl extends StatelessWidget {
  final double scale;
  final VoidCallback? onOut;
  final VoidCallback? onIn;
  final VoidCallback onFit;
  const _ZoomControl(
      {required this.scale, required this.onOut, required this.onIn, required this.onFit});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: c.lineStrong),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(tooltip: 'Zoom out', onPressed: onOut, icon: const Icon(Icons.remove)),
        SizedBox(
          width: 44,
          child: Text('${(scale * 100).round()}%',
              textAlign: TextAlign.center,
              style: context.t.caption.copyWith(
                  color: c.textSecondary, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        IconButton(tooltip: 'Zoom in', onPressed: onIn, icon: const Icon(Icons.add)),
        Container(width: 1, height: 20, color: c.line),
        IconButton(
            tooltip: 'Fit to window', onPressed: onFit, icon: const Icon(Icons.fit_screen_outlined)),
      ]),
    );
  }
}
