import 'package:flutter/material.dart';

import 'util/file_upload.dart' as web_util;

const String kSans = 'IBMPlexSans';
const String kMono = 'IBMPlexMono';

/// Every colour in the app, per theme. Screens use `context.c`, never a hex value.
///
/// [breaking], [unknown] and [safe] are only for answers about a change. API layers have their
/// own ramp.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final Brightness brightness;

  /// Page ground, the panels on it, wells cut into a panel, and floating menus.
  final Color canvas, surface, inset, raised;
  final Color text, textSecondary, textMuted, textDisabled;
  final Color line, lineStrong;
  final Color hover, pressed;

  /// Actions, selection and focus.
  final Color accent, accentHover, onAccent, accentSoft, accentText;

  final Color breaking, breakingSoft, breakingLine;
  final Color unknown, unknownSoft, unknownLine;
  final Color safe, safeSoft, safeLine;

  final Color app, experience, process, system, backend, unclassified;

  final Color shadow;

  const AppPalette({
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.inset,
    required this.raised,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.textDisabled,
    required this.line,
    required this.lineStrong,
    required this.hover,
    required this.pressed,
    required this.accent,
    required this.accentHover,
    required this.onAccent,
    required this.accentSoft,
    required this.accentText,
    required this.breaking,
    required this.breakingSoft,
    required this.breakingLine,
    required this.unknown,
    required this.unknownSoft,
    required this.unknownLine,
    required this.safe,
    required this.safeSoft,
    required this.safeLine,
    required this.app,
    required this.experience,
    required this.process,
    required this.system,
    required this.backend,
    required this.unclassified,
    required this.shadow,
  });

  static const light = AppPalette(
    brightness: Brightness.light,
    canvas: Color(0xFFF2F5FA),
    surface: Color(0xFFFFFFFF),
    inset: Color(0xFFF5F7FB),
    raised: Color(0xFFFFFFFF),
    text: Color(0xFF101B31),
    textSecondary: Color(0xFF3A4761),
    textMuted: Color(0xFF55617A),
    textDisabled: Color(0xFF97A2B7),
    line: Color(0xFFDDE3EE),
    lineStrong: Color(0xFFC2CBDC),
    hover: Color(0x0D1B3A8A),
    pressed: Color(0x1A1B3A8A),
    accent: Color(0xFF2B55E6),
    accentHover: Color(0xFF2146CB),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE7EDFE),
    accentText: Color(0xFF2146CB),
    breaking: Color(0xFFC01E35),
    breakingSoft: Color(0xFFFDEDEE),
    breakingLine: Color(0xFFF1C1C4),
    unknown: Color(0xFF8A5600),
    unknownSoft: Color(0xFFFDF4E2),
    unknownLine: Color(0xFFEAD09D),
    safe: Color(0xFF14734A),
    safeSoft: Color(0xFFE8F6EF),
    safeLine: Color(0xFFB4DDC8),
    app: Color(0xFF0B7698),
    experience: Color(0xFF2F62D9),
    process: Color(0xFF6A47D1),
    system: Color(0xFF9A37A6),
    backend: Color(0xFF56637B),
    unclassified: Color(0xFF6B7485),
    shadow: Color(0x1F1B2B4B),
  );

  static const dark = AppPalette(
    brightness: Brightness.dark,
    canvas: Color(0xFF0B1220),
    surface: Color(0xFF121A2B),
    inset: Color(0xFF0E1626),
    raised: Color(0xFF192338),
    text: Color(0xFFEAF0FB),
    textSecondary: Color(0xFFC3CEE3),
    textMuted: Color(0xFF97A5C0),
    textDisabled: Color(0xFF5E6C87),
    line: Color(0xFF232F47),
    lineStrong: Color(0xFF384764),
    hover: Color(0x0FB9CCFF),
    pressed: Color(0x1FB9CCFF),
    accent: Color(0xFF7F9DFF),
    accentHover: Color(0xFF9AB2FF),
    onAccent: Color(0xFF0B1220),
    accentSoft: Color(0xFF1B2950),
    accentText: Color(0xFFA6BAFF),
    breaking: Color(0xFFFF7378),
    breakingSoft: Color(0xFF351A24),
    breakingLine: Color(0xFF6A2D38),
    unknown: Color(0xFFF2B347),
    unknownSoft: Color(0xFF2E2616),
    unknownLine: Color(0xFF5C4920),
    safe: Color(0xFF4CCB8D),
    safeSoft: Color(0xFF122C26),
    safeLine: Color(0xFF245540),
    app: Color(0xFF4CC4E6),
    experience: Color(0xFF7BA2FF),
    process: Color(0xFFB39BFF),
    system: Color(0xFFE08CEB),
    backend: Color(0xFF9DAAC3),
    unclassified: Color(0xFF8793AA),
    shadow: Color(0x73000000),
  );

  bool get isDark => brightness == Brightness.dark;

  Color layer(String layer) => switch (layer) {
        'APP' => app,
        'EXPERIENCE' => experience,
        'PROCESS' => process,
        'SYSTEM' => system,
        'BACKEND' => backend,
        _ => unclassified,
      };

  (Color fg, Color bg, Color line) tone(Tone tone) => switch (tone) {
        Tone.breaking => (breaking, breakingSoft, breakingLine),
        Tone.unknown => (unknown, unknownSoft, unknownLine),
        Tone.safe => (safe, safeSoft, safeLine),
        Tone.accent => (accentText, accentSoft, Color.lerp(accentSoft, accent, 0.35)!),
        Tone.neutral => (textMuted, inset, line),
      };

  List<BoxShadow> get floating => [
        BoxShadow(color: shadow, blurRadius: 28, offset: const Offset(0, 10)),
        BoxShadow(color: shadow.withOpacity(shadow.opacity * 0.5), blurRadius: 4, offset: const Offset(0, 1)),
      ];

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    Color m(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvas: m(canvas, other.canvas),
      surface: m(surface, other.surface),
      inset: m(inset, other.inset),
      raised: m(raised, other.raised),
      text: m(text, other.text),
      textSecondary: m(textSecondary, other.textSecondary),
      textMuted: m(textMuted, other.textMuted),
      textDisabled: m(textDisabled, other.textDisabled),
      line: m(line, other.line),
      lineStrong: m(lineStrong, other.lineStrong),
      hover: m(hover, other.hover),
      pressed: m(pressed, other.pressed),
      accent: m(accent, other.accent),
      accentHover: m(accentHover, other.accentHover),
      onAccent: m(onAccent, other.onAccent),
      accentSoft: m(accentSoft, other.accentSoft),
      accentText: m(accentText, other.accentText),
      breaking: m(breaking, other.breaking),
      breakingSoft: m(breakingSoft, other.breakingSoft),
      breakingLine: m(breakingLine, other.breakingLine),
      unknown: m(unknown, other.unknown),
      unknownSoft: m(unknownSoft, other.unknownSoft),
      unknownLine: m(unknownLine, other.unknownLine),
      safe: m(safe, other.safe),
      safeSoft: m(safeSoft, other.safeSoft),
      safeLine: m(safeLine, other.safeLine),
      app: m(app, other.app),
      experience: m(experience, other.experience),
      process: m(process, other.process),
      system: m(system, other.system),
      backend: m(backend, other.backend),
      unclassified: m(unclassified, other.unclassified),
      shadow: m(shadow, other.shadow),
    );
  }
}

