import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api.dart';
import '../hub/check_view.dart';
import '../hub/connections_view.dart';
import '../hub/fields_view.dart';
import '../nav.dart';
import '../pins.dart';
import '../theme.dart';
import '../util/file_upload.dart';
import '../widgets.dart';
import '../widgets/changelog_view.dart';
import '../widgets/skeleton.dart';

/// Everything about one API: its connections, its fields, a change check and its history.
class ApiHubScreen extends StatefulWidget {
  final ApiClient api;
  final OpenFn? open;
  final HubTarget target;

  /// Told whenever the user moves inside the hub, so the address bar can follow.
  final ValueChanged<HubTarget>? onTarget;

  const ApiHubScreen({
    super.key,
    required this.api,
    this.open,
    this.target = const HubTarget(),
    this.onTarget,
  });

  @override
  State<ApiHubScreen> createState() => _ApiHubScreenState();
}

class _ApiHubScreenState extends State<ApiHubScreen> {
  late HubTarget _target = widget.target;
  GraphDto? _graph;
  Object? _error;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    ApiClient.estateRevision.addListener(_fetch);
    _fetch();
  }

  @override
  void didUpdateWidget(covariant ApiHubScreen old) {
    super.didUpdateWidget(old);
    if (widget.target != old.target) _target = widget.target;
  }

  @override
  void dispose() {
    ApiClient.estateRevision.removeListener(_fetch);
    super.dispose();
  }

  Future<void> _fetch() async {
    final load = ++_load;
    try {
      final g = await widget.api.graph();
      if (!mounted || load != _load) return;
      setState(() {
        _graph = g;
        _error = null;
      });
    } catch (e) {
      if (!mounted || load != _load) return;
      setState(() => _error = e);
    }
  }

  void _go(HubTarget t) {
    if (t == _target) return;
    setState(() => _target = t);
    widget.onTarget?.call(t);
  }

  void _openApi(String id) => _go(
      HubTarget(api: id, view: _target.view == HubView.check ? HubView.connections : _target.view));

  @override
  Widget build(BuildContext context) {
    final graph = _graph;
    if (graph == null) {
      if (_error != null) {
        return ApiErrorState(error: _error!, onRetry: widget.api.invalidateGraph);
      }
      return const Padding(
          padding: EdgeInsets.all(24),
          child: Align(alignment: Alignment.topLeft, child: SkeletonList(rows: 5)));
    }
    final id = _target.api;
    if (id == null) {
      return _Chooser(
        graph: graph,
        checking: _target.view == HubView.check,
        onPick: (api) => _go(HubTarget(api: api, view: _target.view)),
        onSources: () => widget.open?.call(Tabs.sources),
      );
    }
    return _ApiPage(
      key: ValueKey(id),
      api: widget.api,
      graph: graph,
      target: _target,
      onTarget: _go,
      onOpenApi: _openApi,
      open: widget.open,
    );
  }
}

class _ApiPage extends StatefulWidget {
  final ApiClient api;
  final GraphDto graph;
  final HubTarget target;
  final ValueChanged<HubTarget> onTarget;
  final ValueChanged<String> onOpenApi;
  final OpenFn? open;
  const _ApiPage({
    super.key,
    required this.api,
    required this.graph,
    required this.target,
    required this.onTarget,
    required this.onOpenApi,
    required this.open,
  });

  @override
  State<_ApiPage> createState() => _ApiPageState();
}

class _ApiPageState extends State<_ApiPage> {
  final _visited = <HubView>{};
  late final Future<AnypointLinks> _links = widget.api.anypointLinks(api: _id);

  String get _id => widget.target.api!;

  GraphNode? get _node {
    for (final n in widget.graph.nodes) {
      if (n.id == _id) return n;
    }
    return null;
  }

  String _layerOf(String id) {
    for (final n in widget.graph.nodes) {
      if (n.id == id) return n.layer;
    }
    return 'UNKNOWN';
  }

  void _show(HubView view, {String? endpoint, String? field}) =>
      widget.onTarget(HubTarget(api: _id, view: view, endpoint: endpoint, field: field));

  /// The last selection in each view, restored when coming back to it.
  final _selection = <HubView, (String?, String?)>{};

