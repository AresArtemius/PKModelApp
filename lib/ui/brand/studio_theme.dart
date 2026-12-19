import 'package:flutter/material.dart';
import 'brand_theme.dart';
import 'design_tokens.dart';

/// Scoped to screens already migrated to both Studio colour schemes.
class StudioPalette extends ThemeExtension<StudioPalette> {
  const StudioPalette._(this.dark, {this.porcelain = false});
  final bool dark;
  final bool porcelain;

  static const light = StudioPalette._(false);
  static const wine = StudioPalette._(false, porcelain: true);
  static const night = StudioPalette._(true);

  static const transitionCurve = Curves.easeInOut;
  static Duration transitionDuration(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true
      ? Duration.zero
      : const Duration(milliseconds: 280);

  @override
  StudioPalette copyWith() => this;

  @override
  StudioPalette lerp(StudioPalette? other, double t) {
    if (other == null || identical(this, other) || t <= 0) return this;
    if (t >= 1) return other;
    return _TransitionPalette(this, other, t);
  }

  Color get canvas => porcelain ? const Color(0xfffbf9f6) : paper;
  Color get reserve => porcelain ? const Color(0xff625968) : amber;
  Color get reserveDot => const Color(0xffb49970);
  Color get separator => const Color(0xfff0edea);
  Color get paper => dark ? const Color(0xff181818) : Colors.white;
  Color get ink => porcelain
      ? const Color(0xff211d20)
      : dark
      ? const Color(0xfffaf9f7)
      : const Color(0xff141414);
  Color get muted => porcelain
      ? const Color(0xff686165)
      : dark
      ? const Color(0xffbebeba)
      : const Color(0xff636360);
  Color get line => porcelain
      ? const Color(0xffe4dfdc)
      : dark
      ? const Color(0xff41413f)
      : const Color(0xffdededc);
  Color get veil => porcelain
      ? const Color(0xfff3efeb)
      : dark
      ? const Color(0xff252524)
      : const Color(0xfff5f5f3);
  Color get action => porcelain
      ? const Color(0xff251f23)
      : dark
      ? const Color(0xfff6f5f3)
      : const Color(0xff191919);
  Color get accent => porcelain
      ? const Color(0xff892341)
      : dark
      ? const Color(0xffff9893)
      : const Color(0xffb00000);
  Color get highlight => porcelain
      ? veil
      : dark
      ? const Color(0xff411f20)
      : const Color(0xfffff0ee);
  Color get amber => dark ? const Color(0xffefc377) : const Color(0xff8a5700);
  Color get success => dark ? const Color(0xff83dcb6) : const Color(0xff176846);

  BoxDecoration get card => BoxDecoration(
    color: paper,
    borderRadius: BorderRadius.circular(Tokens.radiusLg),
    border: Border.all(color: line),
  );

  static final lightTheme = wine._buildTheme();
  static final darkTheme = night._buildTheme();
  static ThemeData resolve(BuildContext context) {
    final inherited = Theme.of(context);
    if (inherited.extension<StudioPalette>() != null) return inherited;
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    return dark ? darkTheme : lightTheme;
  }

  ThemeData _buildTheme() {
    final scheme = ColorScheme.fromSeed(
      brightness: dark ? Brightness.dark : Brightness.light,
      seedColor: action,
      primary: action,
      onPrimary: paper,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: muted,
      outline: muted,
      outlineVariant: line,
      error: accent,
      surfaceContainerHigh: veil,
      surfaceContainer: veil,
      surfaceTint: Colors.transparent,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Tokens.radiusMd),
    );
    const height = Size(0, Tokens.controlHeight);
    final text = AppText.button.copyWith(letterSpacing: 0, height: 1.35);
    const padding = EdgeInsets.symmetric(horizontal: 14, vertical: 8);
    return ThemeData(
      colorScheme: scheme,
      extensions: [this],
      fontFamily: kBrandFontFamily,
      scaffoldBackgroundColor: canvas,
      visualDensity: VisualDensity.standard,
      dividerColor: line,
      iconTheme: IconThemeData(color: ink),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: paper,
        surfaceTintColor: Colors.transparent,
        shape: shape.copyWith(side: BorderSide(color: line)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: action,
          foregroundColor: paper,
          minimumSize: height,
          shape: shape,
          textStyle: text,
          padding: padding,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          minimumSize: height,
          side: BorderSide(color: line),
          shape: shape,
          textStyle: text,
          padding: padding,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: paper,
        titleTextStyle: AppText.h2.copyWith(color: ink, letterSpacing: -.5),
        contentTextStyle: AppText.small.copyWith(color: muted),
      ),
      inputDecorationTheme: InputDecorationTheme(
        errorStyle: AppText.caption.copyWith(color: accent),
        filled: true,
        fillColor: veil,
        hintStyle: AppText.body.copyWith(color: muted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Tokens.radiusMd),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Tokens.radiusMd),
          borderSide: BorderSide(color: ink),
        ),
      ),
    );
  }
}

// Store the intermediate colors, not references to earlier transitions.
// This also keeps rapid reversals smooth without accumulating tweens.
class _TransitionPalette extends StudioPalette {
  _TransitionPalette(StudioPalette a, StudioPalette b, double t)
    : canvas = Color.lerp(a.canvas, b.canvas, t)!,
      reserve = Color.lerp(a.reserve, b.reserve, t)!,
      paper = Color.lerp(a.paper, b.paper, t)!,
      ink = Color.lerp(a.ink, b.ink, t)!,
      muted = Color.lerp(a.muted, b.muted, t)!,
      line = Color.lerp(a.line, b.line, t)!,
      veil = Color.lerp(a.veil, b.veil, t)!,
      action = Color.lerp(a.action, b.action, t)!,
      accent = Color.lerp(a.accent, b.accent, t)!,
      highlight = Color.lerp(a.highlight, b.highlight, t)!,
      amber = Color.lerp(a.amber, b.amber, t)!,
      success = Color.lerp(a.success, b.success, t)!,
      super._(
        t < .5 ? a.dark : b.dark,
        porcelain: t < .5 ? a.porcelain : b.porcelain,
      );

  @override
  final Color canvas,
      reserve,
      paper,
      ink,
      muted,
      line,
      veil,
      action,
      accent,
      highlight,
      amber,
      success;
}

extension StudioContext on BuildContext {
  StudioPalette get studio {
    final theme = Theme.of(this);
    return theme.extension<StudioPalette>() ??
        (theme.brightness == Brightness.dark
            ? StudioPalette.night
            : StudioPalette.light);
  }
}