/// What a coloured element is saying. [breaking], [unknown] and [safe] are answers about a change.
enum Tone { breaking, unknown, safe, accent, neutral }

/// The type scale. Mono is for things a developer would copy into code: API names in lists stay in
/// the sans face, endpoints, fields, versions and paths are mono.
class AppText {
  final AppPalette _c;
  const AppText(this._c);

  TextStyle _sans(double size, FontWeight w, double height, Color color, [double spacing = 0]) =>
      TextStyle(
          fontFamily: kSans,
          fontSize: size,
          fontWeight: w,
          height: height,
          letterSpacing: spacing,
          color: color);

  TextStyle get display => _sans(26, FontWeight.w600, 1.25, _c.text, -0.5);
  TextStyle get title => _sans(20, FontWeight.w600, 1.3, _c.text, -0.3);
  TextStyle get section => _sans(16, FontWeight.w600, 1.35, _c.text, -0.1);
  TextStyle get heading => _sans(14, FontWeight.w600, 1.4, _c.text);
  TextStyle get body => _sans(14, FontWeight.w400, 1.5, _c.textSecondary);
  TextStyle get item => _sans(14, FontWeight.w500, 1.4, _c.text);
  TextStyle get small => _sans(13, FontWeight.w400, 1.5, _c.textMuted);
  TextStyle get label => _sans(13, FontWeight.w500, 1.3, _c.text);
  TextStyle get caption => _sans(12, FontWeight.w400, 1.4, _c.textMuted);
  TextStyle get stat => _sans(28, FontWeight.w600, 1.1, _c.text, -0.8)
      .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  TextStyle get mono => TextStyle(
      fontFamily: kMono, fontSize: 13, height: 1.5, fontWeight: FontWeight.w400, color: _c.text);
  TextStyle get monoSmall => TextStyle(
      fontFamily: kMono,
      fontSize: 12,
      height: 1.45,
      fontWeight: FontWeight.w400,
      color: _c.textMuted);
}