  Widget _view(HubView view) {
    final current = widget.target.view == view;
    if (current) _selection[view] = (widget.target.endpoint, widget.target.field);
    final (endpoint, field) = _selection[view] ?? (null, null);
    return switch (view) {
      HubView.connections => _node == null
          ? _Unknown(id: _id, onFind: _change, onSources: () => widget.open?.call(Tabs.sources))
          : ConnectionsView(
              api: widget.api,
              apiId: _id,
              graph: widget.graph,
              endpoint: endpoint,
              onEndpoint: (e) => _show(view, endpoint: e),
              onOpen: widget.onOpenApi,
            ),
      HubView.fields => FieldsView(
          api: widget.api,
          apiId: _id,
          graph: widget.graph,
          endpoint: endpoint,
          field: field,
          onSelect: (e, f) => _show(view, endpoint: e, field: f),
          onOpen: widget.onOpenApi,
        ),
      HubView.check =>
        CheckView(api: widget.api, apiId: _id, layerOf: _layerOf, onOpen: widget.onOpenApi),
      HubView.history => _History(
          api: widget.api, apiId: _id, revision: widget.graph, onCheck: () => _show(HubView.check)),
    };
  }

  void _change() => widget.onTarget(const HubTarget());

  void _pick(HubView view) {
    final (endpoint, field) = _selection[view] ?? (null, null);
    _show(view, endpoint: endpoint, field: field);
  }

  @override
  Widget build(BuildContext context) {
    _visited.add(widget.target.view);
    return LayoutBuilder(builder: (context, box) {
      final g = PageFrame.gutter(box.maxWidth);
      final wide = box.maxWidth >= 860;
      // Lines up with every other page, while the rule under the tabs still spans the window.
      final side = math.max(g, (box.maxWidth - PageFrame.measure) / 2);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, wide ? 20 : 14, side, 0),
          child: _header(context, wide),
        ),
        SizedBox(height: wide ? 12 : 6),
        _Views(value: widget.target.view, gutter: side, onChanged: _pick),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 16, side, wide ? 24 : 12),
            child: IndexedStack(
              index: widget.target.view.index,
              sizing: StackFit.expand,
              children: [
                for (final v in HubView.values)
                  _visited.contains(v)
                      ? TickerMode(
                          enabled: v == widget.target.view,
                          child: ExcludeFocus(excluding: v != widget.target.view, child: _view(v)),
                        )
                      : const SizedBox.shrink(),
              ],
            ),
          ),
        ),
      ]);
    });
  }

  Widget _header(BuildContext context, bool wide) {
    final node = _node;
    final breaking = widget.graph.edges.where((e) => e.to == _id && e.risk == 'breaking').length;
    final facts = node == null
        ? 'Not in this estate'
        : [
            layerName(node.layer),
            if (node.ownerTeam != null) node.ownerTeam!,
            '${node.dependedOnBy} consumer${node.dependedOnBy == 1 ? '' : 's'}',
            'calls ${node.dependsOn} API${node.dependsOn == 1 ? '' : 's'}',
          ].join(', ');
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(
              child: Semantics(
                header: true,
                child: Text(node?.label ?? _id,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.title),
              ),
            ),
            if (breaking > 0 && wide) ...[
              const SizedBox(width: 10),
              const Tag('Breaking change in flight', tone: Tone.breaking, verdict: true),
            ],
          ]),
          const SizedBox(height: 3),
          Row(children: [
            if (breaking > 0 && !wide)
              const Padding(
                padding: EdgeInsets.only(right: 7),
                child: Tooltip(
                    message: 'A breaking change is in flight',
                    child: VerdictIcon(Tone.breaking, size: 15)),
              )
            else ...[
              LayerMark(node?.layer ?? 'UNKNOWN'),
              const SizedBox(width: 7),
            ],
            Flexible(
              child:
                  Text(facts, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.small),
            ),
          ]),
        ]),
      ),
      const SizedBox(width: 8),
      _Decisions(api: widget.api, apiId: _id, revision: widget.graph),
      PinButton(api: _id),
      _AnypointMenu(links: _links),
      if (wide) ...[
        const SizedBox(width: 6),
        OutlinedButton(onPressed: _change, child: const Text('Change API')),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: node == null ? null : () => widget.open?.call(Tabs.estate, api: _id),
          icon: const Icon(Icons.hub_outlined),
          label: const Text('Blast radius'),
        ),
      ] else ...[
        IconButton(tooltip: 'Change API', onPressed: _change, icon: const Icon(Icons.swap_horiz)),
        IconButton(
            tooltip: 'Blast radius',
            onPressed: node == null ? null : () => widget.open?.call(Tabs.estate, api: _id),
            icon: const Icon(Icons.hub_outlined)),
      ],
    ]);
  }
}

