import 'package:flutter/material.dart';

import '../api.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/skeleton.dart';
import '../widgets/sync_progress.dart';

/// Where a team connects Anypoint and its repositories, and syncs them into the estate.
class SourcesScreen extends StatefulWidget {
  final ApiClient api;
  final OpenFn open;
  const SourcesScreen({super.key, required this.api, required this.open});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  SourcesStatus? _status;
  Object? _loadError;
  List<LocalCandidate> _candidates = const [];
  late final SyncController _sync = SyncController(widget.api, onFinished: _syncFinished);
  int _activityRevision = 0;

  // The panels move between one and two columns; the keys keep what was typed in them.
  final _reposKey = GlobalKey();
  final _anypointKey = GlobalKey();
  final _activityKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _sync.addListener(_rebuild);
    _load();
    _loadCandidates();
    _sync.resume();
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
      if (!mounted) return;
      setState(() => _status = s);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e);
    }
  }

  Future<void> _loadCandidates() async {
    final list = await widget.api.localCandidates();
    if (!mounted) return;
    setState(() => _candidates = list);
  }

  void _changed(SourcesStatus s) {
    if (!mounted) return;
    setState(() {
      _status = s;
      _loadError = null;
      _activityRevision++;
    });
  }

  void _syncFinished() {
    widget.api.invalidateGraph();
    if (!mounted) return;
    _activityRevision++;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    return PageFrame(
      title: 'Sources',
      subtitle: 'Connect Anypoint and your repositories, then sync them into the estate.',
      actions: [if (s != null) _syncButton(s)],
      child: s == null
          ? (_loadError == null
              ? const SkeletonList()
              : ApiErrorState(error: _loadError!, onRetry: _load))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_sync.active) ...[
                _SyncPanel(sync: _sync, open: widget.open),
                const SizedBox(height: AppSpacing.lg),
              ],
              if (_loadError != null) ...[
                InlineError(error: _loadError!, onRetry: _load),
                const SizedBox(height: AppSpacing.lg),
              ],
              _panels(s),
            ]),
    );
  }

  Widget _syncButton(SourcesStatus s) {
    final why = _sync.running
        ? 'A sync is already running'
        : (!s.anypointConfigured && s.repos.isEmpty
            ? 'Add a repository or connect Anypoint first'
            : null);
    final button = FilledButton.icon(
      onPressed: why == null ? _sync.start : null,
      icon: const Icon(Icons.sync),
      label: const Text('Sync now'),
    );
    return why == null ? button : Tooltip(message: why, child: button);
  }

  Widget _panels(SourcesStatus s) {
    final repos = _ReposPanel(
      key: _reposKey,
      api: widget.api,
      status: s,
      candidates: _candidates.where((c) => !s.repos.contains(c.path)).toList(),
      onChanged: _changed,
    );
    final anypoint =
        _AnypointPanel(key: _anypointKey, api: widget.api, status: s, onChanged: _changed);
    final activity =
        _ActivityPanel(key: _activityKey, api: widget.api, revision: _activityRevision);
    const gap = SizedBox(height: AppSpacing.lg);

    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < 900) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [repos, gap, anypoint, gap, activity]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 3, child: repos),
        const SizedBox(width: AppSpacing.lg),
        Expanded(
          flex: 2,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [anypoint, gap, activity]),
        ),
      ]);
    });
  }
}

class _SyncPanel extends StatelessWidget {
  final SyncController sync;
  final OpenFn open;
  const _SyncPanel({required this.sync, required this.open});

  @override
  Widget build(BuildContext context) => AppPanel(
        child:
            sync.running ? _running() : (sync.failure != null ? _failed(context) : _done(context)),
      );

