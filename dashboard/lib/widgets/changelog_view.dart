import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets.dart';

/// Every entry carries a summary line like `_3 changes, 0 breaking._`, so read the count rather
/// than searching for the word; the section heading is the fallback.
bool entryIsBreaking(String markdown) {
  final lower = markdown.toLowerCase();
  final summary = RegExp(r'(\d+)\s+breaking').firstMatch(lower);
  if (summary != null) return (int.tryParse(summary.group(1)!) ?? 0) > 0;
  return lower.contains('breaking changes');
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

DateTime? _parseDate(String? iso) => iso == null ? null : DateTime.tryParse(iso)?.toLocal();

String _shortDate(String? iso) {
  final d = _parseDate(iso);
  if (d == null) return '';
  final now = DateTime.now();
  final days = DateTime.utc(now.year, now.month, now.day)
      .difference(DateTime.utc(d.year, d.month, d.day))
      .inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days > 1 && days < 7) return '$days days ago';
  final base = '${d.day} ${_months[d.month - 1]}';
  return d.year == now.year ? base : '$base ${d.year}';
}

String _exactDate(String? iso) {
  final d = _parseDate(iso);
  if (d == null) return 'Date unknown';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.day} ${_months[d.month - 1]} ${d.year}, ${two(d.hour)}:${two(d.minute)}';
}

List<ChangelogEntry> _newestFirst(List<ChangelogEntry> entries) {
  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  return [...entries]..sort((a, b) {
      final byDate =
          (_parseDate(b.publishedAt) ?? epoch).compareTo(_parseDate(a.publishedAt) ?? epoch);
      return byDate != 0 ? byDate : b.id.compareTo(a.id);
    });
}

/// Changelog entries as a list and the selected entry. Needs a bounded height.
class ChangelogView extends StatefulWidget {
  final List<ChangelogEntry> entries;
  final bool showApi;

  /// When given, an entry offers "Open API".
  final ValueChanged<String>? onOpenApi;

  const ChangelogView({super.key, required this.entries, this.showApi = true, this.onOpenApi});

  @override
  State<ChangelogView> createState() => _ChangelogViewState();
}

class _ChangelogViewState extends State<ChangelogView> {
  late List<ChangelogEntry> _sorted;
  int? _selected;
  int? _open;
  final FocusNode _listFocus = FocusNode(debugLabel: 'changelog list', skipTraversal: true);
  final Map<int, GlobalKey> _rowKeys = {};

  @override
  void initState() {
    super.initState();
    _take();
  }

  @override
  void didUpdateWidget(covariant ChangelogView old) {
    super.didUpdateWidget(old);
    _take();
  }

  void _take() {
    _sorted = _newestFirst(widget.entries);
    if (!_sorted.any((e) => e.id == _selected)) {
      _selected = _sorted.isEmpty ? null : _sorted.first.id;
    }
  }