extension AppThemeContext on BuildContext {
  AppPalette get c {
    final theme = Theme.of(this);
    return theme.extension<AppPalette>() ??
        (theme.brightness == Brightness.dark ? AppPalette.dark : AppPalette.light);
  }

  AppText get t => AppText(c);

  bool get reduceMotion => MediaQuery.maybeDisableAnimationsOf(this) ?? false;
}

class AppRadius {
  static const control = 7.0;
  static const panel = 12.0;
  static const node = 9.0;
  static const tag = 5.0;
}

class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

class AppMotion {
  static const fast = Duration(milliseconds: 130);
  static const base = Duration(milliseconds: 220);

  /// The blast radius ripple.
  static const blast = Duration(milliseconds: 1100);
  static const curve = Cubic(0.16, 1, 0.3, 1);
}

String layerName(String layer) => switch (layer) {
      'APP' => 'Consumer app',
      'EXPERIENCE' => 'Experience API',
      'PROCESS' => 'Process API',
      'SYSTEM' => 'System API',
      'BACKEND' => 'System of record',
      _ => 'Unclassified',
    };

String layerPlural(String layer) => switch (layer) {
      'APP' => 'Consumer apps',
      'EXPERIENCE' => 'Experience',
      'PROCESS' => 'Process',
      'SYSTEM' => 'System',
      'BACKEND' => 'Systems of record',
      _ => 'Unclassified',
    };

Tone toneForClassification(String c) => switch (c.toUpperCase()) {
      'BREAKING' => Tone.breaking,
      'ADDITIVE' => Tone.accent,
      'NON_BREAKING' => Tone.safe,
      _ => Tone.neutral,
    };

String classificationLabel(String c) => switch (c.toUpperCase()) {
      'BREAKING' => 'Breaking',
      'ADDITIVE' => 'Added',
      'NON_BREAKING' => 'Safe',
      _ => c,
    };

/// System by default, with an override that survives a reload.
class ThemeController extends ValueNotifier<ThemeMode> {
  static final ThemeController instance = ThemeController._();
  ThemeController._() : super(_stored());

  static const _key = 'themeMode';

