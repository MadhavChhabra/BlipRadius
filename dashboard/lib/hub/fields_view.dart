import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/connection_row.dart';
import '../widgets/skeleton.dart';
import 'spec_slot.dart';

/// Every field this API has and who reads it, taken from the recorded spec.
class FieldsView extends StatefulWidget {
  final ApiClient api;
  final String apiId;
  final GraphDto graph;
  final String? endpoint;
  final String? field;
  final void Function(String endpoint, String field) onSelect;
  final ValueChanged<String> onOpen;

  const FieldsView({
    super.key,
    required this.api,
    required this.apiId,
    required this.graph,
    required this.endpoint,
    required this.field,
    required this.onSelect,
    required this.onOpen,
  });

  @override
  State<FieldsView> createState() => _FieldsViewState();
}

class _FieldsViewState extends State<FieldsView> {
  final _source = SpecSource();
  final _query = TextEditingController();
  LatestSpec? _recorded;
  PropagationResult? _result;
  Object? _error;
  bool _busy = true;
  bool _choosing = false;
  bool _readOnly = true;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _source.addListener(_onSource);
    _start();
  }

  @override
  void didUpdateWidget(covariant FieldsView old) {
    super.didUpdateWidget(old);
    // A sync or an analysis can add readers, or record a newer spec.
    if (!identical(old.graph, widget.graph) && !_choosing) _start();
  }

  @override
  void dispose() {
    _source.dispose();
    _query.dispose();
    super.dispose();
  }

  void _onSource() {
    if (mounted && _choosing) setState(() {});
  }

  Future<void> _start() async {
    final run = ++_run;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final recorded = await widget.api.latestSpec(widget.apiId);
      if (!mounted || run != _run) return;
      final own = !_source.isEmpty && _source.origin != null && _recorded != null
          ? _source.origin != recordedLabel(_recorded!)
          : !_source.isEmpty;
      _recorded = recorded;
      if (!own && recorded != null) {
        _source.set(recorded.spec, origin: recordedLabel(recorded));
      }
      if (_source.isEmpty) {
        setState(() {
          _busy = false;
          _choosing = true;
        });
        return;
      }
      await _scan(run);
    } catch (e) {
      if (!mounted || run != _run) return;
      setState(() {
        _busy = false;
        _error = e;
      });
    }
  }

  Future<void> _scan([int? from]) async {
    final run = from ?? ++_run;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.propagate(api: widget.apiId, spec: _source.text);
      if (!mounted || run != _run) return;
      setState(() {
        _result = result;
        _busy = false;
        _choosing = false;
        // With no readers at all, the filtered list would open empty.
        if (result.items.every((f) => f.consumerCount == 0)) _readOnly = false;
      });
    } catch (e) {
      if (!mounted || run != _run) return;
      setState(() {
        _busy = false;
        _error = e;
      });
    }
  }

  static bool _same(PropagationField f, String? endpoint, String? field) =>
      f.endpoint == endpoint && f.field == field;

  List<PropagationField> get _shown {
    final q = _query.text.trim().toLowerCase();
    return [
      for (final f in _result!.items)
        if (_same(f, widget.endpoint, widget.field) && q.isEmpty ||
            (!_readOnly || f.consumerCount > 0) &&
                (q.isEmpty ||
                    f.field.toLowerCase().contains(q) ||
                    f.endpoint.toLowerCase().contains(q)))
          f,
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (_choosing) return _chooser(context);
    if (_result == null) {
      if (_error != null) return ApiErrorState(error: _error!, onRetry: _start);
      return const AppPanel(child: Align(alignment: Alignment.topLeft, child: SkeletonList(rows: 6)));
    }
    return _results(context, _result!);
  }

  Widget _chooser(BuildContext context) => AppPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(_recorded == null ? 'No spec recorded for this API yet' : 'Use another spec',
              style: context.t.heading),
          const SizedBox(height: 3),
          Text('Add its OpenAPI or RAML spec to see which apps read each field.',
              style: context.t.small),
          const SizedBox(height: 14),
          Expanded(
            child: SpecSlot(
              api: widget.api,
              title: 'Spec',
              hint: 'Paste OpenAPI or RAML here, or load a file',
              source: _source,
              recorded: _recorded,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            InlineError(error: _error!),
          ],
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
                onPressed: _busy || _source.isEmpty ? null : _scan,
                child: Text(_busy ? 'Looking up readers' : 'Show who reads each field')),
            if (_result != null)
              OutlinedButton(
                  onPressed: () => setState(() => _choosing = false), child: const Text('Cancel')),
          ]),
        ]),
      );

  Widget _results(BuildContext context, PropagationResult r) {
    final shown = _shown;
    PropagationField? selected;
    for (final f in shown) {
      if (_same(f, widget.endpoint, widget.field)) selected = f;
    }
    final read = r.confirmedFields;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 860;
      if (wide) selected ??= shown.isEmpty ? null : shown.first;

      final filter = FilterField(
          controller: _query, hint: 'Filter fields', onChanged: () => setState(() {}));
      final scope = Segmented<bool>(
        value: _readOnly,
        onChanged: (v) => setState(() => _readOnly = v),
        options: const [(true, 'In use'), (false, 'All fields')],
      );
      final another = TextButton(
          onPressed: () => setState(() => _choosing = true), child: const Text('Use another spec'));

      final summary = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            read == 0
                ? 'No app is confirmed to use any of these ${r.fields} fields.'
                : '$read of ${r.fields} fields are confirmed in use.',
            style: context.t.label),
        Text(
            [
              if (_source.origin != null) 'Spec: ${_source.origin}.',
              if (r.unknownConsumers > 0)
                '${r.unknownConsumers} consumer${r.unknownConsumers == 1 ? ' has' : 's have'} no '
                    'field data and could read any of them.',
            ].join(' '),
            style: context.t.small),
      ]);

      final nothing = Padding(
        padding: const EdgeInsets.all(18),
        child: Text(
            _query.text.trim().isEmpty
                ? 'No field here has a known reader.'
                : 'No field matches “${_query.text.trim()}”.',
            style: context.t.small),
      );

      if (!wide) {
        return CustomScrollView(slivers: [
          SliverList.list(children: [
            summary,
            const SizedBox(height: 12),
            filter,
            const SizedBox(height: 10),
            Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [scope, another]),
            const SizedBox(height: 12),
            if (shown.isEmpty) nothing,
          ]),
          SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, i) {
              final f = shown[i];
              final open = identical(f, selected);
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Divider(),
                _FieldRow(
                    field: f,
                    selected: open,
                    onTap: () => widget.onSelect(f.endpoint, f.field)),
                if (open)
                  Padding(padding: const EdgeInsets.only(bottom: 14), child: _detail(context, f)),
              ]);
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ]);
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: summary),
          const SizedBox(width: 12),
          another,
        ]),
        const SizedBox(height: 14),
        Expanded(
          child: AppPanel(
            padding: EdgeInsets.zero,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                width: box.maxWidth >= 1080 ? 420 : 340,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Expanded(child: filter),
                      const SizedBox(width: 8),
                      scope,
                    ]),
                  ),
                  const Divider(),
                  Expanded(
                    child: shown.isEmpty
                        ? Align(alignment: Alignment.topLeft, child: nothing)
                        : ListView.builder(
                            padding: const EdgeInsets.all(8),
                            itemCount: shown.length,
                            itemBuilder: (context, i) => _FieldRow(
                              field: shown[i],
                              selected: identical(shown[i], selected),
                              onTap: () => widget.onSelect(shown[i].endpoint, shown[i].field),
                            ),
                          ),
                  ),
                ]),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: selected == null
                    ? const SizedBox.shrink()
                    : SingleChildScrollView(
                        key: ObjectKey(selected),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: _detail(context, selected!, heading: true),
                      ),
              ),
            ]),
          ),
        ),
      ]);
    });
  }

  Widget _detail(BuildContext context, PropagationField f, {bool heading = false}) {
    String layer(String id) => widget.graph.nodes
        .firstWhere((n) => n.id == id,
            orElse: () => GraphNode(id, id, 'UNKNOWN', false, 0, 0, null, const []))
        .layer;
    const side = EdgeInsets.symmetric(horizontal: 18);
    final readers = [...f.downstream]..sort((a, b) {
        if (a.fieldConfirmed != b.fieldConfirmed) return a.fieldConfirmed ? -1 : 1;
        return a.consumer.compareTo(b.consumer);
      });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (heading)
        Padding(
          padding: side,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SelectableText(f.field,
                style: context.t.mono.copyWith(fontSize: 16, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            Row(children: [
              Flexible(child: EndpointLabel(f.endpoint, maxLines: 2)),
              const SizedBox(width: 8),
              Text(f.isRequest ? 'request' : 'response', style: context.t.small),
            ]),
          ]),
        ),
      Padding(
        padding: side.copyWith(top: heading ? 14 : 0, bottom: 6),
        child: Row(children: [
          Expanded(child: Text(_explain(f), style: context.t.body)),
          if (readers.isNotEmpty)
            CopyButton(compact: true, label: 'Copy heads-up message', text: () => _plan(f)),
        ]),
      ),
      for (final d in readers)
        ConnectionRow(
          name: d.consumer,
          layer: layer(d.consumer),
          evidence: d.fieldConfirmed ? Evidence.confirmed : Evidence.unknown,
          note: switch ((f.isRequest, d.fieldConfirmed)) {
            (true, true) => 'Sends this field',
            (true, false) => 'Has access. Ask whether they call this endpoint.',
            (false, true) => 'Reads this field',
            (false, false) => 'No field data. Ask whether they read it.',
          },
          team: d.ownerTeam,
          reviewers: d.reviewers,
          slack: d.slackChannel,
          repo: d.sourceRepo,
          onTap: () => widget.onOpen(d.consumer),
        ),
      if (f.upstream.isNotEmpty) ...[
        Padding(
          padding: side.copyWith(top: 16, bottom: 4),
          child: Text('Where it comes from', style: context.t.heading),
        ),
        for (final u in f.upstream)
          ConnectionRow(
            name: u.api ?? 'Unknown API',
            layer: layer(u.api ?? ''),
            uses: [
              [if (u.endpoint != null) u.endpoint!, if (u.field != null) u.field!].join(' · '),
            ],
            onTap: u.api == null ? null : () => widget.onOpen(u.api!),
          ),
      ],
    ]);
  }

  static String _explain(PropagationField f) {
    if (f.consumerCount == 0) return 'Nothing in this estate is known to use this field.';
    if (f.isRequest) {
      if (f.confirmedCount == 0) {
        return 'No confirmed caller, but some consumers have access. Ask before changing it.';
      }
      return 'Callers send this field. If it changes or becomes required, every confirmed one must update.';
    }
    if (f.confirmedCount == 0) {
      return 'No confirmed reader, but some consumers have no field data. Ask before changing it.';
    }
    return 'Removing or changing this field breaks the apps confirmed below.';
  }

  String _plan(PropagationField f) {
    String line(ConsumerDto d, String ask) => '- [ ] ${d.consumer}'
        '${d.ownerTeam == null ? '' : ' (${d.ownerTeam})'}: $ask'
        '${d.reviewers.isEmpty ? '' : ' ${d.reviewers.map((r) => '@${personName(r)}').join(' ')}'}';
    final b = StringBuffer(
        'Heads-up: "${f.field}" on ${widget.apiId} ${f.endpoint} is changing\n\n');
    for (final d in f.downstream) {
      b.writeln(line(
          d,
          switch ((f.isRequest, d.fieldConfirmed)) {
            (true, true) => 'update the request you send',
            (true, false) => 'do you call this endpoint?',
            (false, true) => 'you read this field',
            (false, false) => 'do you read this field?',
          }));
    }
    return b.toString();
  }
}

class _FieldRow extends StatelessWidget {
  final PropagationField field;
  final bool selected;
  final VoidCallback onTap;
  const _FieldRow({required this.field, required this.selected, required this.onTap});

  Tag get _verdict {
    final f = field;
    if (f.consumerCount == 0) return const Tag('Unused');
    if (f.isRequest && f.confirmedCount > 0) {
      return Tag('${f.confirmedCount} send it', icon: Icons.north_east);
    }
    if (f.confirmedCount > 0) {
      return Tag('${f.confirmedCount} read it', icon: Icons.check);
    }
    return Tag('${f.unknownCount} unknown', tone: Tone.unknown, verdict: true);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Tappable(
          selected: selected,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(field.field,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.mono.copyWith(fontWeight: FontWeight.w500)),
                  Text.rich(
                      TextSpan(children: [
                        TextSpan(text: field.endpoint),
                        TextSpan(
                            text: field.isRequest ? '  request' : '  response',
                            style: context.t.caption),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.monoSmall),
                ]),
              ),
              const SizedBox(width: 8),
              _verdict,
            ]),
          ),
        ),
      );
}
