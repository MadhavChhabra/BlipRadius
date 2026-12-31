import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'pins.dart';
import 'theme.dart';
import 'widgets/skeleton.dart';

/// The BlipRadius mark: rings spreading from a centre, with one blip caught at the edge. While
/// [live], a pulse travels out through the rings; the same motion marks loading and syncing.
class BrandMark extends StatefulWidget {
  final double size;
  final bool live;
  const BrandMark({super.key, this.size = 24, this.live = false});

  @override
  State<BrandMark> createState() => _BrandMarkState();
}

class _BrandMarkState extends State<BrandMark> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant BrandMark old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final run = widget.live && !context.reduceMotion;
    if (run && !_pulse.isAnimating) _pulse.repeat();
    if (!run && _pulse.isAnimating) {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: _BrandPainter(_pulse, context.c, widget.live),
          ),
        ),
      );
}

class _BrandPainter extends CustomPainter {
  final Animation<double> pulse;
  final AppPalette c;
  final bool live;
  _BrandPainter(this.pulse, this.c, this.live) : super(repaint: pulse);

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final centre = Offset(12 * u, 12 * u);
    final blip = Offset(19.4 * u, 4.6 * u);

    canvas.saveLayer(Offset.zero & size, Paint());
    void ring(double r, double w, double opacity) => canvas.drawCircle(
        centre,
        r * u,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * u
          ..color = c.accent.withOpacity(opacity));

    ring(10.5, 1.6, 0.38);
    ring(6.4, 1.8, 0.72);
    if (live) {
      final p = Curves.easeOut.transform(pulse.value);
      ring(2.8 + 7.7 * p, 2.2, (1 - p) * 0.9);
    }
    canvas.drawCircle(centre, 2.8 * u, Paint()..color = c.accent);
    canvas.drawCircle(blip, 4.5 * u, Paint()..blendMode = BlendMode.clear);
    canvas.restore();
    canvas.drawCircle(blip, 3 * u, Paint()..color = c.breaking);
  }

  @override
  bool shouldRepaint(covariant _BrandPainter old) => old.c != c || old.live != live;
}

/// A bordered panel with an optional heading row.
class AppPanel extends StatelessWidget {
  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final Color? fill;
  final Color? border;
  const AppPanel({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.fill,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration: BoxDecoration(
        color: fill ?? c.surface,
        borderRadius: BorderRadius.circular(AppRadius.panel),
        border: Border.all(color: border ?? c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding,
        child: title == null
            ? child
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  PanelTitle(title!, subtitle: subtitle, leading: leading, trailing: trailing),
                  const SizedBox(height: AppSpacing.md),
                  child,
                ],
              ),
      ),
    );
  }
}

class PanelTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  const PanelTitle(this.title, {super.key, this.subtitle, this.leading, this.trailing});

  @override
  Widget build(BuildContext context) => Row(children: [
        if (leading != null) ...[leading!, const SizedBox(width: AppSpacing.md)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: context.t.heading),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(subtitle!, style: context.t.small),
            ],
          ]),
        ),
        if (trailing != null) ...[const SizedBox(width: AppSpacing.md), trailing!],
      ]);
}

/// A verdict as a shape and a colour, so it works without colour: filled "!" breaks, hollow "?"
/// is unknown, a tick is safe.
class VerdictIcon extends StatelessWidget {
  final Tone tone;
  final double size;
  const VerdictIcon(this.tone, {super.key, this.size = 16});

  static IconData iconFor(Tone tone) => switch (tone) {
        Tone.breaking => Icons.error,
        Tone.unknown => Icons.help_outline,
        Tone.safe => Icons.check_circle_outline,
        Tone.accent => Icons.add_circle_outline,
        Tone.neutral => Icons.circle_outlined,
      };

  @override
  Widget build(BuildContext context) =>
      Icon(iconFor(tone), size: size, color: context.c.tone(tone).$1);
}

/// A small label with a meaning.
class Tag extends StatelessWidget {
  final String label;
  final Tone tone;
  final IconData? icon;
  final bool verdict;
  final bool mono;
  const Tag(this.label,
      {super.key, this.tone = Tone.neutral, this.icon, this.verdict = false, this.mono = false});

