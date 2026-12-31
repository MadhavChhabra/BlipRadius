/// Shared by Sources and first run: the Anypoint form, adding a repository and running a sync.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets.dart';

String redactUrl(String url) => url.replaceAll(RegExp(r'://[^@/]+@'), '://***@');

List<String> _pathParts(String url) =>
    redactUrl(url).split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty).toList();

String repoName(String url) {
  final parts = _pathParts(url);
  return parts.isEmpty ? url : parts.last.replaceFirst(RegExp(r'\.git$'), '');
}

/// "owner/name" when the URL has both.
String repoSlug(String url) {
  final parts = _pathParts(url);
  if (parts.length < 3 || !parts.first.endsWith(':')) return repoName(url);
  return '${parts[parts.length - 2]}/${repoName(url)}';
}

String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';

String relativeTime(String? iso) {
  final t = iso == null ? null : DateTime.tryParse(iso);
  if (t == null) return '';
  final d = DateTime.now().toUtc().difference(t.toUtc());
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

String exactTime(String? iso) {
  final t = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (t == null) return iso ?? '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

String _elapsed(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  return s < 60 ? '$s s' : '${s ~/ 60} min ${s % 60} s';
}

/// Starts, resumes, polls and cancels the server's sync job.
class SyncController extends ChangeNotifier {
  SyncController(this.api, {this.onFinished});

  final ApiClient api;

  /// Called once when a sync that was watched here stops running, however it stopped.
  final VoidCallback? onFinished;

  SyncProgress? progress;
  String? failure;
  String? cancelError;
  bool cancelling = false;
  bool _starting = false;
  bool _polling = false;
  bool _disposed = false;
  Timer? _timer;

  bool get running => _starting || (progress?.isRunning ?? false);
  bool get active => running || progress != null || failure != null;
  bool get succeeded => !running && failure == null && (progress?.isDone ?? false);
  bool get cancelled => succeeded && (progress!.phase ?? '').startsWith('Cancelled');
  SyncAllResult? get result => succeeded ? progress!.result : null;

  /// Picks up a sync that was already running. Returns whether there was one.
  Future<bool> resume() async {
    try {
      final p = await api.syncStatus();
      if (_disposed || active || !p.isRunning) return false;
      progress = p;
      _poll();
      _notify();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> start() async {
    if (running) return;
    _starting = true;
    progress = null;
    failure = null;
    cancelError = null;
    _notify();
    try {
      final p = await api.startSync();
      if (_disposed) return;
      _starting = false;
      _accept(p);
      if (p.isRunning) _poll();
    } catch (e) {
      if (_disposed) return;
      _starting = false;
      failure = cleanError(e);
      _notify();
    }
  }

  Future<void> cancel() async {
    if (cancelling) return;
    cancelling = true;
    cancelError = null;
    _notify();
    try {
      final p = await api.cancelSync();
      if (_disposed) return;
      if (progress?.isRunning ?? false) _accept(p);
    } catch (e) {
      if (_disposed) return;
      cancelling = false;
      cancelError = 'Could not cancel. ${cleanError(e)}';
      _notify();
    }
  }

  void dismiss() {
    if (running) return;
    progress = null;
    failure = null;
    _notify();
  }

  void _poll() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  Future<void> _tick() async {
    // Keeps the elapsed time moving while a status request is slow or failing.
    _notify();
    if (_polling) return;
    _polling = true;
    try {
      final p = await api.syncStatus();
      if (!_disposed && (progress?.isRunning ?? false)) _accept(p);
    } catch (_) {
      // A sync outlives a dropped request; the next tick asks again.
    } finally {
      _polling = false;
    }
  }

  void _accept(SyncProgress p) {
    progress = p;
    if (!p.isRunning) {
      _timer?.cancel();
      cancelling = false;
      if (p.isFailed) {
        failure = p.error ?? 'The server did not say why.';
      } else if (!p.isDone) {
        failure = 'The sync stopped before it finished. The server may have restarted.';
      }
      onFinished?.call();
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// Whether a finished sync put anything at all on the estate.
bool syncFoundSomething(SyncAllResult r) {
  final a = r.anypoint;
  return r.totalApps > 0 ||
      (a != null &&
          (a.apis > 0 || a.exchangeAssets > 0 || a.consumersIngested > 0 || a.dependencyEdges > 0));
}

/// What the Anypoint part of a finished sync read, and what it could not.
class AnypointOutcome extends StatelessWidget {
  final SyncAllResult result;
  const AnypointOutcome(this.result, {super.key});

  @override
  Widget build(BuildContext context) {
    final a = result.anypoint;
    if (a == null) {
      if (!result.anypointRan) return const SizedBox.shrink();
      return Callout(
        tone: Tone.breaking,
        title: 'Anypoint could not be synced',
        message: result.anypointError ?? 'Test the connection, then sync again.',
      );
    }
    final where = a.environmentName ?? '';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          'Anypoint${where.isEmpty ? '' : ' in $where'}: ${plural(a.exchangeAssets, 'Exchange API')}, '
          '${plural(a.contracts, 'contract')}, ${plural(a.consumersIngested, 'consumer')}'
          '${a.specs > 0 ? ', ${plural(a.specs, 'new spec')}' : ''}',
          style: context.t.body),
      if (a.note != null) ...[
        const SizedBox(height: AppSpacing.sm),
        Callout(tone: Tone.unknown, message: a.note!),
      ],
    ]);
  }
}

/// Asks Anypoint what the saved credentials can read, and says so.
class AnypointAccess extends StatefulWidget {
  final ApiClient api;
  const AnypointAccess({super.key, required this.api});

  @override
  State<AnypointAccess> createState() => _AnypointAccessState();
}

class _AnypointAccessState extends State<AnypointAccess> {
  ConnectionTest? _result;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    ConnectionTest result;
    try {
      result = await widget.api.testAnypoint();
    } catch (e) {
      result = ConnectionTest(false, null, null, 0, cleanError(e));
    }
    if (mounted) setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    if (r == null) return Text('Checking what it can read', style: context.t.small);
    return Callout(
      tone: !r.ok ? Tone.breaking : (r.denied.isEmpty ? Tone.safe : Tone.unknown),
      message: r.message ?? (r.ok ? 'Connection works.' : 'Connection failed.'),
    );
  }
}

/// The phase, count, progress bar, elapsed time and cancel button of a running sync.
class SyncRunning extends StatelessWidget {
  final SyncController sync;
  final double markSize;

  /// Stacked and centred with a large mark, for first run.
  final bool centered;
  const SyncRunning({super.key, required this.sync, this.markSize = 32, this.centered = false});

  @override
  Widget build(BuildContext context) {
    final p = sync.progress;
    final total = p?.reposTotal ?? 0;
    final phase = p?.phase ?? 'Starting the sync';
    final details = [
      if (total > 0) '${p!.reposDone} of ${plural(total, 'repository', 'repositories')}',
      if (p != null && p.startedAt > 0) '${_elapsed(p.elapsed)} elapsed',
    ].join(', ');
    final align = centered ? TextAlign.center : TextAlign.start;
    final text = Column(
        crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Semantics(
              liveRegion: true, child: Text(phase, textAlign: align, style: context.t.heading)),
          if (details.isNotEmpty) Text(details, textAlign: align, style: context.t.small),
        ]);
    final cancel = OutlinedButton(
      onPressed: sync.cancelling || p == null ? null : sync.cancel,
      child: Text(sync.cancelling ? 'Cancelling' : 'Cancel'),
    );
    final bar = LinearProgressIndicator(
      minHeight: 4,
      value: total > 0 ? (p!.reposDone / total).clamp(0.0, 1.0) : (context.reduceMotion ? 0 : null),
    );
    final error = sync.cancelError == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Callout(tone: Tone.breaking, message: sync.cancelError!),
          );

    if (centered) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        BrandMark(size: markSize, live: true),
        const SizedBox(height: AppSpacing.lg),
        text,
        const SizedBox(height: AppSpacing.lg),
        bar,
        const SizedBox(height: AppSpacing.lg),
        cancel,
        if (error != null) error,
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        BrandMark(size: markSize, live: true),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: text),
        const SizedBox(width: AppSpacing.md),
        cancel,
      ]),
      const SizedBox(height: AppSpacing.md),
      bar,
      if (error != null) error,
    ]);
  }
}