  static ThemeMode _stored() => switch (web_util.loadStoredSetting(_key)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  void choose(ThemeMode mode) {
    web_util.storeSetting(_key, mode == ThemeMode.system ? null : mode.name);
    value = mode;
  }
}

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? AppPalette.dark : AppPalette.light;
  final t = AppText(c);

  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: c.accentSoft,
    onPrimaryContainer: c.accentText,
    secondary: c.accent,
    onSecondary: c.onAccent,
    error: c.breaking,
    onError: c.isDark ? c.canvas : Colors.white,
    surface: c.surface,
    onSurface: c.text,
    onSurfaceVariant: c.textMuted,
    surfaceContainerLowest: c.canvas,
    surfaceContainerHigh: c.raised,
    surfaceContainerHighest: c.inset,
    outline: c.lineStrong,
    outlineVariant: c.line,
    shadow: c.shadow,
  );

  final controlShape =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control));
  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.control),
      borderSide: BorderSide(color: color, width: width));

  WidgetStateProperty<BorderSide?> focusSide(BorderSide? rest) =>
      WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused)
          ? BorderSide(color: c.accentText, width: 2)
          : (s.contains(WidgetState.disabled) && rest != null ? BorderSide(color: c.line) : rest));

  const buttonPadding = EdgeInsets.symmetric(horizontal: 14, vertical: 0);
  const buttonSize = Size(0, 36);
  const buttonText = TextStyle(fontFamily: kSans, fontSize: 13, fontWeight: FontWeight.w600);

  return ThemeData(
    useMaterial3: true,
    // Desktop browsers default to compact density, which shrinks buttons below the fields beside them.
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    brightness: brightness,
    colorScheme: scheme,
    extensions: [c],
    fontFamily: kSans,
    splashFactory: NoSplash.splashFactory,
    highlightColor: c.pressed,
    hoverColor: c.hover,
    focusColor: c.pressed,
    scaffoldBackgroundColor: c.canvas,
    canvasColor: c.raised,
    dividerColor: c.line,
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    textTheme: TextTheme(
      headlineMedium: t.display,
      headlineSmall: t.title,
      titleLarge: t.title,
      titleMedium: t.section,
      titleSmall: t.heading,
      bodyLarge: t.body.copyWith(color: c.text),
      bodyMedium: t.body,
      bodySmall: t.small,
      labelLarge: t.label,
      labelMedium: t.caption,
      labelSmall: t.caption,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionColor: c.accent.withOpacity(0.28),
      selectionHandleColor: c.accent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: c.inset,
      hoverColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      hintStyle: t.body.copyWith(color: c.textMuted),
      labelStyle: t.body.copyWith(color: c.textMuted),
      floatingLabelStyle: t.caption.copyWith(color: c.accentText),
      errorStyle: t.caption.copyWith(color: c.breaking),
      border: field(c.lineStrong),
      enabledBorder: field(c.lineStrong),
      disabledBorder: field(c.line),
      focusedBorder: field(c.accent, 2),
      errorBorder: field(c.breaking),
      focusedErrorBorder: field(c.breaking, 2),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: c.isDark ? const Color(0xFF2A3753) : const Color(0xFF16223B),
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      textStyle: const TextStyle(
          fontFamily: kSans, color: Color(0xFFF2F6FF), fontSize: 12, height: 1.4),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      width: 420,
      backgroundColor: c.isDark ? const Color(0xFF2A3753) : const Color(0xFF16223B),
      actionTextColor: const Color(0xFFB4C6FF),
      contentTextStyle:
          const TextStyle(fontFamily: kSans, color: Color(0xFFF2F6FF), fontSize: 13, height: 1.4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.raised,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      shadowColor: c.shadow,
      textStyle: t.label,
      labelTextStyle: WidgetStatePropertyAll(t.label),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: c.line),
      ),
    ),
    dialogTheme: DialogTheme(
      backgroundColor: c.raised,
      surfaceTintColor: Colors.transparent,
      elevation: 24,
      shadowColor: c.shadow,
      titleTextStyle: t.title,
      contentTextStyle: t.body,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.line),
      ),
    ),
    iconTheme: IconThemeData(color: c.textMuted, size: 18),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.disabled)) return c.isDark ? c.line : const Color(0xFFE6EAF2);
          if (s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed)) {
            return c.accentHover;
          }
          return c.accent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? c.textDisabled : c.onAccent),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(buttonPadding),
        minimumSize: const WidgetStatePropertyAll(buttonSize),
        textStyle: const WidgetStatePropertyAll(buttonText),
        iconSize: const WidgetStatePropertyAll(17),
        shape: WidgetStatePropertyAll(controlShape),
        side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused)
            ? BorderSide(color: c.text, width: 2)
            : BorderSide.none),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(c.surface),
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? c.textDisabled : c.text),
        overlayColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.pressed) ? c.pressed : c.hover),
        padding: const WidgetStatePropertyAll(buttonPadding),
        minimumSize: const WidgetStatePropertyAll(buttonSize),
        textStyle: const WidgetStatePropertyAll(buttonText),
        iconSize: const WidgetStatePropertyAll(17),
        shape: WidgetStatePropertyAll(controlShape),
        side: focusSide(BorderSide(color: c.lineStrong)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? c.textDisabled : c.accentText),
        overlayColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.pressed) ? c.pressed : c.hover),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
        minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
        textStyle: const WidgetStatePropertyAll(buttonText),
        iconSize: const WidgetStatePropertyAll(16),
        shape: WidgetStatePropertyAll(controlShape),
        side: focusSide(null),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? c.textDisabled : c.textMuted),
        overlayColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.pressed) ? c.pressed : c.hover),
        iconSize: const WidgetStatePropertyAll(18),
        minimumSize: const WidgetStatePropertyAll(Size(36, 36)),
        fixedSize: const WidgetStatePropertyAll(Size(36, 36)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: WidgetStatePropertyAll(controlShape),
        side: focusSide(null),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      side: BorderSide(color: c.lineStrong, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      checkColor: WidgetStatePropertyAll(c.onAccent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.line,
      circularTrackColor: Colors.transparent,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.hovered) || s.contains(WidgetState.dragged)
              ? c.textDisabled
              : c.lineStrong),
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      crossAxisMargin: 2,
      mainAxisMargin: 4,
    ),
  );
}
