import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../util/file_upload.dart';
import '../widgets.dart';

/// One spec the user is working with, and where it came from. Outlives the widgets that show it,
/// so switching views keeps a paste.
class SpecSource extends ChangeNotifier {
  String _text = '';
  String? _origin;

  String get text => _text;
  String? get origin => _origin;
  bool get isEmpty => _text.trim().isEmpty;

  void set(String text, {String? origin}) {
    _text = text;
    _origin = origin;
    notifyListeners();
  }
}

String recordedLabel(LatestSpec spec) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
  ];
  final saved = DateTime.tryParse(spec.savedAt ?? '')?.toLocal();
  final version = spec.versionLabel ?? '';
  return [
    if (version.isNotEmpty) version,
    saved == null
        ? 'last recorded'
        : 'recorded ${saved.day} ${months[saved.month - 1]} ${saved.year}',
  ].join(', ');
}

/// A place to put a spec: type, paste, or load one. Fills the height it is given.
class SpecSlot extends StatefulWidget {
  final ApiClient api;
  final String title;
  final String hint;
  final SpecSource source;
  final LatestSpec? recorded;
  const SpecSlot({
    super.key,
    required this.api,
    required this.title,
    required this.hint,
    required this.source,
    this.recorded,
  });

  @override
  State<SpecSlot> createState() => _SpecSlotState();
}

enum _Load { recorded, file, zip }

class _SpecSlotState extends State<SpecSlot> {
  /// A text field lays out every line it holds, which is too slow for large specs. Past this size
  /// the spec is shown as a read-only list.
  static const _editable = 24000;

  late final _field = TextEditingController(text: _short(widget.source.text));
  bool _busy = false;
  Object? _error;

  static String _short(String s) => s.length > _editable ? '' : s;

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_onSource);
  }

  @override
  void didUpdateWidget(covariant SpecSlot old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source) {
      old.source.removeListener(_onSource);
      widget.source.addListener(_onSource);
      _onSource();
    }
  }

  @override
  void dispose() {
    widget.source.removeListener(_onSource);
    _field.dispose();
    super.dispose();
  }

  void _onSource() {
    if (!mounted) return;
    final text = _short(widget.source.text);
    if (_field.text != text) _field.text = text;
    setState(() {});
  }

  Future<void> _load(_Load from) async {
    setState(() => _error = null);
    if (from == _Load.recorded) {
      widget.source.set(widget.recorded!.spec, origin: recordedLabel(widget.recorded!));
      return;
    }
    try {
      if (from == _Load.file) {
        final text = await pickTextFile();
        if (text != null) widget.source.set(text, origin: 'from a file');
        return;
      }
      final picked = await pickBinaryFile();
      if (picked == null || !mounted) return;
      setState(() => _busy = true);
      final spec = await widget.api.extractSpecFromZip(picked.bytes, picked.name);
      widget.source.set(spec.spec, origin: 'from ${picked.name}');
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final source = widget.source;
    final large = source.text.length > _editable;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 34,
        child: Row(children: [
          Text(widget.title, style: context.t.heading),
          const SizedBox(width: 8),
          Expanded(
            child: Text(source.origin ?? '',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.small),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(8),
              child: BrandMark(size: 18, live: true),
            ),
          if (!source.isEmpty)
            IconButton(
                tooltip: 'Clear',
                onPressed: () => source.set(''),
                icon: const Icon(Icons.close, size: 17)),
          PopupMenuButton<_Load>(
            tooltip: 'Load a spec',
            onSelected: _load,
            enabled: !_busy,
            offset: const Offset(0, 36),
            itemBuilder: (_) => [
              if (widget.recorded != null)
                PopupMenuItem(
                    value: _Load.recorded,
                    height: 40,
                    child: Text('Current spec (${recordedLabel(widget.recorded!)})')),
              const PopupMenuItem(
                  value: _Load.file, height: 40, child: Text('OpenAPI or RAML file')),
              const PopupMenuItem(value: _Load.zip, height: 40, child: Text('RAML project zip')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Load', style: context.t.label.copyWith(color: c.accentText)),
                Icon(Icons.arrow_drop_down, size: 18, color: c.accentText),
              ]),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 4),
      Expanded(
        child: large
            ? _Preview(text: source.text)
            : TextField(
                controller: _field,
                expands: true,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                style: context.t.mono,
                onChanged: (v) => source.set(v),
                decoration: InputDecoration(
                    hintText: widget.hint, hintMaxLines: 3, contentPadding: const EdgeInsets.all(12)),
              ),
      ),
      if (_error != null)
        Padding(padding: const EdgeInsets.only(top: 8), child: InlineError(error: _error!)),
    ]);
  }
}

class _Preview extends StatelessWidget {
  final String text;
  const _Preview({required this.text});

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    return Container(
      decoration: BoxDecoration(
        color: context.c.inset,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: context.c.lineStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: lines.length,
            itemBuilder: (context, i) => Text(lines[i],
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.mono),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: context.c.line))),
          child: Text('${lines.length} lines, too large to edit here. Clear it to use another.',
              style: context.t.caption),
        ),
      ]),
    );
  }
}