  factory Tag.classification(String classification) =>
      Tag(classificationLabel(classification), tone: toneForClassification(classification), verdict: true);

  @override
  Widget build(BuildContext context) {
    final (fg, bg, line) = context.c.tone(tone);
    final glyph = verdict ? VerdictIcon.iconFor(tone) : icon;
    return Container(
      padding: EdgeInsets.fromLTRB(glyph == null ? 7 : 5, 2, 7, 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.tag),
        border: Border.all(color: line),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (glyph != null) ...[Icon(glyph, size: 13, color: fg), const SizedBox(width: 4)],
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (mono ? context.t.monoSmall : context.t.caption)
                  .copyWith(color: fg, fontWeight: FontWeight.w500, height: 1.35)),
        ),
      ]),
    );
  }
}

/// The square that marks an API-led layer, always next to the layer's name or its map column.
class LayerMark extends StatelessWidget {
  final String layer;
  final double size;
  const LayerMark(this.layer, {super.key, this.size = 9});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: context.c.layer(layer),
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
      );
}

/// One choice out of a few, with the selection sliding between them.
class Segmented<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool expand;
  const Segmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget cell((T, String) o) {
      final on = o.$1 == value;
      return Semantics(
        button: true,
        selected: on,
        child: Tappable(
          onTap: () => onChanged(o.$1),
          radius: AppRadius.control - 2,
          child: AnimatedContainer(
            duration: AppMotion.fast,
            curve: AppMotion.curve,
            height: 28,
            padding: EdgeInsets.symmetric(horizontal: expand ? 4 : 11),
            decoration: BoxDecoration(
              color: on ? (c.isDark ? c.raised : c.surface) : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.control - 2),
              border: Border.all(color: on ? c.lineStrong : Colors.transparent),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(o.$2,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.t.label.copyWith(color: on ? c.text : c.textMuted)),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.inset,
        borderRadius: BorderRadius.circular(AppRadius.control + 1),
        border: Border.all(color: c.line),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [for (final o in options) expand ? Expanded(child: cell(o)) : Flexible(child: cell(o))],
      ),
    );
  }
}

/// A click target with the app's hover, press and keyboard focus treatment.
class Tappable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double radius;
  final bool selected;
  final String? tooltip;
  final ValueChanged<bool>? onHover;
  const Tappable({
    super.key,
    required this.child,
    required this.onTap,
    this.radius = AppRadius.control,
    this.selected = false,
    this.tooltip,
    this.onHover,
  });

  @override
  State<Tappable> createState() => _TappableState();
}

class _TappableState extends State<Tappable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final radius = BorderRadius.circular(widget.radius);
    Widget w = Material(
      type: MaterialType.transparency,
      child: Ink(
        decoration: BoxDecoration(
            color: widget.selected ? c.accentSoft : Colors.transparent, borderRadius: radius),
        child: InkWell(
          onTap: widget.onTap,
          onHover: widget.onHover,
          onFocusChange: (f) {
            final show = f && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
            if (show != _focused) setState(() => _focused = show);
          },
          borderRadius: radius,
          focusColor: Colors.transparent,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: _focused ? Border.all(color: c.accentText, width: 2) : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
    if (widget.tooltip != null) w = Tooltip(message: widget.tooltip!, child: w);
    return w;
  }
}

/// A message that belongs to the content beside it: what is wrong, and what to do about it.
class Callout extends StatelessWidget {
  final Tone tone;
  final String? title;
  final String message;
  final Widget? action;
  final IconData? icon;
  const Callout({
    super.key,
    required this.tone,
    required this.message,
    this.title,
    this.action,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final (fg, bg, line) = context.c.tone(tone);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.control + 1),
        border: Border.all(color: line),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Icon(icon ?? VerdictIcon.iconFor(tone), size: 17, color: fg),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (title != null)
              Text(title!, style: context.t.label.copyWith(color: fg, fontWeight: FontWeight.w600, height: 1.5)),
            SelectableText(message,
                style: context.t.small.copyWith(color: context.c.textSecondary)),
          ]),
        ),
        if (action != null) ...[const SizedBox(width: 10), action!],
      ]),
    );
  }
}

