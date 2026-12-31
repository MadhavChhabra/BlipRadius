import 'package:flutter/material.dart';

import '../api.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/changelog_view.dart';
import '../widgets/skeleton.dart';

export '../widgets/changelog_view.dart' show entryIsBreaking;

enum _Filter { all, breaking, recent }

class ChangelogScreen extends StatefulWidget {
  final ApiClient api;
  final OpenFn? open;
  const ChangelogScreen({super.key, required this.api, this.open});

  @override
  State<ChangelogScreen> createState() => _ChangelogScreenState();
}

class _ChangelogScreenState extends State<ChangelogScreen> {
  List<ChangelogEntry>? _entries;
  Object? _error;
  int _request = 0;
  _Filter _filter = _Filter.all;
  final TextEditingController _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Reload when an analysis adds an entry.
    ApiClient.estateRevision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    ApiClient.estateRevision.removeListener(_load);
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    if (_error != null) {
      setState(() => _error = null);
    }
    try {
      final entries = await widget.api.changelog();
      if (!mounted || request != _request) return;
      setState(() => _entries = entries);
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _error = e);
    }
  }

  bool _matches(ChangelogEntry e) {
    final q = _query.text.trim().toLowerCase();
    if (q.isNotEmpty &&
        !(e.api ?? '').toLowerCase().contains(q) &&
        !(e.versionLabel ?? '').toLowerCase().contains(q)) {
      return false;
    }
    switch (_filter) {
      case _Filter.all:
        return true;
      case _Filter.breaking:
        return entryIsBreaking(e.markdown);
      case _Filter.recent:
        final t = DateTime.tryParse(e.publishedAt ?? '');
        return t == null || DateTime.now().difference(t).inDays <= 30;
    }
  }

  void _clear() {
    setState(() {
      _query.clear();
      _filter = _Filter.all;
    });
  }

  @override
  Widget build(BuildContext context) => PageFrame(
        title: 'Changelog',
        subtitle: 'What changed in each API, written from the changes you check.',
        fill: true,
        child: _content(context),
      );

  Widget _content(BuildContext context) {
    final entries = _entries;
    if (entries == null) {
      return _error == null
          ? const SkeletonList()
          : ApiErrorState(error: _error!, onRetry: _load);
    }
    final Widget body;
    if (entries.isEmpty) {
      body = EmptyState(
        icon: Icons.history_edu_outlined,
        title: 'No changelog entries yet',
        message: 'Check a change on any API and its entry is written here for you.',
        action: widget.open == null
            ? null
            : FilledButton(
                onPressed: () => widget.open!(Tabs.apiHub, check: true),
                child: const Text('Check a change')),
      );
    } else {
      final shown = entries.where(_matches).toList();
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _toolbar(context),
        const SizedBox(height: AppSpacing.md),
        Expanded(
          child: shown.isEmpty
              ? EmptyState(
                  icon: Icons.filter_alt_off_outlined,
                  title: 'Nothing matches',
                  message: 'No entry fits this filter.',
                  action: OutlinedButton(onPressed: _clear, child: const Text('Clear filters')),
                )
              : ChangelogView(
                  entries: shown,
                  onOpenApi: widget.open == null
                      ? null
                      : (api) => widget.open!(Tabs.apiHub, api: api),
                ),
        ),
      ]);
    }
    if (_error == null) return body;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InlineError(error: _error!, onRetry: _load),
      const SizedBox(height: AppSpacing.md),
      Expanded(child: body),
    ]);
  }

  Widget _toolbar(BuildContext context) => LayoutBuilder(
        builder: (context, box) => Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: box.maxWidth < 600 ? box.maxWidth : 320,
              child: FilterField(
                controller: _query,
                hint: 'Filter by API or version',
                onChanged: () => setState(() {}),
              ),
            ),
            Segmented<_Filter>(
              options: const [
                (_Filter.all, 'All'),
                (_Filter.breaking, 'Breaking'),
                (_Filter.recent, 'Last 30 days'),
              ],
              value: _filter,
              onChanged: (f) => setState(() => _filter = f),
            ),
          ],
        ),
      );
}
