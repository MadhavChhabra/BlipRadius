import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apiguard_dashboard/theme.dart';

/// The palette has to stay readable in both themes, and the three verdicts have to stay apart from
/// each other and from the layer ramp for readers who cannot tell red from green.
void main() {
  double contrast(Color fg, Color bg) {
    final a = fg.computeLuminance(), b = bg.computeLuminance();
    return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
  }

  // Machado, Oliveira and Fernandes (2009), severity 1.0, applied to linear RGB.
  const protanopia = [
    [0.152286, 1.052583, -0.204868],
    [0.114503, 0.786281, 0.099216],
    [-0.003882, -0.048116, 1.051998],
  ];
  const deuteranopia = [
    [0.367322, 0.860646, -0.227968],
    [0.280085, 0.672501, 0.047413],
    [-0.011820, 0.042940, 0.968881],
  ];

  double linear(int channel) {
    final s = channel / 255;
    return s <= 0.04045 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  List<double> lab(Color colour, List<List<double>> vision) {
    final rgb = [linear(colour.red), linear(colour.green), linear(colour.blue)];
    final seen = [
      for (final row in vision)
        (row[0] * rgb[0] + row[1] * rgb[1] + row[2] * rgb[2]).clamp(0.0, 1.0),
    ];
    double f(double t) =>
        t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
    final x = f((0.4124 * seen[0] + 0.3576 * seen[1] + 0.1805 * seen[2]) / 0.95047);
    final y = f(0.2126 * seen[0] + 0.7152 * seen[1] + 0.0722 * seen[2]);
    final z = f((0.0193 * seen[0] + 0.1192 * seen[1] + 0.9505 * seen[2]) / 1.08883);
    return [116 * y - 16, 500 * (x - y), 200 * (y - z)];
  }

  double deltaE(Color a, Color b, List<List<double>> vision) {
    final p = lab(a, vision), q = lab(b, vision);
    return math.sqrt([for (var i = 0; i < 3; i++) math.pow(p[i] - q[i], 2)]
        .fold<double>(0, (sum, d) => sum + d));
  }

  for (final (theme, c) in [('light', AppPalette.light), ('dark', AppPalette.dark)]) {
    final grounds = {
      'canvas': c.canvas,
      'surface': c.surface,
      'inset': c.inset,
      'raised': c.raised,
    };
    final verdicts = {'breaking': c.breaking, 'unknown': c.unknown, 'safe': c.safe};
    final soft = {'breaking': c.breakingSoft, 'unknown': c.unknownSoft, 'safe': c.safeSoft};
    final layers = {
      'app': c.app,
      'experience': c.experience,
      'process': c.process,
      'system': c.system,
      'backend': c.backend,
      'unclassified': c.unclassified,
    };

    void check(List<String> failures, String what, Color fg, Color bg, double min) {
      final ratio = contrast(fg, bg);
      if (ratio < min) failures.add('$what ${ratio.toStringAsFixed(2)} < $min');
    }

    test('$theme: text is readable on every ground', () {
      final failures = <String>[];
      final texts = {
        'text': c.text,
        'textSecondary': c.textSecondary,
        'textMuted': c.textMuted,
        'accentText': c.accentText,
      };
      texts.forEach((name, fg) => grounds.forEach(
          (ground, bg) => check(failures, '$name on $ground', fg, bg, 4.5)));
      expect(failures, isEmpty);
    });

    test('$theme: action, verdict and selection colours are readable', () {
      final failures = <String>[];
      check(failures, 'onAccent on accent', c.onAccent, c.accent, 4.5);
      check(failures, 'onAccent on accentHover', c.onAccent, c.accentHover, 4.5);
      verdicts.forEach((name, fg) {
        check(failures, '$name on surface', fg, c.surface, 4.5);
        check(failures, '$name on ${name}Soft', fg, Color.alphaBlend(soft[name]!, c.surface), 4.5);
      });
      check(failures, 'accentText on accentSoft', c.accentText,
          Color.alphaBlend(c.accentSoft, c.surface), 4.5);
      expect(failures, isEmpty);
    });

    test('$theme: layer marks are visible on a panel', () {
      final failures = <String>[];
      layers.forEach((name, fg) => check(failures, '$name on surface', fg, c.surface, 3.0));
      expect(failures, isEmpty);
    });

    test('$theme: verdicts stay distinct under protanopia and deuteranopia', () {
      final failures = <String>[];
      final names = verdicts.keys.toList();
      for (final (vision, matrix) in [
        ('protanopia', protanopia),
        ('deuteranopia', deuteranopia),
      ]) {
        for (var i = 0; i < names.length; i++) {
          final others = {
            for (final n in names.skip(i + 1)) n: verdicts[n]!,
            ...layers,
          };
          others.forEach((other, colour) {
            final d = deltaE(verdicts[names[i]]!, colour, matrix);
            if (d < 12) failures.add('$vision: ${names[i]} / $other deltaE ${d.toStringAsFixed(1)}');
          });
        }
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    });
  }
}
