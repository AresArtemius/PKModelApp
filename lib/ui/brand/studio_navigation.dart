import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design_tokens.dart';
import 'studio_theme.dart';

class StudioDestination {
  const StudioDestination({
    required this.icon,
    required this.label,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final int badge;
  final VoidCallback onTap;
}

/// Phone and compact tablet navigation. The shell still owns routes and counts.
class StudioNavigation extends StatelessWidget {
  const StudioNavigation({super.key, required this.destinations});

  final List<StudioDestination> destinations;

  @override
  Widget build(BuildContext context) {
    final theme = StudioPalette.resolve(context);
    final colors = theme.extension<StudioPalette>()!;
    final face = colors.dark ? colors.veil : colors.paper;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        systemNavigationBarColor: colors.canvas,
        systemNavigationBarIconBrightness: colors.dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: ColoredBox(
        color: colors.canvas,
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(top: 6, bottom: 8),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final margin = constraints.maxWidth < 360 ? 4.0 : 10.0;
                  final width = constraints.maxWidth - 2 * margin - 14;
                  final count = destinations.length;
                  // Reserve a full touch target for every unselected tab,
                  // even with six destinations on a 320 pt screen.
                  final activeWidth = math.min(
                    width * 2.35 / (count + 1.35),
                    math.max(width / count, width - (count - 1) * 44.0),
                  );
                  return Container(
                    margin: EdgeInsets.symmetric(horizontal: margin),
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: face,
                      borderRadius: BorderRadius.circular(Tokens.radiusPill),
                      border: Border.all(color: colors.line),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: colors.dark ? .15 : .045,
                          ),
                          blurRadius: 13,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        for (final item in destinations)
                          if (item.selected)
                            SizedBox(
                              width: activeWidth,
                              child: _Tab(
                                item: item,
                                colors: colors,
                                face: face,
                              ),
                            )
                          else
                            Expanded(
                              child: _Tab(
                                item: item,
                                colors: colors,
                                face: face,
                              ),
                            ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.item, required this.colors, required this.face});

  final StudioDestination item;
  final StudioPalette colors;
  final Color face;

  @override
  Widget build(BuildContext context) {
    final active = item.selected;
    final badge = item.badge;
    final foreground = active ? colors.paper : colors.muted;
    final icon = Icon(item.icon, color: foreground, size: active ? 20 : 23);
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      value: badge > 0 ? '$badge' : null,
      onTap: item.onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        excludeFromSemantics: true,
        preferBelow: false,
        child: Material(
          color: active ? colors.accent : face,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: item.onTap,
            child: SizedBox(
              height: 50,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: active
                        ? _ActiveLabel(
                            label: item.label,
                            icon: icon,
                            color: foreground,
                          )
                        : Padding(
                            padding: EdgeInsets.only(right: badge > 0 ? 6 : 0),
                            child: Center(child: icon),
                          ),
                  ),
                  if (badge > 0)
                    Positioned(
                      top: active ? -6 : 1,
                      right: 0,
                      left: active ? null : 0,
                      child: Transform.translate(
                        offset: Offset(active ? 0 : 9, 0),
                        child: Center(
                          child: _Count(
                            count: badge,
                            fill: active ? colors.action : colors.accent,
                            color: colors.paper,
                            border: face,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActiveLabel extends StatelessWidget {
  const _ActiveLabel({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final Icon icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final scaled = MediaQuery.textScalerOf(context).scale(13);
        final compact = width < 103 || scaled > 15;
        final textOnly = compact && (label.contains(' ') || scaled > 15);
        final style = AppText.smallStrong.copyWith(
          fontSize: compact && !textOnly ? 11 : 13,
          height: 1.12,
          letterSpacing: -.3,
          color: color,
        );
        final text = Text(
          label,
          maxLines: textOnly ? 2 : 1,
          textAlign: TextAlign.center,
          style: style,
        );
        // Wrap at word boundaries before scaling the two-line label down.
        if (textOnly) {
          final painter = TextPainter(
            text: TextSpan(
              text: label,
              style: DefaultTextStyle.of(context).style.merge(style),
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout();
          final minWidth = painter.minIntrinsicWidth.ceilToDouble();
          painter.dispose();
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: math.max(width - 12, minWidth),
                  child: text,
                ),
              ),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: compact
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [icon, const SizedBox(height: 1), text],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [icon, const SizedBox(width: 6), text],
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({
    required this.count,
    required this.fill,
    required this.color,
    required this.border,
  });

  final int count;
  final Color fill;
  final Color color;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 19),
      height: 19,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: ShapeDecoration(
        color: fill,
        shape: StadiumBorder(side: BorderSide(color: border, width: 1.5)),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          count > 99 ? '99+' : '$count',
          textScaler: TextScaler.noScaling,
          style: AppText.label.copyWith(
            color: color,
            fontSize: 11,
            height: 1,
            letterSpacing: -.3,
          ),
        ),
      ),
    );
  }
}
