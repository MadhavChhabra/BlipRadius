import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/connection_row.dart';
import '../widgets/skeleton.dart';

/// Who calls this API and what it calls, for the whole API or one endpoint of it.
class ConnectionsView extends StatefulWidget {
  final ApiClient api;
  final String apiId;
  final GraphDto graph;

  /// Null for the whole API.
  final String? endpoint;
  final ValueChanged<String?> onEndpoint;
  final ValueChanged<String> onOpen;

  const ConnectionsView({
    super.key,
    required this.api,
    required this.apiId,
    required this.graph,
    required this.endpoint,
    required this.onEndpoint,
    required this.onOpen,
  });

  @override
  State<ConnectionsView> createState() => _ConnectionsViewState();
}

/// One side of the picture: heading, rows and an empty state.
class _Side {
  final String title;
  final String empty;
  final List<ConnectionRow> rows;
  final List<ConnectionRow> loose;
  const _Side(this.title, this.empty, this.rows, [this.loose = const []]);
  int get count => rows.length + loose.length;
}

class _ConnectionsViewState extends State<ConnectionsView> {
  late Future<EndpointInspect> _endpoints;
  Future<EndpointInspect>? _detail;
  Map<String, ManifestDto> _contacts = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ConnectionsView old) {
    super.didUpdateWidget(old);
    if (!identical(old.graph, widget.graph)) {
      _load();
    } else if (old.endpoint != widget.endpoint) {
      _loadDetail();
    }
  }

  void _load() {
    _endpoints = widget.api.inspectEndpoint(widget.apiId);
    _endpoints.ignore();
    _loadDetail();
    // Slack channels and repos are optional, so a failure here is ignored.
    widget.api.manifests().then((list) {
      if (mounted) setState(() => _contacts = {for (final m in list) m.consumer: m});
    }).catchError((_) {});
  }

  void _loadDetail() {
    final e = widget.endpoint;
    _detail = e == null ? null : widget.api.inspectEndpoint(widget.apiId, endpoint: e);
    _detail?.ignore();
  }

  GraphNode? _node(String id) {
    for (final n in widget.graph.nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  Map<String, String> get _riskFrom => {
        for (final e in widget.graph.edges)
          if (e.to == widget.apiId) e.from: e.risk,
      };

  ConnectionRow _row(
    String id, {
    required Evidence evidence,
    required List<String> uses,
    required String unknownNote,
    String? layer,
    String? team,
    List<String> reviewers = const [],
    String? slack,
    String? repo,
  }) {
    final node = _node(id);
    final contact = _contacts[id];
    final owners = reviewers.isNotEmpty ? reviewers : (node?.reviewers ?? const <String>[]);
    return ConnectionRow(
      name: node?.label ?? id,
      layer: node?.layer ?? layer ?? 'UNKNOWN',
      evidence: evidence,
      uses: uses,
      note: uses.isEmpty ? unknownNote : null,
      team: team ?? node?.ownerTeam,
      reviewers: owners,
      slack: slack ?? contact?.slackChannel,
      repo: repo ?? contact?.sourceRepo,
      onTap: () => widget.onOpen(id),
    );
  }

  static const _callerUnknown = 'No field data. Ask them what they use.';
  static const _calleeUnknown = 'Which endpoints it uses is not known.';

  static Evidence _evidence(String risk, bool proven) =>
      Evidence.of(atRisk: risk == 'breaking', proven: proven);

  (_Side, _Side) _wholeApi() {
    List<ConnectionRow> rows(bool callers) {
      final byId = <String, List<GraphEdge>>{};
      for (final e in widget.graph.edges) {
        if ((callers ? e.to : e.from) != widget.apiId) continue;
        (byId[callers ? e.from : e.to] ??= []).add(e);
      }
      final out = [
        for (final e in byId.entries)
          _row(
            e.key,
            evidence: e.value.any((x) => x.risk == 'breaking')
                ? _evidence('breaking', e.value.any((x) => x.risk == 'breaking' && x.fieldLevel))
                : _evidence('none', e.value.every((x) => x.fieldLevel)),
            uses: knownUses([for (final x in e.value) ...x.via]),
            unknownNote: callers ? _callerUnknown : _calleeUnknown,
          ),
      ];
      return out..sort(_worstFirst);
    }

    return (
      _Side('Who calls it', 'Nothing in this estate calls this API.', rows(true)),
      _Side('What it calls', 'This API does not call anything in this estate.', rows(false)),
    );
  }

  static int _worstFirst(ConnectionRow a, ConnectionRow b) {
    final byEvidence = a.evidence!.index.compareTo(b.evidence!.index);
    return byEvidence != 0 ? byEvidence : a.name.compareTo(b.name);
  }

  (_Side, _Side) _oneEndpoint(EndpointInspect d) {
    final risk = _riskFrom;
    List<ConnectionRow> calls(List<EndpointProducer> list) {
      final byApi = <String, List<EndpointProducer>>{};
      for (final p in list) {
        (byApi[p.api] ??= []).add(p);
      }
      return [
        for (final e in byApi.entries)
          _row(
            e.key,
            layer: e.value.first.layer,
            evidence:
                e.value.any((p) => p.fields.isNotEmpty) ? Evidence.confirmed : Evidence.unknown,
            uses: [
              for (final p in e.value)
                if (p.endpoint.trim().isNotEmpty && p.endpoint.trim() != '*')
                  p.fields.isEmpty ? p.endpoint : '${p.endpoint} · ${p.fields.join(', ')}',
            ],
            unknownNote: _calleeUnknown,
          ),
      ]..sort(_worstFirst);
    }

    return (
      _Side(
          'Who calls it',
          'Nothing we have scanned calls this endpoint.',
          [
            for (final c in d.calledBy)
              _row(
                c.consumer,
                layer: c.layer,
                // Only mark callers known to read this endpoint.
                evidence: _evidence(
                    c.fields.isEmpty ? 'none' : (risk[c.consumer] ?? 'none'), c.fields.isNotEmpty),
                uses: [
                  if (c.fields.isNotEmpty)
                    c.viaEndpoint == null
                        ? c.fields.join(', ')
                        : '${c.viaEndpoint} · ${c.fields.join(', ')}'
                  else if (c.viaEndpoint != null)
                    c.viaEndpoint!,
                ],
                unknownNote: _callerUnknown,
                team: c.ownerTeam,
                reviewers: c.reviewers,
                slack: c.slackChannel,
                repo: c.sourceRepo,
              ),
          ]..sort(_worstFirst)),
      _Side('What it calls', 'This endpoint calls nothing we have scanned.', calls(d.calls),
          calls(d.appLevelCalls)),
    );
  }

  Widget _sides(Widget Function(_Side callers, _Side calls) build) {
    if (_detail == null) {
      final (callers, calls) = _wholeApi();
      return build(callers, calls);
    }
    return AsyncView<EndpointInspect>(
      future: _detail!,
      onRetry: () => setState(_loadDetail),
      builder: (_, d) {
        final (callers, calls) = _oneEndpoint(d);
        return build(callers, calls);
      },
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
        final list = _EndpointList(
          endpoints: _endpoints,
          selected: widget.endpoint,
          onSelect: widget.onEndpoint,
          onRetry: () => setState(_load),
          dropdown: !wide,
        );
        if (!wide) {
          return SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              list,
              const SizedBox(height: 14),
              _sides((callers, calls) => AppPanel(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      ..._content(context, callers),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
                      ..._content(context, calls),
                    ]),
                  )),
            ]),
          );
        }
        return AppPanel(
          padding: EdgeInsets.zero,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: box.maxWidth >= 1080 ? 280 : 240, child: list),
            const VerticalDivider(width: 1),
            Expanded(
              child: _sides((callers, calls) => Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _pane(context, callers)),
                      const VerticalDivider(width: 1),
                      Expanded(child: _pane(context, calls)),
                    ],
                  )),
            ),
          ]),
        );
      });

  Widget _pane(BuildContext context, _Side side) => SingleChildScrollView(
        key: ValueKey('${side.title}:${widget.endpoint}'),
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: _content(context, side)),
      );

  List<Widget> _content(BuildContext context, _Side side) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
          child: Row(children: [
            Expanded(child: Text(side.title, style: context.t.heading)),
            Text('${side.count}', style: context.t.small),
          ]),
        ),
        if (side.count == 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Text(side.empty, style: context.t.small),
          ),
        ...side.rows,
        if (side.loose.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(18, side.rows.isEmpty ? 2 : 14, 18, 4),
            child: Text('Called by this API, but which endpoint triggers it is not known:',
                style: context.t.small),
          ),
          ...side.loose,
        ],
      ];
}