/// Copies [text] and confirms it in place.
class CopyButton extends StatefulWidget {
  final FutureOr<String> Function() text;
  final String label;
  final bool compact;
  final IconData icon;
  const CopyButton(
      {super.key,
      required this.text,
      required this.label,
      this.compact = false,
      this.icon = Icons.content_copy});

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  bool _done = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: await widget.text()));
    if (!mounted) return;
    setState(() => _done = true);
    _reset?.cancel();
    _reset = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _done = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final icon = AnimatedSwitcher(
      duration: AppMotion.fast,
      child: Icon(_done ? Icons.check : widget.icon,
          key: ValueKey(_done), size: 17, color: _done ? context.c.safe : null),
    );
    if (widget.compact) {
      return IconButton(
          tooltip: _done ? 'Copied' : widget.label, onPressed: _copy, icon: icon);
    }
    return OutlinedButton.icon(
        onPressed: _copy, icon: icon, label: Text(_done ? 'Copied' : widget.label));
  }
}

/// How much of the estate can be answered precisely: per field, per endpoint, or only app to app.
class DepthBar extends StatelessWidget {
  final GraphCoverage coverage;
  final double height;
  const DepthBar({super.key, required this.coverage, this.height = 6});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final field = math.max(coverage.fieldLevel, 0);
    final endpoint = math.max(coverage.endpointLevel - coverage.fieldLevel, 0);
    final rest = math.max(coverage.shallow, 0);
    final parts = [(field, c.safe), (endpoint, c.accent), (rest, c.lineStrong)]
        .where((p) => p.$1 > 0)
        .toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: parts.isEmpty
            ? ColoredBox(color: c.line, child: const SizedBox.expand())
            : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (i, p) in parts.indexed) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Expanded(flex: p.$1, child: ColoredBox(color: p.$2)),
                ],
              ]),
      ),
    );
  }
}

/// Page frame: heading, actions and content. The page scrolls unless [fill] is set, in which case
/// the content gets exactly the height of the window.
class PageFrame extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget child;
  final bool fill;
  final double maxWidth;
  const PageFrame({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.actions = const [],
    this.fill = false,
    this.maxWidth = measure,
  });

  static const measure = 1240.0;

  static double gutter(double width) => width < 600 ? 16 : (width < 1000 ? 24 : 32);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final g = gutter(box.maxWidth);
        final narrow = box.maxWidth < 720;
        final heading = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(title, style: context.t.title)),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Text(subtitle!, style: context.t.small),
            ),
          ],
        ]);
        final header = narrow
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                heading,
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: actions),
                ],
              ])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: heading),
                for (final a in actions) ...[const SizedBox(width: 8), a],
              ]);

        Widget centred(Widget w) => Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: w),
            );

        if (fill) {
          return Padding(
            padding: EdgeInsets.fromLTRB(g, 24, g, g < 24 ? 16 : 24),
            child: centred(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              header,
              const SizedBox(height: 18),
              Expanded(child: child),
            ])),
          );
        }
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(g, 24, g, 40),
          child: centred(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            header,
            const SizedBox(height: 18),
            child,
          ])),
        );
      });
}

/// Loads, fails with a way back, or shows content, with a short fade between them.
class AsyncView<T> extends StatelessWidget {
  final Future<T> future;
  final Widget Function(BuildContext, T) builder;
  final VoidCallback? onRetry;
  final Widget? loading;
  const AsyncView(
      {super.key, required this.future, required this.builder, this.onRetry, this.loading});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return loading ?? const SkeletonList();
        }
        if (snap.hasError) {
          return ApiErrorState(error: snap.error!, onRetry: onRetry);
        }
        return builder(context, snap.data as T);
      },
    );
  }
}

String cleanError(Object e) => e is TypeError || e is FormatException
    ? 'The server sent an answer this dashboard cannot read. They may be different versions.'
    : e.toString().replaceFirst('Exception: ', '').trim();

