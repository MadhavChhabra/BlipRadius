import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../pins.dart';
import '../theme.dart';
import '../widgets.dart';
import 'skeleton.dart';

class SearchSelection {
  final String api;
  final String? endpoint;
  final String? field;
  const SearchSelection({required this.api, this.endpoint, this.field});
}

Future<SearchSelection?> showGlobalSearch(BuildContext context, ApiClient api) {
  return showDialog<SearchSelection>(
    context: context,
    builder: (_) => _SearchPalette(api: api),
  );
}

class _Hit {
  final String group;
  final IconData icon;
  final String name;
  final String? context;
  final bool mono;
  final bool pinned;
  final SearchSelection selection;
  const _Hit(this.group, this.icon, this.name, this.selection,
      {this.context, this.mono = false, this.pinned = false});
}

List<_Hit> _hitsFor(SearchResults r) {
  final pinned = Pins.instance.pinned;
  int rank(String api) {
    final i = pinned.indexOf(api);
    return i < 0 ? pinned.length : i;
  }

  // Indexed so unpinned APIs keep the server's order.
  final apis = r.apis.indexed.toList()
    ..sort((a, b) {
      final byPin = rank(a.$2.api).compareTo(rank(b.$2.api));
      return byPin != 0 ? byPin : a.$1.compareTo(b.$1);
    });
  return [
    for (final (_, a) in apis)
      _Hit('APIs and apps', Icons.api_outlined, a.api, SearchSelection(api: a.api),
          pinned: pinned.contains(a.api)),
    for (final e in r.endpoints)
      _Hit('Endpoints', Icons.route_outlined, e.endpoint,
          SearchSelection(api: e.api, endpoint: e.endpoint),
          context: e.api, mono: true),
    for (final f in r.fields)
      _Hit('Fields', Icons.data_object_outlined, f.field,
          SearchSelection(api: f.api, endpoint: f.endpoint, field: f.field),
          context: '${f.api}  ${f.endpoint}', mono: true),
  ];
}

class _SearchPalette extends StatefulWidget {
  final ApiClient api;
  const _SearchPalette({required this.api});

  @override
  State<_SearchPalette> createState() => _SearchPaletteState();
}