  Widget _running() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SyncRunning(sync: sync),
        for (final r in sync.progress?.repoResults ?? const <RepoResult>[]) SyncRepoRow(r),
      ]);

  Widget _heading(BuildContext context, String title, {Tone? tone}) => Row(children: [
        if (tone != null) ...[VerdictIcon(tone, size: 18), const SizedBox(width: AppSpacing.sm)],
        Expanded(child: Text(title, style: context.t.section)),
        IconButton(tooltip: 'Dismiss', onPressed: sync.dismiss, icon: const Icon(Icons.close)),
      ]);

  Widget _failed(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _heading(context, 'Sync failed', tone: Tone.breaking),
        SelectableText(redactUrl(sync.failure!), style: context.t.body),
        for (final r in sync.progress?.repoResults ?? const <RepoResult>[])
          if (r.error != null) SyncRepoRow(r),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton.icon(
            onPressed: sync.start, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      ]);

  Widget _done(BuildContext context) {
    final r = sync.result;
    final repos = r?.repos ?? sync.progress?.repoResults ?? const <RepoResult>[];
    final empty = !sync.cancelled && r != null && !syncFoundSomething(r);
    final title = sync.cancelled
        ? 'Sync cancelled. What was read so far is kept.'
        : (empty ? 'The sync finished but found no Mule apps' : 'Sync finished');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _heading(context, title, tone: empty ? Tone.unknown : null),
      if (r != null && !empty && repos.isNotEmpty)
        Text(
            '${plural(r.totalApps, 'app')} from ${plural(repos.length, 'repository', 'repositories')}',
            style: context.t.body),
      if (r != null && r.anypointRan)
        Padding(
          padding: EdgeInsets.only(top: empty || repos.isEmpty ? 0 : AppSpacing.xs),
          child: AnypointOutcome(r),
        ),
      for (final repo in repos) SyncRepoRow(repo),
      if (empty) ...[const SizedBox(height: AppSpacing.md), const EmptySyncAdvice()],
      if (r?.note != null) ...[
        const SizedBox(height: AppSpacing.md),
        Text(redactUrl(r!.note!), style: context.t.small),
      ],
      const SizedBox(height: AppSpacing.md),
      Align(
        alignment: Alignment.centerLeft,
        child:
            OutlinedButton(onPressed: () => open(Tabs.estate), child: const Text('See the estate')),
      ),
    ]);
  }
}

class _ReposPanel extends StatefulWidget {
  final ApiClient api;
  final SourcesStatus status;
  final List<LocalCandidate> candidates;
  final ValueChanged<SourcesStatus> onChanged;
  const _ReposPanel({
    super.key,
    required this.api,
    required this.status,
    required this.candidates,
    required this.onChanged,
  });

  @override
  State<_ReposPanel> createState() => _ReposPanelState();
}

class _ReposPanelState extends State<_ReposPanel> {
  final _removing = <String>{};
  String? _error;

  /// The server shows a saved token only as "***", so a repository added with one cannot simply be
  /// put back.
  static bool _hasToken(String url) => redactUrl(url).contains('://***@');

  Future<bool> _confirmRemove(String url) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Remove ${repoName(url)}?'),
          content: const SizedBox(
            width: 360,
            child: Text('Its saved access token is forgotten too. To add this repository back '
                'you will need to paste the token again.'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.of(dialog).pop(true), child: const Text('Remove')),
          ],
        ),
      ) ??
      false;

  Future<void> _remove(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    if (_hasToken(url) && !await _confirmRemove(url)) return;
    if (!mounted) return;
    setState(() {
      _removing.add(url);
      _error = null;
    });
    try {
      final s = await widget.api.sourcesRemoveRepo(url);
      if (!mounted) return;
      setState(() => _removing.remove(url));
      widget.onChanged(s);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 6),
          content: Text('Removed ${repoName(url)}', maxLines: 2, overflow: TextOverflow.ellipsis),
          action:
              _hasToken(url) ? null : SnackBarAction(label: 'Undo', onPressed: () => _restore(url)),
        ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _removing.remove(url);
        _error = 'Could not remove ${repoName(url)}. ${redactUrl(cleanError(e))}';
      });
    }
  }

  Future<void> _restore(String url) async {
    if (!mounted) return;
    setState(() => _error = null);
    try {
      final s = await widget.api.sourcesAddRepo(url);
      if (!mounted) return;
      widget.onChanged(s);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not restore ${repoName(url)}. ${redactUrl(cleanError(e))}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final repos = widget.status.repos;
    return AppPanel(
      title: 'Repositories',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RepoAddField(api: widget.api, onAdded: widget.onChanged),
        if (widget.candidates.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          LocalSuggestions(
              api: widget.api, candidates: widget.candidates, onAdded: widget.onChanged),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.md),
          Callout(tone: Tone.breaking, message: _error!),
        ],
        const SizedBox(height: AppSpacing.md),
        if (repos.isEmpty)
          Text(
              'No repositories yet. Add a GitHub or Bitbucket repository, a whole organization, '
              'or a folder on the server that holds Mule projects.',
              style: context.t.small)
        else
          for (final url in repos) ...[
            const Divider(),
            _RepoRow(
              url: url,
              detail: widget.status.detailFor(url),
              onRemove: _removing.contains(url) ? null : () => _remove(url),
            ),
          ],
      ]),
    );
  }
}