/// What kind of failure an API call hit.
class ApiErrorInfo {
  final IconData icon;
  final Tone tone;
  final String title;
  final String detail;
  final bool offline;

  /// False when sending the same thing again can only fail the same way.
  final bool retryable;
  const ApiErrorInfo(this.icon, this.tone, this.title, this.detail, this.offline,
      {this.retryable = true});
}

/// The parser's report without its own framing: what is wrong, and where.
String _parseProblem(String message) {
  final lines = message
      .replaceFirst(RegExp(r'^.*?failed to parse[^:]*:\s*', caseSensitive: false), '')
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.isEmpty) return 'Check that it is valid OpenAPI or RAML.';
  final reason = '${lines.first[0].toUpperCase()}${lines.first.substring(1)}';
  final at = RegExp(r'line (\d+), column (\d+)').firstMatch(message);
  return at == null || reason.contains(at.group(0)!)
      ? reason
      : 'Line ${at.group(1)}, column ${at.group(2)}: $reason.';
}

ApiErrorInfo describeApiError(Object error) {
  final msg = error.toString();
  final lower = msg.toLowerCase();
  if (msg.contains('401') || lower.contains('api key')) {
    return const ApiErrorInfo(
      Icons.lock_outline,
      Tone.unknown,
      'This server needs an API key',
      'Open the menu in the top bar, choose Server access and add your key, then retry.',
      false,
    );
  }
  if (lower.contains('did not respond within')) {
    return const ApiErrorInfo(
      Icons.hourglass_disabled_outlined,
      Tone.unknown,
      'The server took too long to answer',
      'It may be busy running a sync. Wait a moment and retry. Nothing was lost.',
      false,
    );
  }
  if (lower.contains('failed host lookup') ||
      lower.contains('socketexception') ||
      lower.contains('connection refused') ||
      lower.contains('clientexception') ||
      lower.contains('could not reach') ||
      lower.contains('xmlhttprequest') ||
      lower.contains('failed to fetch')) {
    return ApiErrorInfo(
      Icons.cloud_off_outlined,
      Tone.breaking,
      "Can't reach the BlipRadius server",
      'No response from ${apiBase.isEmpty ? 'this address' : apiBase}. Your last synced estate is '
          'still on the server.',
      true,
    );
  }
  if (lower.contains('failed to parse')) {
    return ApiErrorInfo(Icons.error_outline, Tone.breaking, 'That spec could not be read',
        _parseProblem(cleanError(error)), false,
        retryable: false);
  }
  return ApiErrorInfo(
      Icons.error_outline, Tone.breaking, 'Something went wrong', cleanError(error), false);
}

class ApiErrorState extends StatelessWidget {
  final Object error;
  final VoidCallback? onRetry;
  const ApiErrorState({super.key, required this.error, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final info = describeApiError(error);
    return StateMessage(
      icon: info.icon,
      tone: info.tone,
      title: info.title,
      message: info.detail,
      action: onRetry == null || !info.retryable
          ? null
          : OutlinedButton.icon(
              onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Retry')),
    );
  }
}

/// A failure inside a panel that still has other things to show.
class InlineError extends StatelessWidget {
  final Object error;
  final VoidCallback? onRetry;

  /// Replaces the headline when what was sent, not the server, is at fault.
  final String? inputTitle;
  const InlineError({super.key, required this.error, this.onRetry, this.inputTitle});

  @override
  Widget build(BuildContext context) {
    final info = describeApiError(error);
    return Callout(
      tone: info.tone,
      icon: info.icon,
      title: info.retryable ? info.title : (inputTitle ?? info.title),
      message: info.detail,
      action: onRetry == null || !info.retryable
          ? null
          : TextButton(onPressed: onRetry, child: const Text('Retry')),
    );
  }
}

/// Nothing here yet: why, and the one action that changes it.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  const EmptyState(
      {super.key, required this.icon, required this.title, this.message, this.action});

  @override
  Widget build(BuildContext context) =>
      StateMessage(icon: icon, title: title, message: message, action: action);
}

