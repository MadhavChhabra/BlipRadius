import 'package:flutter/material.dart';

import '../api.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/skeleton.dart';
import '../widgets/sync_progress.dart';

/// Shown while the estate is empty: connect Anypoint, add repositories, run the first sync.
class FirstRun extends StatefulWidget {
  final ApiClient api;
  final OpenFn open;
  final VoidCallback onDone;
  const FirstRun({super.key, required this.api, required this.open, required this.onDone});

  @override
  State<FirstRun> createState() => _FirstRunState();
}

class _FirstRunState extends State<FirstRun> {
  static const _anypointStep = 0, _reposStep = 1, _syncStep = 2;
  static const _listed = 4;

  late final SyncController _sync = SyncController(widget.api, onFinished: _syncFinished);
  final _panelKey = GlobalKey();

  SourcesStatus? _status;
  Object? _loadError;
  List<LocalCandidate> _candidates = const [];
  int _step = _anypointStep;

  @override
  void initState() {
    super.initState();
    _sync.addListener(_rebuild);
    _load();
  }

  @override
  void dispose() {
    _sync.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final s = await widget.api.sourcesStatus();
      final local = await widget.api.localCandidates();
      final running = await _sync.resume();
      if (!mounted) return;
      setState(() {
        _status = s;
        _candidates = local;
        _step = running || s.repos.isNotEmpty
            ? _syncStep
            : (s.anypointConfigured ? _reposStep : _anypointStep);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e);
    }
  }

  // Only invalidated on the way out. Doing it earlier would reload the host and lose the result.
  void _syncFinished() {
    final p = _sync.progress;
    final r = p?.result;
    if (p == null || !p.isDone) return;
    final cancelled = (p.phase ?? '').startsWith('Cancelled');
    if (r == null ? cancelled : !syncFoundSomething(r)) return;
    widget.api.invalidateGraph();
    widget.onDone();
  }

  void _go(int step) {
    _sync.dismiss();
    setState(() => _step = step);
  }