class _EndpointList extends StatelessWidget {
  final Future<EndpointInspect> endpoints;
  final String? selected;
  final ValueChanged<String?> onSelect;
  final VoidCallback onRetry;
  final bool dropdown;
  const _EndpointList({
    required this.endpoints,
    required this.selected,
    required this.onSelect,
    required this.onRetry,
    required this.dropdown,
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<EndpointInspect>(
        future: endpoints,
        builder: (context, snap) {
          final names = [
            for (final e in snap.data?.endpoints ?? const <String>[])
              if (e.trim().isNotEmpty && e.trim() != '*') e,
          ];
          if (selected != null && snap.hasData && !names.contains(selected)) names.add(selected!);

          if (dropdown) {
            return Padding(
              // The label sits on the border, above the field's own box.
              padding: const EdgeInsets.only(top: 8),
              child: DropdownButtonFormField<String>(
                value: names.contains(selected) ? selected : '*',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Showing'),
                items: [
                  for (final e in ['*', ...names])
                    DropdownMenuItem(value: e, child: EndpointLabel(e)),
                ],
                onChanged: (v) => onSelect(v == '*' ? null : v),
              ),
            );
          }

          return ListView(padding: const EdgeInsets.fromLTRB(8, 10, 8, 14), children: [
            _item(context, null, 'Whole API'),
            if (snap.connectionState != ConnectionState.done)
              const SkeletonList(rows: 3, padding: EdgeInsets.all(10))
            else if (snap.hasError)
              Padding(
                  padding: const EdgeInsets.all(10),
                  child: InlineError(error: snap.error!, onRetry: onRetry))
            else if (names.isEmpty)
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                    'No endpoints recorded yet. Add this API\'s repository in Sources, or check a '
                    'change on it, to see them here.',
                    style: context.t.small),
              )
            else
              for (final e in names) _item(context, e, e),
          ]);
        },
      );

  Widget _item(BuildContext context, String? endpoint, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Semantics(
          selected: endpoint == selected,
          button: true,
          child: Tappable(
            selected: endpoint == selected,
            onTap: () => onSelect(endpoint),
            tooltip: label.length > 30 ? label : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Align(alignment: Alignment.centerLeft, child: EndpointLabel(endpoint ?? '*')),
            ),
          ),
        ),
      );
}
