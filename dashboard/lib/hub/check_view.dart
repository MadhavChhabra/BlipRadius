import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/changelog_view.dart';
import '../widgets/connection_row.dart';
import '../widgets/spec_diff.dart';
import 'spec_slot.dart';

/// Compares a changed spec with the current one: what breaks, who to tell and the next version.
class CheckView extends StatefulWidget {
  final ApiClient api;
  final String apiId;
  final String Function(String id) layerOf;
  final ValueChanged<String> onOpen;
  const CheckView(
      {super.key,
      required this.api,
      required this.apiId,
      required this.layerOf,
      required this.onOpen});

  @override
  State<CheckView> createState() => _CheckViewState();
}

enum _Show { changes, changelog, diff }

class _CheckViewState extends State<CheckView> {
  final _before = SpecSource();
  final _after = SpecSource();
  LatestSpec? _recorded;
  AnalyzeResult? _result;
  (String, String) _compared = ('', '');
  Object? _error;
  bool _busy = false;
  _Show _show = _Show.changes;

  @override
  void initState() {
    super.initState();
    _before.addListener(_changed);
    _after.addListener(_changed);
    _prefill();
  }

  @override
  void dispose() {
    _before.dispose();
    _after.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() => _error = null);
  }

  Future<void> _prefill() async {
    try {
      final recorded = await widget.api.latestSpec(widget.apiId);
      if (!mounted || recorded == null) return;
      setState(() => _recorded = recorded);
      if (_before.isEmpty) _before.set(recorded.spec, origin: recordedLabel(recorded));
    } catch (_) {
      // Pasting still works without the recorded spec.
    }
  }

  Future<void> _check() async {
    final specs = (_before.text, _after.text);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result =
          await widget.api.analyze(api: widget.apiId, oldSpec: specs.$1, newSpec: specs.$2);
      if (!mounted) return;
      setState(() {
        _result = result;
        _compared = specs;
        _busy = false;
        _show = _Show.changes;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: context.reduceMotion ? Duration.zero : AppMotion.base,
        switchInCurve: Curves.easeOut,
        layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand, children: [...previous, if (current != null) current]),
        child: _result == null ? _inputs(context) : _outcome(context, _result!),
      );

  Widget _inputs(BuildContext context) {
    final ready = !_before.isEmpty && !_after.isEmpty;
    return AppPanel(
      key: const ValueKey('inputs'),
      child: LayoutBuilder(builder: (context, box) {
        final before = SpecSlot(
          api: widget.api,
          title: 'Before',
          hint: 'Paste the spec that is live today, or load it',
          source: _before,
          recorded: _recorded,
        );
        final after = SpecSlot(
          api: widget.api,
          title: 'After',
          hint: 'Paste your changed OpenAPI or RAML spec, or load it',
          source: _after,
        );
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: box.maxWidth >= 640
                ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: before),
                    const SizedBox(width: 20),
                    Expanded(child: after),
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: before),
                    const SizedBox(height: 10),
                    Expanded(child: after),
                  ]),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            InlineError(
                error: _error!,
                inputTitle: 'One of these specs could not be read',
                onRetry: ready && !_busy ? _check : null),
          ],
          const SizedBox(height: 14),
          Row(children: [
            FilledButton(
              onPressed: _busy || !ready ? null : _check,
              child: const Text('Check this change'),
            ),
            const SizedBox(width: 12),
            if (_busy) ...[
              const BrandMark(size: 22, live: true),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                  _busy
                      ? 'Comparing the two specs'
                      : (_before.isEmpty
                          ? 'Add the current spec and your changed one.'
                          : (_after.isEmpty ? 'Add your changed spec to compare.' : '')),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.t.small),
            ),
          ]),
        ]);
      }),
    );
  }

  Widget _outcome(BuildContext context, AnalyzeResult r) => LayoutBuilder(
      key: const ValueKey('outcome'),
      builder: (context, box) {
        final verdict = _Verdict(
          advice: versionAdvice(specVersion(_compared.$1), specVersion(_compared.$2),
              r.advisory.recommendedBump),
          result: r,
          layerOf: widget.layerOf,
          onOpen: widget.onOpen,
          onEdit: () => setState(() => _result = null),
        );
        final picker = Segmented<_Show>(
          value: _show,
          onChanged: (v) => setState(() => _show = v),
          options: [
            (_Show.changes, 'Changes (${r.impacts.length})'),
            (_Show.changelog, 'Changelog'),
            (_Show.diff, 'Spec diff'),
          ],
        );
        final copy = _show == _Show.changelog
            ? CopyButton(compact: true, label: 'Copy Markdown', text: () => r.changelog)
            : null;

        Widget content() => switch (_show) {
              _Show.changes => _Changes(r.impacts, onOpen: widget.onOpen),
              _Show.changelog => ChangelogBody(
                  markdown: r.changelog, api: r.api, version: r.advisory.nextVersion),
              _Show.diff => SpecDiffView(oldText: _compared.$1, newText: _compared.$2),
            };

        if (box.maxWidth < 900) {
          return SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AppPanel(child: verdict),
              const SizedBox(height: 14),
              Align(alignment: Alignment.centerLeft, child: picker),
              const SizedBox(height: 14),
              AppPanel(child: content()),
              const SizedBox(height: 24),
            ]),
          );
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 340,
            child: AppPanel(
              padding: EdgeInsets.zero,
              child: SingleChildScrollView(padding: const EdgeInsets.all(18), child: verdict),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: AppPanel(
              padding: EdgeInsets.zero,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: SizedBox(
                    height: 36,
                    child: Row(children: [picker, const Spacer(), if (copy != null) copy]),
                  ),
                ),
                const Divider(),
                Expanded(
                  child: _show == _Show.diff
                      ? Padding(padding: const EdgeInsets.all(16), child: content())
                      : SingleChildScrollView(
                          key: ValueKey(_show),
                          padding: const EdgeInsets.all(18),
                          child: content(),
                        ),
                ),
              ]),
            ),
          ),
        ]);
      });
}