/// One repository's line in a sync result.
class SyncRepoRow extends StatelessWidget {
  final RepoResult repo;
  const SyncRepoRow(this.repo, {super.key});

  @override
  Widget build(BuildContext context) {
    final error = repo.error;
    final tone = error != null ? Tone.breaking : (repo.apps == 0 ? Tone.unknown : null);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (tone != null) ...[
          Padding(padding: const EdgeInsets.only(top: 2), child: VerdictIcon(tone)),
          const SizedBox(width: AppSpacing.sm),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Tooltip(
                  message: redactUrl(repo.url),
                  child: Text(repoName(repo.url),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.item),
                ),
              ),
              if (error == null) ...[
                const SizedBox(width: AppSpacing.md),
                Text(plural(repo.apps, 'app'), style: context.t.small),
              ],
            ]),
            if (error != null) Text(redactUrl(error), style: context.t.small),
          ]),
        ),
      ]),
    );
  }
}

/// What to look at when a sync came back empty.
class EmptySyncAdvice extends StatelessWidget {
  const EmptySyncAdvice({super.key});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Check these, then sync again:', style: context.t.small),
          for (final line in const [
            'Each repository holds a mule-artifact.json or a src/main/mule folder.',
            'The branch with your Mule code is the default branch.',
            'The token or Connected App can read the repositories and APIs.',
          ])
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(line, style: context.t.body),
            ),
        ],
      );
}