/// Shared by empty, error and all-clear states. Centres in a bounded space and sizes to its
/// content in a scrolling one.
class StateMessage extends StatelessWidget {
  final IconData icon;
  final Tone tone;
  final String title;
  final String? message;
  final Widget? action;
  const StateMessage({
    super.key,
    required this.icon,
    required this.title,
    this.tone = Tone.neutral,
    this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final (fg, bg, line) = context.c.tone(tone);
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.panel),
            border: Border.all(color: line),
          ),
          child: Icon(icon, size: 22, color: fg),
        ),
        const SizedBox(height: 14),
        Text(title, textAlign: TextAlign.center, style: context.t.section),
        if (message != null) ...[
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Text(message!, textAlign: TextAlign.center, style: context.t.small),
          ),
        ],
        if (action != null) ...[const SizedBox(height: 16), action!],
      ]),
    );
    return LayoutBuilder(
      builder: (context, box) => box.hasBoundedHeight
          ? Center(child: SingleChildScrollView(child: body))
          : Center(heightFactor: 1, child: body),
    );
  }
}

/// A keyboard key.
class KeyCap extends StatelessWidget {
  final String label;
  const KeyCap(this.label, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
        decoration: BoxDecoration(
          color: context.c.inset,
          borderRadius: BorderRadius.circular(AppRadius.tag),
          border: Border.all(color: context.c.line),
        ),
        child: Text(label, style: context.t.caption.copyWith(fontWeight: FontWeight.w500)),
      );
}

/// "Cmd" on a Mac, "Ctrl" everywhere else.
String get modKey => defaultTargetPlatform == TargetPlatform.macOS ? 'Cmd' : 'Ctrl';

/// Reviewers arrive as handles such as "gh:alice" or "@alice"; people read names.
String personName(String handle) =>
    handle.replaceFirst(RegExp(r'^(gh|github|bb|bitbucket):'), '').replaceFirst('@', '');

/// Keeps an API at the top of every picker, in this browser.
class PinButton extends StatelessWidget {
  final String api;
  const PinButton({super.key, required this.api});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Pins.instance,
        builder: (context, _) {
          final on = Pins.instance.isPinned(api);
          return IconButton(
            tooltip: on ? 'Unpin' : 'Pin to the top of lists',
            onPressed: () => Pins.instance.toggle(api),
            icon: Icon(on ? Icons.push_pin : Icons.push_pin_outlined,
                size: 18, color: on ? context.c.accentText : null),
          );
        },
      );
}

/// Narrows the list below it as you type. Used by every list in the app.
class FilterField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final VoidCallback onChanged;
  final VoidCallback? onSubmitted;
  final bool autofocus;
  const FilterField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
  });

  @override
  State<FilterField> createState() => _FilterFieldState();
}

class _FilterFieldState extends State<FilterField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        focusNode: _focus,
        autofocus: widget.autofocus,
        style: context.t.body.copyWith(color: context.c.text, height: 1.3),
        onChanged: (_) => widget.onChanged(),
        onSubmitted: widget.onSubmitted == null ? null : (_) => widget.onSubmitted!(),
        decoration: InputDecoration(
          hintText: widget.hint,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          constraints: const BoxConstraints(minHeight: 36),
          prefixIcon: Icon(Icons.search, size: 18, color: context.c.textMuted),
          prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 34),
          suffixIconConstraints: const BoxConstraints(maxHeight: 34, minWidth: 36, minHeight: 34),
          suffixIcon: widget.controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () {
                    widget.controller.clear();
                    widget.onChanged();
                    _focus.requestFocus();
                  },
                ),
        ),
      );
}

/// A text action that lines up with the text above and below it.
class InlineLink extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  const InlineLink(this.label, {super.key, this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textButtonTheme.style!.textStyle!.resolve(const {})!;
    final style = ButtonStyle(
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      textStyle: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.hovered)
          ? base.copyWith(
              decoration: TextDecoration.underline, decorationColor: context.c.accentText)
          : base),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: icon == null
          ? TextButton(style: style, onPressed: onPressed, child: Text(label))
          : TextButton.icon(
              style: style, onPressed: onPressed, icon: Icon(icon), label: Text(label)),
    );
  }
}