class _SearchPaletteState extends State<_SearchPalette> {
  Timer? _debounce;
  String _query = '';
  String _shownQuery = '';
  List<_Hit>? _hits;
  Object? _error;
  int _request = 0;
  int _focus = 0;
  bool _enterPending = false;
  bool _closed = false;
  final ScrollController _scroll = ScrollController();
  List<GlobalKey> _keys = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _onQueryChanged(String v) {
    final next = v.trim();
    if (next == _query) return;
    _query = next;
    _enterPending = false;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 140), _load);
  }

  Future<void> _load() async {
    _debounce?.cancel();
    final request = ++_request;
    final query = _query;
    try {
      final results = await widget.api.search(query);
      if (!mounted || request != _request) return;
      final hits = _hitsFor(results);
      setState(() {
        _hits = hits;
        _keys = List.generate(hits.length, (_) => GlobalKey());
        _shownQuery = query;
        _error = null;
        _focus = 0;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
      if (_enterPending && hits.isNotEmpty) _choose(hits.first.selection);
      _enterPending = false;
    } catch (e) {
      if (!mounted || request != _request) return;
      _enterPending = false;
      setState(() => _error = e);
    }
  }

  void _choose(SearchSelection selection) {
    if (_closed) return;
    _closed = true;
    Navigator.of(context).pop(selection);
  }

  void _submit() {
    if (_error != null) return;
    // Results on screen answer an older query: wait for the right ones rather than open a wrong one.
    if (_query != _shownQuery || _hits == null) {
      _enterPending = true;
      _load();
    } else if (_hits!.isNotEmpty) {
      _choose(_hits![_focus].selection);
    }
  }

  void _move(int step) {
    final n = _hits!.length;
    setState(() => _focus = (_focus + step) % n);
    if (_focus == 0) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    final row = _keys[_focus].currentContext;
    if (row == null) return;
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ]) {
      Scrollable.ensureVisible(row, alignmentPolicy: policy);
    }
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (!_closed) {
        _closed = true;
        Navigator.of(context).pop();
      }
      return KeyEventResult.handled;
    }
    if (_error != null) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      _submit();
      return KeyEventResult.handled;
    }
    if (_hits == null || _hits!.isEmpty) return KeyEventResult.ignored;
    // Ctrl+J/K move too; bare letters belong to the query.
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (key == LogicalKeyboardKey.arrowDown || (ctrl && key == LogicalKeyboardKey.keyJ)) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || (ctrl && key == LogicalKeyboardKey.keyK)) {
      _move(-1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      alignment: Alignment.topCenter,
      insetPadding: EdgeInsets.fromLTRB(16, size.height * 0.12, 16, 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 620, maxHeight: size.height * 0.7),
        child: LayoutBuilder(builder: (context, box) {
          final narrow = box.maxWidth < 480;
          return Container(
            key: const ValueKey('search-palette'),
            decoration: BoxDecoration(
              color: c.raised,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.line),
              boxShadow: c.floating,
            ),
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _handleKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: TextField(
                      autofocus: true,
                      style: context.t.body.copyWith(color: c.text, fontSize: 15),
                      decoration: InputDecoration(
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        prefixIcon: Icon(Icons.search, size: 18, color: c.textMuted),
                        prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 18),
                        hintText: 'Search APIs, endpoints and fields',
                      ),
                      onChanged: _onQueryChanged,
                      onEditingComplete: () {},
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                  const Divider(),
                  Flexible(child: _body(context, narrow)),
                  if (!narrow) ...[const Divider(), _footer(context)],
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _body(BuildContext context, bool narrow) {
    if (_error != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: InlineError(error: _error!, onRetry: _load),
      );
    }
    final hits = _hits;
    if (hits == null) return const SkeletonList(rows: 3);
    if (hits.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Text(
          _shownQuery.isEmpty
              ? 'Nothing to search yet. Connect a source and sync.'
              : 'No matches for "$_shownQuery".',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: context.t.small,
        ),
      );
    }
    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, hit) in hits.indexed) ...[
          if (i == 0 || hits[i - 1].group != hit.group)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
              child: Text(hit.group,
                  style: context.t.caption.copyWith(fontWeight: FontWeight.w600)),
            ),
          _row(context, i, hit, narrow),
        ],
      ]),
    );
  }

  Widget _row(BuildContext context, int index, _Hit hit, bool narrow) {
    final name = _highlighted(
        context, hit.name, hit.mono ? context.t.mono : context.t.item);
    final detail = hit.context == null
        ? null
        : _highlighted(context, hit.context!, context.t.caption);
    return Focus(
      key: _keys[index],
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (has) {
        if (has && mounted) setState(() => _focus = index);
      },
      child: Semantics(
        selected: _focus == index,
        child: Tappable(
          selected: _focus == index,
          onTap: () => _choose(hit.selection),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [
              Icon(hit.icon, size: 16, color: context.c.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: detail == null
                    ? name
                    : narrow
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [name, detail])
                        : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            Flexible(flex: 3, child: name),
                            const SizedBox(width: 12),
                            Flexible(flex: 2, child: detail),
                          ]),
              ),
              if (hit.pinned) ...[
                const SizedBox(width: 8),
                Icon(Icons.push_pin, size: 14, color: context.c.textMuted, semanticLabel: 'Pinned'),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _highlighted(BuildContext context, String text, TextStyle style) {
    final q = _shownQuery.toLowerCase();
    final at = q.isEmpty ? -1 : text.toLowerCase().indexOf(q);
    final end = at + q.length;
    return Text.rich(
      at < 0 || end > text.length
          ? TextSpan(text: text)
          : TextSpan(children: [
              TextSpan(text: text.substring(0, at)),
              TextSpan(
                  text: text.substring(at, end),
                  style: TextStyle(color: context.c.accentText, fontWeight: FontWeight.w600)),
              TextSpan(text: text.substring(end)),
            ]),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _footer(BuildContext context) {
    Widget hint(List<String> keys, String label) =>
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (final k in keys) ...[KeyCap(k), const SizedBox(width: 4)],
          const SizedBox(width: 2),
          Text(label, style: context.t.caption),
        ]);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Wrap(spacing: 16, runSpacing: 6, children: [
        hint(const ['Up', 'Down'], 'Move'),
        hint(const ['Enter'], 'Open'),
        hint(const ['Esc'], 'Close'),
      ]),
    );
  }
}