class _RepoRow extends StatelessWidget {
  final String url;
  final RepoSource? detail;
  final VoidCallback? onRemove;
  const _RepoRow({required this.url, required this.detail, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final error = d?.lastError;
    final Widget status;
    if (error != null) {
      status = const Tag('Sync failed', tone: Tone.breaking, verdict: true);
    } else if (d == null || d.neverSynced) {
      status = Text('Never synced', style: context.t.small);
    } else {
      final text = Text('Synced ${relativeTime(d.lastSyncedAt)}, ${plural(d.lastApps ?? 0, 'app')}',
          style: context.t.small);
      status = Tooltip(message: exactTime(d.lastSyncedAt), child: text);
    }
    final remove = IconButton(
        tooltip: 'Remove repository', onPressed: onRemove, icon: const Icon(Icons.delete_outline));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: LayoutBuilder(builder: (context, box) {
        final stacked = box.maxWidth < 460;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                RepoIdentity(url),
                if (stacked) ...[const SizedBox(height: AppSpacing.xs), status],
              ]),
            ),
            if (!stacked) ...[const SizedBox(width: AppSpacing.md), status],
            const SizedBox(width: AppSpacing.sm),
            remove,
          ]),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(redactUrl(error), style: context.t.small),
            ),
        ]);
      }),
    );
  }
}

class _AnypointPanel extends StatefulWidget {
  final ApiClient api;
  final SourcesStatus status;
  final ValueChanged<SourcesStatus> onChanged;
  const _AnypointPanel(
      {super.key, required this.api, required this.status, required this.onChanged});

  @override
  State<_AnypointPanel> createState() => _AnypointPanelState();
}

class _AnypointPanelState extends State<_AnypointPanel> {
  /// Counts the checks asked for, so each one starts afresh. None is shown until the first.
  int _checks = 0;
  bool _disconnecting = false;
  String? _error;

  void _check() => setState(() {
        _checks++;
        _error = null;
      });

  // Credentials that were just entered are checked at once.
  void _connected(SourcesStatus s) {
    if (s.anypointConfigured) _check();
    widget.onChanged(s);
  }

  Future<void> _disconnect() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Disconnect Anypoint?'),
        content: const SizedBox(
          width: 360,
          child: Text('Contracts and Exchange data stop updating. APIs that were already '
              'synced stay.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.of(dialog).pop(true), child: const Text('Disconnect')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() {
      _disconnecting = true;
      _error = null;
    });
    try {
      final s = await widget.api.sourcesDisconnectAnypoint();
      if (!mounted) return;
      setState(() {
        _disconnecting = false;
        _checks = 0;
      });
      widget.onChanged(s);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _disconnecting = false;
        _error = 'Could not disconnect. ${cleanError(e)}';
      });
    }
  }

  Widget _fact(String label, String? value) {
    if (value == null || value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: context.t.caption),
        SelectableText(value, style: context.t.mono),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.status;
    return AppPanel(
      title: 'Anypoint Platform',
      subtitle: s.anypointConfigured ? 'Connected' : 'Not connected',
      child: !s.anypointConfigured
          ? AnypointForm(api: widget.api, onConnected: _connected)
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _fact('Organization', s.anypointOrg),
              _fact('Environment', (s.anypointEnv ?? '').isEmpty ? 'All' : s.anypointEnv),
              _fact('Base URL', s.anypointBaseUrl),
              Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
                OutlinedButton(
                  onPressed: _disconnecting ? null : _check,
                  child: const Text('Test connection'),
                ),
                TextButton(
                  onPressed: _disconnecting ? null : _disconnect,
                  child: Text(_disconnecting ? 'Disconnecting' : 'Disconnect'),
                ),
              ]),
              if (_checks > 0) ...[
                const SizedBox(height: AppSpacing.md),
                AnypointAccess(key: ValueKey(_checks), api: widget.api),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.md),
                Callout(tone: Tone.breaking, message: _error!),
              ],
            ]),
    );
  }
}