/// Someone a breaking change reaches, however many of the changes reach them.
class _Affected {
  final ConsumerDto who;
  bool confirmed;
  _Affected(this.who, this.confirmed);
}

class VersionAdvice {
  final String text;

  /// "1.0.0 to 2.0.0" when both ends are known.
  final String? release;
  const VersionAdvice(this.text, [this.release]);
}

/// Whether the changed spec's own version is a big enough step from the live one. [bump] is MAJOR,
/// MINOR, PATCH or NONE.
VersionAdvice? versionAdvice(String? before, String? after, String bump) {
  if (bump == 'NONE') return null;
  List<int>? parse(String? v) {
    final m = RegExp(r'^[vV]?(\d{1,9})(?:\.(\d{1,9}))?(?:\.(\d{1,9}))?').firstMatch(v ?? '');
    return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m.group(i) ?? '0')];
  }

  final size = bump.toLowerCase();
  final from = parse(before);
  if (from == null) return VersionAdvice('Needs a $size version');
  final need = switch (bump) {
    'MAJOR' => [from[0] + 1, 0, 0],
    'MINOR' => [from[0], from[1] + 1, 0],
    _ => [from[0], from[1], from[2] + 1],
  };
  final to = parse(after);
  var step = 0;
  if (to != null) {
    for (var i = 0; i < 3 && step == 0; i++) {
      step = to[i].compareTo(need[i]);
    }
    if (step >= 0) return VersionAdvice('$before to $after ($size)', '$before to $after');
  }
  final next = need.join('.');
  return VersionAdvice(
      after == null || after == before
          ? 'Needs a $size version, $next'
          : '$after is too small a step from $before. Needs $next',
      '$before to $next');
}

class _Verdict extends StatelessWidget {
  final AnalyzeResult result;
  final VersionAdvice? advice;
  final String Function(String id) layerOf;
  final ValueChanged<String> onOpen;
  final VoidCallback onEdit;
  const _Verdict(
      {required this.result,
      required this.advice,
      required this.layerOf,
      required this.onOpen,
      required this.onEdit});