class AnypointForm extends StatefulWidget {
  final ApiClient api;
  final ValueChanged<SourcesStatus> onConnected;

  /// Sits beside Connect.
  final Widget? secondary;
  const AnypointForm({super.key, required this.api, required this.onConnected, this.secondary});

  @override
  State<AnypointForm> createState() => _AnypointFormState();
}

class _AnypointFormState extends State<AnypointForm> {
  final _id = TextEditingController();
  final _secret = TextEditingController();
  final _org = TextEditingController();
  final _env = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  bool _optional = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    _org.dispose();
    _env.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final secret = _secret.text.trim();
    if (_id.text.trim().isEmpty || secret.isEmpty) {
      setState(() => _error = 'Enter the client ID and the client secret.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await widget.api.sourcesConfigureAnypoint(
        clientId: _id.text.trim(),
        clientSecret: secret,
        orgId: _org.text.trim(),
        environment: _env.text.trim(),
      );
      if (!mounted) return;
      _secret.clear();
      setState(() => _busy = false);
      widget.onConnected(s);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = cleanError(e).replaceAll(secret, '***');
      });
    }
  }

  Widget _field(TextEditingController ctrl, String label, {bool secret = false, String? helper}) =>
      TextField(
        controller: ctrl,
        enabled: !_busy,
        obscureText: secret && _obscure,
        style: context.t.mono,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          suffixIconConstraints: const BoxConstraints(minWidth: 40, maxHeight: 40),
          suffixIcon: secret
              ? IconButton(
                  tooltip: _obscure ? 'Show secret' : 'Hide secret',
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                )
              : null,
        ),
      );

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          'Use a Connected App with read access to API Manager and Exchange. The secret is '
          'stored encrypted on this server.',
          style: context.t.small,
        ),
        const SizedBox(height: AppSpacing.md),
        _field(_id, 'Client ID'),
        const SizedBox(height: AppSpacing.sm),
        _field(_secret, 'Client secret', secret: true),
        const SizedBox(height: AppSpacing.xs),
        InlineLink('Optional settings',
            icon: _optional ? Icons.expand_less : Icons.expand_more,
            onPressed: () => setState(() => _optional = !_optional)),
        if (_optional) ...[
          const SizedBox(height: AppSpacing.xs),
          _field(_org, 'Organization ID'),
          const SizedBox(height: AppSpacing.sm),
          _field(_env, 'Environment', helper: 'Leave blank to read all of them.'),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Callout(tone: Tone.breaking, message: _error!),
        ],
        const SizedBox(height: AppSpacing.md),
        Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(_busy ? 'Connecting' : 'Connect'),
              ),
              if (widget.secondary != null) widget.secondary!,
            ]),
      ]);
}