String _sentence(AuditEvent e) {
  final subject = e.subject ?? '';
  String about(String verb) =>
      subject.isEmpty ? '$verb a repository' : '$verb repository ${repoSlug(subject)}';
  switch (e.action) {
    case 'sources.sync':
      return 'Synced all sources';
    case 'sources.sync.start':
      return 'Started a sync';
    case 'sources.sync.cancel':
      return 'Cancelled a sync';
    case 'sources.repo.add':
      return about('Added');
    case 'sources.repo.remove':
      return about('Removed');
    case 'anypoint.configure':
      return 'Connected Anypoint';
    case 'anypoint.disconnect':
      return 'Disconnected Anypoint';
    case 'analyze':
      return subject.isEmpty ? 'Checked a change' : 'Checked a change on $subject';
  }
  final words = e.action.split(RegExp(r'[._\-]+')).where((w) => w.isNotEmpty).join(' ');
  if (words.isEmpty) return 'Activity';
  final head = '${words[0].toUpperCase()}${words.substring(1)}';
  return subject.isEmpty ? head : '$head: ${redactUrl(subject)}';
}

/// Leave out an anonymous caller on the server's own machine.
bool _meaningfulActor(String? actor) =>
    actor != null &&
    actor.isNotEmpty &&
    !RegExp(r'^anon(ymous)?(@(127\.|::1|0:0:0:0:0:0:0:1|localhost).*)?$').hasMatch(actor);

class _ActivityPanel extends StatefulWidget {
  final ApiClient api;
  final int revision;
  const _ActivityPanel({super.key, required this.api, required this.revision});

  @override
  State<_ActivityPanel> createState() => _ActivityPanelState();
}

class _ActivityPanelState extends State<_ActivityPanel> {
  static const _first = 8;

  List<AuditEvent>? _events;
  Object? _error;
  bool _all = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _ActivityPanel old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision) _load();
  }

  Future<void> _load() async {
    try {
      final events = await widget.api.audit();
      if (!mounted) return;
      setState(() {
        _events = events;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final events = _events;
    return AppPanel(
      title: 'Recent activity',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error != null)
          InlineError(error: _error!, onRetry: _load)
        else if (events == null)
          Text('Loading activity', style: context.t.small)
        else if (events.isEmpty)
          Text('Nothing has happened yet.', style: context.t.small),
        if (events != null)
          for (final e in _all ? events : events.take(_first)) _row(context, e),
        if (events != null && !_all && events.length > _first)
          InlineLink('Show more', onPressed: () => setState(() => _all = true)),
      ]),
    );
  }

  Widget _row(BuildContext context, AuditEvent e) {
    final detail = e.detail ?? '';
    final when = [exactTime(e.ts), if (detail.isNotEmpty) redactUrl(detail)]
        .where((s) => s.isNotEmpty)
        .join('\n');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_sentence(e), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.t.body),
            if (_meaningfulActor(e.actor))
              Text(e.actor!,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.caption),
          ]),
        ),
        const SizedBox(width: AppSpacing.md),
        if (when.isNotEmpty)
          Tooltip(message: when, child: Text(relativeTime(e.ts), style: context.t.small)),
      ]),
    );
  }
}