  @override
  void dispose() {
    _listFocus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final step = event.logicalKey == LogicalKeyboardKey.arrowDown
        ? 1
        : event.logicalKey == LogicalKeyboardKey.arrowUp
            ? -1
            : 0;
    if (step == 0 || _sorted.isEmpty) return KeyEventResult.ignored;
    final at = _sorted.indexWhere((e) => e.id == _selected);
    final next = (at + step).clamp(0, _sorted.length - 1);
    setState(() => _selected = _sorted[next].id);
    _listFocus.requestFocus();
    final row = _rowKeys[_sorted[next].id]?.currentContext;
    if (row != null) {
      Scrollable.ensureVisible(row,
          alignmentPolicy: step > 0
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (_sorted.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) => AppPanel(
        padding: EdgeInsets.zero,
        child: box.maxWidth >= 860 ? _wide(context) : _narrow(context),
      ),
    );
  }

  Widget _wide(BuildContext context) {
    final entry = _sorted.firstWhere((e) => e.id == _selected, orElse: () => _sorted.first);
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: 320,
        child: Focus(
          focusNode: _listFocus,
          onKeyEvent: _onKey,
          child: ListView.builder(
            key: const ValueKey('changelog-list'),
            padding: const EdgeInsets.all(6),
            itemCount: _sorted.length,
            itemBuilder: (context, i) {
              final e = _sorted[i];
              return KeyedSubtree(
                key: _rowKeys.putIfAbsent(e.id, () => GlobalKey()),
                child: _row(e, selected: e.id == _selected, onTap: () {
                  setState(() => _selected = e.id);
                  _listFocus.requestFocus();
                }),
              );
            },
          ),
        ),
      ),
      VerticalDivider(width: 1, thickness: 1, color: context.c.line),
      Expanded(
        child: SingleChildScrollView(
          key: ValueKey('changelog-detail-${entry.id}'),
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _header(context, entry, wide: true),
            const SizedBox(height: AppSpacing.lg),
            const Divider(),
            const SizedBox(height: AppSpacing.lg),
            ChangelogBody(markdown: entry.markdown, api: entry.api, version: entry.versionLabel),
          ]),
        ),
      ),
    ]);
  }

  Widget _narrow(BuildContext context) => ListView.separated(
        key: const ValueKey('changelog-list'),
        padding: const EdgeInsets.all(6),
        itemCount: _sorted.length,
        separatorBuilder: (_, __) => const Divider(),
        itemBuilder: (context, i) {
          final e = _sorted[i];
          final open = e.id == _open;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _row(e,
                selected: open,
                onTap: () => setState(() {
                      _open = open ? null : e.id;
                      _selected = e.id;
                    })),
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 12, 10, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _header(context, e),
                  const SizedBox(height: AppSpacing.lg),
                  ChangelogBody(markdown: e.markdown, api: e.api, version: e.versionLabel),
                ]),
              ),
          ]);
        },
      );

  Widget _row(ChangelogEntry e, {required bool selected, required VoidCallback onTap}) {
    return Builder(builder: (context) {
      final version = e.versionLabel;
      final title = widget.showApi ? (e.api ?? 'Unnamed API') : (version ?? 'No version');
      return Semantics(
        selected: selected,
        child: Tappable(
          key: ValueKey('changelog-row-${e.id}'),
          onTap: onTap,
          selected: selected,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: widget.showApi
                          ? context.t.item
                          : context.t.mono.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Row(children: [
                    if (widget.showApi && version != null) ...[
                      Flexible(
                        child: Text(version,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.t.monoSmall),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Text(_shortDate(e.publishedAt), style: context.t.caption),
                  ]),
                ]),
              ),
              if (entryIsBreaking(e.markdown)) ...[
                const SizedBox(width: 8),
                const Tag('Breaking', tone: Tone.breaking, verdict: true),
              ],
            ]),
          ),
        ),
      );
    });
  }

  Widget _header(BuildContext context, ChangelogEntry e, {bool wide = false}) {
    final api = e.api;
    final title = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(api ?? 'Unnamed API',
          maxLines: 2, overflow: TextOverflow.ellipsis, style: context.t.section),
      const SizedBox(height: 4),
      Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (e.versionLabel != null) Text(e.versionLabel!, style: context.t.monoSmall),
        Text(_exactDate(e.publishedAt), style: context.t.caption),
      ]),
    ]);
    final actions = Wrap(spacing: 8, runSpacing: 8, children: [
      CopyButton(key: ValueKey('copy-${e.id}'), text: () => e.markdown, label: 'Copy Markdown'),
      if (widget.onOpenApi != null && api != null)
        OutlinedButton(onPressed: () => widget.onOpenApi!(api), child: const Text('Open API')),
    ]);
    if (wide) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: title),
        const SizedBox(width: AppSpacing.md),
        actions,
      ]);
    }
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [title, const SizedBox(height: AppSpacing.md), actions]);
  }
}

class _Line {
  final String text;
  final bool bullet;
  final bool nested;
  const _Line(this.text, {required this.bullet, required this.nested});
}

class _Section {
  final String? heading;
  final List<_Line> lines = [];
  _Section(this.heading);
}