class _Views extends StatelessWidget {
  final HubView value;
  final double gutter;
  final ValueChanged<HubView> onChanged;
  const _Views({required this.value, required this.gutter, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: gutter - 10),
        child: Row(children: [
          for (final v in HubView.values)
            Semantics(
              button: true,
              selected: v == value,
              child: Stack(children: [
                Tappable(
                  onTap: () => onChanged(v),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 9, 10, 11),
                    child: Text(v.label,
                        style: context.t.label.copyWith(color: v == value ? c.text : c.textMuted)),
                  ),
                ),
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 0,
                  child: AnimatedContainer(
                    duration: AppMotion.base,
                    curve: AppMotion.curve,
                    height: 2,
                    color: v == value ? c.accent : c.accent.withOpacity(0),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _Unknown extends StatelessWidget {
  final String id;
  final VoidCallback onFind;
  final VoidCallback onSources;
  const _Unknown({required this.id, required this.onFind, required this.onSources});

  @override
  Widget build(BuildContext context) => StateMessage(
        icon: Icons.search_off,
        tone: Tone.unknown,
        title: '$id is not in this estate',
        message: 'It may have been renamed or removed, or its source has not been synced. '
            'That is different from having no consumers.',
        action: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          FilledButton(onPressed: onFind, child: const Text('Find another API')),
          OutlinedButton(onPressed: onSources, child: const Text('Go to Sources')),
        ]),
      );
}

/// Governance findings that name this API, one click from the header.
class _Decisions extends StatefulWidget {
  final ApiClient api;
  final String apiId;
  final Object revision;
  const _Decisions({required this.api, required this.apiId, required this.revision});

  @override
  State<_Decisions> createState() => _DecisionsState();
}

class _DecisionsState extends State<_Decisions> {
  List<InsightFinding> _findings = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _Decisions old) {
    super.didUpdateWidget(old);
    if (!identical(old.revision, widget.revision)) _load();
  }

  Future<void> _load() async {
    try {
      final all = await widget.api.insights();
      if (!mounted) return;
      setState(() => _findings = all.where((f) => f.apis.contains(widget.apiId)).toList());
    } catch (_) {
      // The map already reports a failure to load findings.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_findings.isEmpty) return const SizedBox.shrink();
    final c = context.c;
    return MenuAnchor(
      alignmentOffset: const Offset(-180, 6),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.raised),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shadowColor: WidgetStatePropertyAll(c.shadow),
        elevation: const WidgetStatePropertyAll(10),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10), side: BorderSide(color: c.line))),
      ),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: SizedBox(
            width: 320,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Needs a decision', style: context.t.heading),
              for (final f in _findings) ...[
                const SizedBox(height: 12),
                Text(f.title, style: context.t.label.copyWith(height: 1.4)),
                const SizedBox(height: 2),
                Text(f.detail, style: context.t.small),
              ],
            ]),
          ),
        ),
      ],
      builder: (_, menu, __) => Tooltip(
        message: 'Findings that involve this API',
        child: TextButton.icon(
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          icon: const Icon(Icons.flag_outlined),
          label: Text('${_findings.length}'),
        ),
      ),
    );
  }
}

class _AnypointMenu extends StatelessWidget {
  final Future<AnypointLinks> links;
  const _AnypointMenu({required this.links});

  @override
  Widget build(BuildContext context) => FutureBuilder<AnypointLinks>(
        future: links,
        builder: (context, snap) {
          final l = snap.data;
          if (l == null || l.isEmpty) return const SizedBox.shrink();
          return PopupMenuButton<String>(
            tooltip: 'Open in Anypoint',
            offset: const Offset(0, 40),
            icon: const Icon(Icons.open_in_new, size: 18),
            onSelected: openExternal,
            itemBuilder: (_) => [
              for (final (url, label) in [
                (l.exchange, 'Open in Exchange'),
                (l.apiManager, 'Open in API Manager'),
                (l.designCenter, 'Open in Design Center'),
              ])
                if (url != null) PopupMenuItem(value: url, height: 40, child: Text(label)),
            ],
          );
        },
      );
}