  void _startSync() {
    setState(() => _step = _syncStep);
    _sync.start();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 800;
        final pad = PageFrame.gutter(box.maxWidth);
        final intro = _intro(context);
        final panel = KeyedSubtree(key: _panelKey, child: AppPanel(child: _content(context)));
        return SingleChildScrollView(
          padding: EdgeInsets.all(pad),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                minHeight: box.hasBoundedHeight ? (box.maxHeight - pad * 2).clamp(0, 4000) : 0),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: wide
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 300, child: intro),
                        const SizedBox(width: AppSpacing.xxl),
                        Expanded(child: panel),
                      ])
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [intro, const SizedBox(height: AppSpacing.xl), panel]),
              ),
            ),
          ),
        );
      });

  Widget _intro(BuildContext context) {
    final s = _status;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const BrandMark(size: 44),
      const SizedBox(height: AppSpacing.lg),
      Semantics(header: true, child: Text('Map your estate', style: context.t.display)),
      const SizedBox(height: AppSpacing.sm),
      Text('Connect your sources once to see who breaks when an API changes.',
          style: context.t.body),
      const SizedBox(height: AppSpacing.xl),
      _stepTile(context, _anypointStep, 'Connect Anypoint',
          note: 'Optional', done: s?.anypointConfigured ?? false),
      _stepTile(context, _reposStep, 'Add repositories', done: s?.repos.isNotEmpty ?? false),
      _stepTile(context, _syncStep, 'First sync', done: false),
      const SizedBox(height: AppSpacing.md),
      InlineLink('Set up in Sources', onPressed: () => widget.open(Tabs.sources)),
    ]);
  }

  Widget _stepTile(BuildContext context, int index, String label,
      {required bool done, String? note}) {
    final c = context.c;
    final current = _status != null && index == _step;
    final canGoBack = _status != null && index < _step && !_sync.running;
    final checked = done && !current;
    return Semantics(
      selected: current,
      child: Tappable(
        onTap: canGoBack ? () => _go(index) : null,
        selected: current,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
          child: Row(children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: current ? c.accent : null,
                border: current ? null : Border.all(color: checked ? c.accent : c.lineStrong),
              ),
              child: checked
                  ? Icon(Icons.check, size: 14, color: c.accentText, semanticLabel: 'Done')
                  : Text('${index + 1}',
                      style: context.t.caption.copyWith(color: current ? c.onAccent : c.textMuted)),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(label,
                  style: context.t.item.copyWith(color: current || done ? c.text : c.textMuted)),
            ),
            if (note != null) Text(note, style: context.t.caption),
          ]),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final s = _status;
    if (s == null) {
      return _loadError == null
          ? const SkeletonList(rows: 4)
          : ApiErrorState(error: _loadError!, onRetry: _load);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: switch (_step) {
        _anypointStep => _anypoint(context, s),
        _reposStep => _repos(context, s),
        _ => _syncContent(context, s),
      },
    );
  }

  Widget _title(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Text(text, style: context.t.section),
      );

  void _connected(SourcesStatus s) {
    setState(() {
      _status = s;
      _step = _reposStep;
    });
  }

  void _added(SourcesStatus s) => setState(() => _status = s);

  List<Widget> _anypoint(BuildContext context, SourcesStatus s) => [
        _title(context, 'Connect Anypoint'),
        if (s.anypointConfigured) ...[
          Text(
              ['Connected', s.anypointOrg, s.anypointEnv]
                  .where((v) => v != null && v.isNotEmpty)
                  .join(', '),
              style: context.t.body),
          const SizedBox(height: AppSpacing.md),
          AnypointAccess(api: widget.api),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(onPressed: () => _go(_reposStep), child: const Text('Continue')),
          ),
        ] else
          AnypointForm(
            api: widget.api,
            onConnected: _connected,
            secondary:
                TextButton(onPressed: () => _go(_reposStep), child: const Text('Skip for now')),
          ),
      ];

  // One line each, so a full list still fits a laptop window.
  List<Widget> _repoList(BuildContext context, List<String> repos) => [
        for (final url in repos.take(_listed))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Tooltip(
              message: redactUrl(url),
              child: Row(children: [
                Flexible(
                  child: Text(repoName(url),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.item),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(redactUrl(url),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.monoSmall),
                ),
              ]),
            ),
          ),
        if (repos.length > _listed)
          Text('and ${repos.length - _listed} more', style: context.t.small),
      ];

  List<Widget> _repos(BuildContext context, SourcesStatus s) {
    final suggestions = _candidates.where((c) => !s.repos.contains(c.path)).toList();
    final ready = s.anypointConfigured || s.repos.isNotEmpty;
    return [
      _title(context, 'Add repositories'),
      Text('A repository, a whole GitHub or Bitbucket organization, or a folder on the server.',
          style: context.t.small),
      const SizedBox(height: AppSpacing.md),
      RepoAddField(api: widget.api, onAdded: _added),
      if (suggestions.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        LocalSuggestions(api: widget.api, candidates: suggestions, onAdded: _added, limit: 3),
      ],
      if (s.repos.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        ..._repoList(context, s.repos),
      ],
      const SizedBox(height: AppSpacing.md),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(onPressed: ready ? _startSync : null, child: const Text('Continue')),
      ),
    ];
  }

  List<Widget> _syncContent(BuildContext context, SourcesStatus s) {
    if (_sync.running) {
      return [SyncRunning(sync: _sync, markSize: 56, centered: true)];
    }
    if (_sync.failure != null) {
      return _outcome(context, 'The sync failed', Tone.breaking, [
        SelectableText(redactUrl(_sync.failure!), style: context.t.body),
      ]);
    }
    if (_sync.succeeded) {
      final r = _sync.result;
      final found = r != null ? syncFoundSomething(r) : !_sync.cancelled;
      if (found) {
        return [Text('Sync finished. Opening your estate.', style: context.t.body)];
      }
      if (_sync.cancelled) {
        return _outcome(context, 'Sync cancelled', Tone.unknown, [
          Text('Nothing was added to the estate.', style: context.t.body),
        ]);
      }
      final errors = r!.repos.where((repo) => repo.error != null).toList();
      return _outcome(context, 'The sync found no Mule apps', Tone.unknown, [
        const EmptySyncAdvice(),
        for (final repo in errors.take(_listed)) SyncRepoRow(repo),
        if (errors.length > _listed)
          Text('and ${errors.length - _listed} more with errors', style: context.t.small),
        if (r.anypointRan && r.anypoint == null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: AnypointOutcome(r),
          ),
      ]);
    }
    return [
      _title(context, 'First sync'),
      Text('BlipRadius reads these and builds the map. A large organization takes a few minutes.',
          style: context.t.body),
      if (s.anypointConfigured) ...[
        const SizedBox(height: AppSpacing.md),
        Text('Anypoint Platform', style: context.t.item),
        const SizedBox(height: AppSpacing.sm),
        AnypointAccess(api: widget.api),
      ],
      const SizedBox(height: AppSpacing.md),
      ..._repoList(context, s.repos),
      const SizedBox(height: AppSpacing.md),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: s.anypointConfigured || s.repos.isNotEmpty ? _startSync : null,
          icon: const Icon(Icons.sync),
          label: const Text('Start sync'),
        ),
      ),
    ];
  }

  List<Widget> _outcome(BuildContext context, String title, Tone tone, List<Widget> body) => [
        Row(children: [
          VerdictIcon(tone, size: 18),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(title, style: context.t.section)),
        ]),
        const SizedBox(height: AppSpacing.md),
        ...body,
        const SizedBox(height: AppSpacing.lg),
        Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
          FilledButton(onPressed: _startSync, child: const Text('Try again')),
          OutlinedButton(
              onPressed: () => _go(_reposStep), child: const Text('Back to repositories')),
        ]),
      ];
}