/// Drops the document and version titles, which the entry header already shows.
List<_Section> _parse(String markdown, String? api, String? version) {
  final out = <_Section>[];
  _Section? current;
  for (final raw in markdown.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      final heading = line.replaceFirst(RegExp(r'^#+'), '').trim();
      final lower = heading.toLowerCase();
      if (lower == 'changelog' ||
          lower == version?.toLowerCase() ||
          RegExp(r'^(after|before)\b').hasMatch(lower) ||
          (api != null && lower.contains(api.toLowerCase())) ||
          RegExp(r'^v?\d+\.\d+').hasMatch(heading)) {
        current = null;
        continue;
      }
      current = _Section(_sentenceCase(heading));
      out.add(current);
      continue;
    }
    final nested = RegExp(r'^\s{2,}[-*] ').hasMatch(raw);
    final isBullet = line.startsWith('- ') || line.startsWith('* ');
    final body = isBullet ? line.substring(2).trim() : line;
    if (current == null) {
      if (RegExp(r'^v?\d+\.\d+').hasMatch(body) || body == version) continue;
      current = _Section(null);
      out.add(current);
    }
    current.lines.add(_Line(body, bullet: isBullet && !nested, nested: nested));
  }
  return out;
}

String _sentenceCase(String heading) {
  final words = heading.replaceFirst(RegExp(r'^[^A-Za-z0-9]+'), '').split(' ');
  for (var i = 1; i < words.length; i++) {
    if (RegExp(r'^[A-Z][a-z]+$').hasMatch(words[i])) words[i] = words[i].toLowerCase();
  }
  return words.join(' ');
}

Tone? _toneFor(String heading) {
  final h = heading.toLowerCase();
  if (h.contains('break')) return Tone.breaking;
  if (h.startsWith('add')) return Tone.accent;
  if (h.startsWith('safe') || h.startsWith('change') || h.startsWith('remov')) return Tone.safe;
  return null;
}

/// The generated Markdown, sized to its content.
class ChangelogBody extends StatelessWidget {
  final String markdown;
  final String? api;
  final String? version;
  const ChangelogBody({super.key, required this.markdown, this.api, this.version});

  static final _inline = RegExp(
      r'`([^`]+)`|\*\*(.+?)\*\*|(?<![A-Za-z0-9])_(.+?)_(?![A-Za-z0-9])');

  List<InlineSpan> _spans(BuildContext context, String text) {
    final mono = context.t.mono.copyWith(fontSize: 12.5);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in _inline.allMatches(text)) {
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      final code = m.group(1);
      final strong = m.group(2);
      if (code != null) {
        spans.add(TextSpan(text: code, style: mono));
      } else if (strong != null) {
        spans.add(TextSpan(
            text: strong.replaceAll('`', ''),
            style: (strong.contains('`') ? mono : TextStyle(color: context.c.text))
                .copyWith(fontWeight: FontWeight.w600)));
      } else {
        spans.add(TextSpan(
            style: const TextStyle(fontStyle: FontStyle.italic),
            children: _spans(context, m.group(3)!)));
      }
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return spans;
  }

  Widget _line(BuildContext context, _Line line) {
    final style = line.nested ? context.t.small : context.t.body;
    final text = Text.rich(TextSpan(children: _spans(context, line.text)), style: style);
    if (line.nested) {
      return Padding(padding: const EdgeInsets.only(left: 16, top: 3), child: text);
    }
    if (!line.bullet) return Padding(padding: const EdgeInsets.only(top: 8), child: text);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 4,
          height: 4,
          margin: const EdgeInsets.only(top: 9, left: 2, right: 10),
          decoration: BoxDecoration(color: context.c.textMuted, shape: BoxShape.circle),
        ),
        Expanded(child: text),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sections = _parse(markdown, api, version);
    return SelectionArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, s) in sections.indexed) ...[
          if (i > 0) const SizedBox(height: AppSpacing.lg),
          if (s.heading != null)
            Row(children: [
              if (_toneFor(s.heading!) != null) ...[
                VerdictIcon(_toneFor(s.heading!)!),
                const SizedBox(width: 8),
              ],
              Expanded(child: Text(s.heading!, style: context.t.heading)),
            ]),
          for (final line in s.lines) _line(context, line),
        ],
      ]),
    );
  }
}