class _History extends StatefulWidget {
  final ApiClient api;
  final String apiId;
  final Object revision;
  final VoidCallback onCheck;
  const _History(
      {required this.api, required this.apiId, required this.revision, required this.onCheck});

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  List<ChangelogEntry>? _entries;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _History old) {
    super.didUpdateWidget(old);
    if (!identical(old.revision, widget.revision)) _load();
  }

  Future<void> _load() async {
    try {
      final entries = await widget.api.changelog(api: widget.apiId);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    if (entries == null) {
      if (_error != null) return ApiErrorState(error: _error!, onRetry: _load);
      return const AppPanel(
          child: Align(alignment: Alignment.topLeft, child: SkeletonList(rows: 5)));
    }
    if (entries.isEmpty) {
      return EmptyState(
        icon: Icons.history,
        title: 'No changes recorded yet',
        message: 'Every change you check on this API is written up here for you.',
        action: OutlinedButton(onPressed: widget.onCheck, child: const Text('Check a change')),
      );
    }
    return ChangelogView(entries: entries, showApi: false);
  }
}

enum _Scope { all, pinned, breaking }

/// The way in: every API in the estate, most relevant first.
class _Chooser extends StatefulWidget {
  final GraphDto graph;
  final bool checking;
  final ValueChanged<String> onPick;
  final VoidCallback onSources;
  const _Chooser(
      {required this.graph, required this.checking, required this.onPick, required this.onSources});

  @override
  State<_Chooser> createState() => _ChooserState();
}

class _ChooserState extends State<_Chooser> {
  final _query = TextEditingController();
  _Scope _scope = _Scope.all;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Pins.instance,
        builder: (context, _) => PageFrame(
          title: widget.checking ? 'Which API are you changing?' : 'API hub',
          subtitle: widget.checking
              ? 'Pick it, then compare your changed spec with the current one.'
              : 'Pick an API to see who calls it, which fields they read, and what a change '
                  'would break.',
          fill: true,
          child: _body(context),
        ),
      );

  Widget _body(BuildContext context) {
    final apis = widget.graph.nodes.where((n) => n.api).toList();
    if (apis.isEmpty) {
      return EmptyState(
        icon: Icons.api_outlined,
        title: 'No APIs yet',
        message: 'Connect Anypoint or add a repository, then run a sync.',
        action: FilledButton(onPressed: widget.onSources, child: const Text('Go to Sources')),
      );
    }
    final breaking = {
      for (final e in widget.graph.edges)
        if (e.risk == 'breaking') e.to,
    };
    final pins = Pins.instance.pinned;
    int rank(GraphNode n) => pins.contains(n.id) ? 0 : (breaking.contains(n.id) ? 1 : 2);
    final q = _query.text.trim().toLowerCase();
    final shown = [
      for (final n in apis)
        if ((q.isEmpty ||
                n.label.toLowerCase().contains(q) ||
                (n.ownerTeam ?? '').toLowerCase().contains(q)) &&
            switch (_scope) {
              _Scope.all => true,
              _Scope.pinned => pins.contains(n.id),
              _Scope.breaking => breaking.contains(n.id),
            })
          n,
    ]..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        if (byRank != 0) return byRank;
        final byUse = b.dependedOnBy.compareTo(a.dependedOnBy);
        return byUse != 0 ? byUse : a.id.compareTo(b.id);
      });

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 760;
      final filter = FilterField(
        controller: _query,
        hint: 'Filter by API or team',
        autofocus: wide,
        onChanged: () => setState(() {}),
        onSubmitted: () {
          if (shown.isNotEmpty) widget.onPick(shown.first.id);
        },
      );
      final scope = Segmented<_Scope>(
        expand: !wide,
        value: _scope,
        onChanged: (v) => setState(() => _scope = v),
        options: [
          (_Scope.all, 'All ${apis.length}'),
          (_Scope.pinned, 'Pinned'),
          (_Scope.breaking, 'Breaking'),
        ],
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (wide)
          Row(children: [
            SizedBox(width: 320, child: filter),
            const SizedBox(width: 12),
            scope,
          ])
        else ...[
          filter,
          const SizedBox(height: 10),
          scope,
        ],
        const SizedBox(height: 14),
        Expanded(
          child: AppPanel(
            padding: EdgeInsets.zero,
            child: shown.isEmpty
                ? _nothing(context, q)
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (wide) ...[const _HeadRow(), const Divider()],
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.all(8),
                        itemCount: shown.length,
                        itemBuilder: (context, i) => _ApiTile(
                          node: shown[i],
                          breaking: breaking.contains(shown[i].id),
                          wide: wide,
                          onTap: () => widget.onPick(shown[i].id),
                        ),
                      ),
                    ),
                  ]),
          ),
        ),
      ]);
    });
  }

  Widget _nothing(BuildContext context, String q) => switch (_scope) {
        _ when q.isNotEmpty => EmptyState(
            icon: Icons.search_off,
            title: 'No API matches “${_query.text.trim()}”',
            action: OutlinedButton(
                onPressed: () => setState(() {
                      _query.clear();
                      _scope = _Scope.all;
                    }),
                child: const Text('Clear filters')),
          ),
        _Scope.pinned => const EmptyState(
            icon: Icons.push_pin_outlined,
            title: 'Nothing pinned yet',
            message: 'Pin the APIs you own and they lead every list, in this browser.',
          ),
        _ => const StateMessage(
            icon: Icons.check_circle_outline,
            tone: Tone.safe,
            title: 'No breaking changes in flight',
          ),
      };
}