/// The URL-or-folder field with its Add button.
class RepoAddField extends StatefulWidget {
  final ApiClient api;
  final ValueChanged<SourcesStatus> onAdded;
  const RepoAddField({super.key, required this.api, required this.onAdded});

  @override
  State<RepoAddField> createState() => _RepoAddFieldState();
}

class _RepoAddFieldState extends State<RepoAddField> {
  final _ctrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  static String? _invalid(String v) {
    if (v.isEmpty) return 'Enter a repository URL or a folder path.';
    if (v.contains('://') && v.contains(RegExp(r'\s'))) return 'A URL cannot contain spaces.';
    if (!v.contains(RegExp(r'[/\\:]')) && !v.startsWith('.') && !v.startsWith('~')) {
      return 'Enter a full URL, such as https://github.com/acme/orders, or a folder path.';
    }
    return null;
  }

  Future<void> _add() async {
    if (_busy) return;
    final url = _ctrl.text.trim();
    final invalid = _invalid(url);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await widget.api.sourcesAddRepo(url);
      if (!mounted) return;
      _ctrl.clear();
      setState(() => _busy = false);
      widget.onAdded(s);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = redactUrl(cleanError(e));
      });
    }
  }

  @override
  Widget build(BuildContext context) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextField(
            controller: _ctrl,
            enabled: !_busy,
            style: context.t.mono,
            onSubmitted: (_) => _add(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              hintText: 'Repository URL or folder path',
              errorText: _error,
              errorMaxLines: 5,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        OutlinedButton(
          style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(0, 44))),
          onPressed: _busy ? null : _add,
          child: Text(_busy ? 'Adding' : 'Add'),
        ),
      ]);
}

/// Mule projects the server found on its own disk, one click each to add.
class LocalSuggestions extends StatefulWidget {
  final ApiClient api;
  final List<LocalCandidate> candidates;
  final ValueChanged<SourcesStatus> onAdded;

  /// How many to show before "Show more".
  final int limit;
  const LocalSuggestions(
      {super.key,
      required this.api,
      required this.candidates,
      required this.onAdded,
      this.limit = 4});

  @override
  State<LocalSuggestions> createState() => _LocalSuggestionsState();
}

class _LocalSuggestionsState extends State<LocalSuggestions> {
  bool _busy = false;
  bool _all = false;
  String? _error;

  Future<void> _add(String path) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await widget.api.sourcesAddRepo(path);
      if (!mounted) return;
      setState(() => _busy = false);
      widget.onAdded(s);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = cleanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.candidates;
    if (list.isEmpty) return const SizedBox.shrink();
    final shown = _all ? list : list.take(widget.limit).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Found on the server', style: context.t.small),
      const SizedBox(height: AppSpacing.xs),
      Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
        for (final c in shown)
          Tooltip(
            message: c.path,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : () => _add(c.path),
              icon: const Icon(Icons.add),
              label: Text('${c.name}, ${plural(c.projects, 'project')}',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        if (shown.length < list.length)
          TextButton(
            onPressed: () => setState(() => _all = true),
            child: Text('Show ${list.length - shown.length} more'),
          ),
      ]),
      if (_error != null) ...[
        const SizedBox(height: AppSpacing.sm),
        Callout(tone: Tone.breaking, message: _error!),
      ],
    ]);
  }
}

/// A repository's short name over its full address.
class RepoIdentity extends StatelessWidget {
  final String url;
  const RepoIdentity(this.url, {super.key});

  @override
  Widget build(BuildContext context) {
    final shown = redactUrl(url);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(repoName(url), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.item),
      Tooltip(
        message: shown,
        child:
            Text(shown, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.monoSmall),
      ),
    ]);
  }
}
