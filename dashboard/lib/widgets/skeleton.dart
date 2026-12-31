import 'package:flutter/material.dart';

import '../theme.dart';

/// A slow breathing fade over placeholder shapes. One controller per surface, however many shapes.
class Shimmer extends StatefulWidget {
  final Widget child;
  const Shimmer({super.key, required this.child});

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final Animation<double> _fade =
      Tween<double>(begin: 1, end: 0.45).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _fade, child: widget.child);
}

class SkeletonBox extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;
  const SkeletonBox({super.key, this.width, this.height = 12, this.radius = AppRadius.tag});

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: context.c.isDark ? context.c.line : const Color(0xFFE1E6F0),
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}

/// Placeholder rows shaped like the lists they stand in for.
class SkeletonList extends StatelessWidget {
  final int rows;
  final EdgeInsetsGeometry padding;
  const SkeletonList({super.key, this.rows = 4, this.padding = const EdgeInsets.all(AppSpacing.lg)});

  static const _widths = [0.62, 0.48, 0.7, 0.4];

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: Shimmer(
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            padding: padding,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (int i = 0; i < rows; i++) ...[
                if (i > 0) const SizedBox(height: 20),
                Row(children: [
                  const SkeletonBox(width: 28, height: 28, radius: AppRadius.control),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      FractionallySizedBox(
                          widthFactor: _widths[i % 4], child: const SkeletonBox(height: 12)),
                      const SizedBox(height: 7),
                      FractionallySizedBox(
                          widthFactor: _widths[(i + 2) % 4] * 0.6,
                          child: const SkeletonBox(height: 9)),
                    ]),
                  ),
                ]),
              ],
            ]),
          ),
        ),
      );
}