const _layerCol = 150.0;
const _teamCol = 170.0;
const _countCol = 92.0;
const _pinCol = 44.0;

class _HeadRow extends StatelessWidget {
  const _HeadRow();

  @override
  Widget build(BuildContext context) {
    final style = context.t.caption;
    return Padding(
      padding: const EdgeInsets.fromLTRB(37, 10, 10, 10),
      child: Row(children: [
        Expanded(child: Text('API', style: style)),
        SizedBox(width: _layerCol, child: Text('Layer', style: style)),
        SizedBox(width: _teamCol, child: Text('Team', style: style)),
        SizedBox(
            width: _countCol, child: Text('Consumers', textAlign: TextAlign.right, style: style)),
        SizedBox(width: _countCol, child: Text('Calls', textAlign: TextAlign.right, style: style)),
        const SizedBox(width: _pinCol),
      ]),
    );
  }
}

class _ApiTile extends StatelessWidget {
  final GraphNode node;
  final bool breaking;
  final bool wide;
  final VoidCallback onTap;
  const _ApiTile(
      {required this.node, required this.breaking, required this.wide, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final name = Row(children: [
      Flexible(
        child:
            Text(node.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.item),
      ),
      if (breaking) ...[
        const SizedBox(width: 8),
        const Tag('Breaking', tone: Tone.breaking, verdict: true),
      ],
    ]);
    final number = context.t.small.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Tappable(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, wide ? 3 : 8, wide ? 2 : 0, wide ? 3 : 8),
        child: Row(children: [
          LayerMark(node.layer),
          const SizedBox(width: 10),
          if (wide) ...[
            Expanded(child: Padding(padding: const EdgeInsets.only(right: 12), child: name)),
            SizedBox(
                width: _layerCol,
                child: Text(layerName(node.layer),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.small)),
            SizedBox(
                width: _teamCol,
                child: Text(node.ownerTeam ?? 'No owner',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.small)),
            SizedBox(
                width: _countCol,
                child: Text('${node.dependedOnBy}', textAlign: TextAlign.right, style: number)),
            SizedBox(
                width: _countCol,
                child: Text('${node.dependsOn}', textAlign: TextAlign.right, style: number)),
            SizedBox(
                width: _pinCol,
                child: Align(alignment: Alignment.centerRight, child: PinButton(api: node.id))),
          ] else ...[
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                name,
                Text(
                    '${layerName(node.layer)}, ${node.dependedOnBy} '
                    'consumer${node.dependedOnBy == 1 ? '' : 's'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.caption),
              ]),
            ),
            PinButton(api: node.id),
          ],
        ]),
      ),
    );
  }
}