  List<_Affected> get _affected {
    final byName = <String, _Affected>{};
    for (final i in result.impacts) {
      if (i.change.classification != 'BREAKING') continue;
      for (final d in i.downstream) {
        final known = byName.putIfAbsent(d.consumer, () => _Affected(d, d.fieldConfirmed));
        if (d.fieldConfirmed) known.confirmed = true;
      }
    }
    return byName.values.toList()
      ..sort((a, b) {
        if (a.confirmed != b.confirmed) return a.confirmed ? -1 : 1;
        return a.who.consumer.compareTo(b.who.consumer);
      });
  }

  (Tone, String, String) _headline(List<_Affected> affected) {
    final s = result.summary;
    String changes(int n, [String kind = '']) => '$n $kind${kind.isEmpty ? '' : ' '}'
        'change${n == 1 ? '' : 's'}';
    if (s.total == 0) return (Tone.safe, 'Nothing changed', 'The two specs describe the same API.');
    if (s.breaking == 0) {
      return (Tone.safe, 'Safe to ship',
          '${changes(s.total)}, none of them breaking. No consumer has to do anything.');
    }
    if (affected.isEmpty) {
      return (Tone.unknown, 'Breaking, with no known consumers',
          '${changes(s.breaking, 'breaking')}. Nobody in this estate is known to depend on what '
          'changed, but check for callers BlipRadius has not scanned.');
    }
    final sure = affected.where((a) => a.confirmed).length;
    if (sure == 0) {
      return (Tone.unknown, 'This might break someone',
          '${changes(s.breaking, 'breaking')}. ${affected.length} consumer'
          '${affected.length == 1 ? ' has' : 's have'} no field data, so ask before you ship.');
    }
    return (Tone.breaking, 'This breaks $sure consumer${sure == 1 ? '' : 's'}',
        '${changes(s.breaking, 'breaking')} to things they are confirmed to use.');
  }

  String _message(List<_Affected> affected) {
    final b = StringBuffer('Heads-up: a breaking change is planned for ${result.api}');
    if (advice?.release != null) b.write(' (${advice!.release})');
    b.writeln('\n');
    for (final i in result.impacts) {
      if (i.change.classification != 'BREAKING') continue;
      b.writeln('- ${i.change.endpoint ?? ''} ${i.change.description ?? i.change.kind}'.trimRight());
    }
    b.writeln('\nPlease confirm:');
    for (final x in affected) {
      final people = x.who.reviewers.map((r) => '@${personName(r)}').join(' ');
      b.writeln('- [ ] ${x.who.consumer}'
          '${x.who.ownerTeam == null ? '' : ' (${x.who.ownerTeam})'}'
          '${x.confirmed ? ': affected' : ': might be affected'} $people'.trimRight());
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final affected = _affected;
    final (tone, title, detail) = _headline(affected);
    final s = result.summary;
    final a = result.advisory;
    final riskTone = switch (a.riskLevel) {
      'CRITICAL' || 'HIGH' => Tone.breaking,
      'MEDIUM' => Tone.unknown,
      _ => Tone.neutral,
    };

    Widget fact(String label, Widget value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 84, child: Text(label, style: context.t.small)),
            Expanded(child: value),
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
          alignment: Alignment.centerLeft,
          child: VerdictIcon(tone, size: 34)),
      const SizedBox(height: 10),
      Semantics(header: true, child: Text(title, style: context.t.title)),
      const SizedBox(height: 4),
      Text(detail, style: context.t.body),
      const SizedBox(height: 14),
      if (advice != null)
        fact('Version', Text(advice!.text, style: context.t.label.copyWith(height: 1.5))),
      if (s.total > 0)
        fact(
          'Risk',
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                    value: (a.riskScore / 100).clamp(0, 1),
                    minHeight: 6,
                    backgroundColor: c.line,
                    color: riskTone == Tone.neutral ? c.safe : c.tone(riskTone).$1),
              ),
            ),
            const SizedBox(width: 10),
            Text('${a.riskScore} of 100', style: context.t.label.copyWith(height: 1.5)),
          ]),
        ),
      if (s.total > 0)
        fact(
          'Changes',
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (s.breaking > 0) Tag('${s.breaking} breaking', tone: Tone.breaking, verdict: true),
            if (s.additive > 0) Tag('${s.additive} added', tone: Tone.accent, verdict: true),
            if (s.safe > 0) Tag('${s.safe} safe', tone: Tone.safe, verdict: true),
          ]),
        ),
      if (affected.isNotEmpty) ...[
        const SizedBox(height: 14),
        const Divider(),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Text('Who to tell', style: context.t.heading)),
          CopyButton(
              compact: true, label: 'Copy heads-up message', text: () => _message(affected)),
        ]),
        for (final x in affected)
          ConnectionRow(
            inset: false,
            name: x.who.consumer,
            layer: layerOf(x.who.consumer),
            evidence: x.confirmed ? Evidence.breaking : Evidence.unknown,
            team: x.who.ownerTeam,
            reviewers: x.who.reviewers,
            slack: x.who.slackChannel,
            repo: x.who.sourceRepo,
            onTap: () => onOpen(x.who.consumer),
          ),
      ],
      const SizedBox(height: 16),
      OutlinedButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Edit the specs')),
    ]);
  }
}

