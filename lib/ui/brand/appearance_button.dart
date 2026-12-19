import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/appearance_provider.dart';
import '../../gen_l10n/app_localizations.dart';
import 'studio_theme.dart';

/// The glyph shows the action, not the current theme.
class AppearanceButton extends ConsumerWidget {
  const AppearanceButton({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = AppLocalizations.of(context)!;
    final mode = ref.watch(appearanceProvider);
    final dark =
        mode == ThemeMode.dark ||
        (mode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    final ink = color ?? context.studio.ink;
    return IconButton(
      tooltip: dark ? t.switchToLightTheme : t.switchToDarkTheme,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        foregroundColor: ink,
      ),
      onPressed: () async {
        final messenger = ScaffoldMessenger.of(context);
        final saved = await ref
            .read(appearanceProvider.notifier)
            .select(dark ? ThemeMode.light : ThemeMode.dark);
        if (!saved && messenger.mounted) {
          messenger.showSnackBar(SnackBar(content: Text(t.themeSaveFailed)));
        }
      },
      icon: TweenAnimationBuilder<double>(
        tween: Tween(end: dark ? 1 : 0),
        duration: StudioPalette.transitionDuration(context),
        curve: StudioPalette.transitionCurve,
        builder: (_, progress, _) => CustomPaint(
          size: const Size.square(24),
          painter: _SunMoonPainter(progress, ink),
        ),
      ),
    );
  }
}

class _SunMoonPainter extends CustomPainter {
  const _SunMoonPainter(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress;
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.translate(size.width / 2, size.height / 2);
    final radius = 8.6 - 4.4 * t;
    // Slide the cut-out away as the crescent becomes the sun's disc.
    final disc = Path()
      ..addOval(Rect.fromCircle(center: Offset.zero, radius: radius));
    final shade = Path()
      ..addOval(
        Rect.fromCircle(
          center: const Offset(4.6, -4.4) * (1 + t),
          radius: 7.6 - 3.6 * t,
        ),
      );
    canvas.drawPath(Path.combine(PathOperation.difference, disc, shade), pen);
    final rays = ((t - .55) / .45).clamp(0.0, 1.0);
    if (rays == 0) return;
    canvas.rotate((rays - 1) * math.pi / 8);
    pen.strokeWidth *= rays;
    for (var i = 0; i < 8; i++) {
      canvas.drawLine(const Offset(0, -7.6), Offset(0, -7.6 - 2.4 * rays), pen);
      canvas.rotate(math.pi / 4);
    }
  }

  @override
  bool shouldRepaint(_SunMoonPainter oldDelegate) =>
      progress != oldDelegate.progress || color != oldDelegate.color;
}