class _Changes extends StatelessWidget {
  final List<Impact> impacts;
  final ValueChanged<String> onOpen;
  const _Changes(this.impacts, {required this.onOpen});

  static int _rank(Impact i) => switch (i.change.classification) {
        'BREAKING' => 0,
        'ADDITIVE' => 1,
        _ => 2,
      };

  @override
  Widget build(BuildContext context) {
    if (impacts.isEmpty) return Text('No differences found.', style: context.t.body);
    final sorted = [...impacts.indexed]..sort((a, b) {
        final byRank = _rank(a.$2).compareTo(_rank(b.$2));
        return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
      });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, (_, impact)) in sorted.indexed) ...[
        if (i > 0) const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Divider()),
        _change(context, impact),
      ],
    ]);
  }

  Widget _change(BuildContext context, Impact impact) {
    final c = context.c;
    final change = impact.change;
    final breaking = change.classification == 'BREAKING';
    final fix = change.remediation ?? '';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Tag.classification(change.classification),
        if (change.endpoint != null) ...[
          const SizedBox(width: 10),
          Expanded(child: EndpointLabel(change.endpoint!)),
        ],
      ]),
      const SizedBox(height: 8),
      SelectableText(change.description ?? change.kind,
          style: context.t.body.copyWith(color: c.text)),
      if (breaking && fix.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(children: [
            TextSpan(
                text: 'Ship it safely: ',
                style: context.t.small.copyWith(color: c.safe, fontWeight: FontWeight.w600)),
            TextSpan(text: fix),
          ]),
          style: context.t.small.copyWith(color: c.textSecondary),
        ),
      ],
      if (impact.downstream.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(breaking ? 'Affects' : 'Used by', style: context.t.small),
            for (final d in impact.downstream)
              _Name(d.consumer,
                  unsure: breaking && !d.fieldConfirmed, onTap: () => onOpen(d.consumer)),
          ],
        ),
      ],
      if (impact.upstream.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
            'Comes from ${impact.upstream.map((u) => [
                  u.api,
                  u.endpoint,
                  u.field,
                ].whereType<String>().join(' ')).join(', ')}',
            style: context.t.small),
      ],
    ]);
  }
}

class _Name extends StatelessWidget {
  final String name;
  final bool unsure;
  final VoidCallback onTap;
  const _Name(this.name, {required this.unsure, required this.onTap});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.tag),
          border: Border.all(color: context.c.lineStrong),
        ),
        child: Tappable(
          radius: AppRadius.tag,
          onTap: onTap,
          tooltip: unsure ? 'No field data, so this one might be affected' : 'Open in the API hub',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (unsure) ...[
                const VerdictIcon(Tone.unknown, size: 13),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.caption.copyWith(color: context.c.text)),
              ),
            ]),
          ),
        ),
      );
}
