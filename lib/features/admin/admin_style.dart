import 'package:flutter/material.dart';

import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import 'admin_shell_v2.dart';

/// Web admin pages use the flat v2 look (see admin_shell_v2.dart); the
/// helpers below switch on this so every section changes at once.
const bool adminV2 = uiV2;

/// Width for a horizontally scrolling admin table: at least [minWidth],
/// and the whole available width when the page is wider (web v2 tables
/// span the page instead of leaving a gap on the right).
double adminTableWidth(BoxConstraints constraints, {required double minWidth}) {
  final available = constraints.maxWidth;
  if (!available.isFinite) return minWidth;
  return available > minWidth ? available : minWidth;
}

TextStyle adminCommandStyle({
  double size = 16,
  double letterSpacing = 1.8,
  FontWeight weight = FontWeight.w700,
  Color color = kTextDark,
  double? height,
}) {
  if (adminV2) {
    // Same sizes, but no tracking and a calmer weight; capitals in the
    // source strings stay capitals (small labels), the shell lowercases
    // the page titles.
    return AppText.body.copyWith(
      fontSize: size,
      fontWeight: weight.value >= FontWeight.w800.value
          ? FontWeight.w600
          : weight.value >= FontWeight.w700.value
          ? FontWeight.w600
          : weight,
      color: color == kTextDark
          ? Tokens.text
          : color == kTextMuted
          ? Tokens.textSecondary
          : color,
      letterSpacing: letterSpacing > 0.6 ? 0.2 : 0,
      height: height ?? 1.3,
    );
  }
  return BrandTheme.pillText.copyWith(
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: letterSpacing,
    height: height,
  );
}

TextStyle adminBodyStyle({
  double size = 14,
  FontWeight weight = FontWeight.w600,
  Color color = kTextMuted,
  double height = 1.25,
}) {
  if (adminV2) {
    return AppText.body.copyWith(
      fontSize: size,
      fontWeight: weight.value >= FontWeight.w700.value
          ? FontWeight.w600
          : weight.value >= FontWeight.w600.value
          ? FontWeight.w500
          : weight,
      color: color == kTextDark
          ? Tokens.text
          : color == kTextMuted
          ? Tokens.textSecondary
          : color,
      letterSpacing: 0,
      height: height < 1.3 ? 1.35 : height,
    );
  }
  return BrandTheme.pillText.copyWith(
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: 0,
    height: height,
  );
}

/// Card surface: the glossy catalog card on native, a hairline box on web.
BoxDecoration adminCardDecoration() {
  if (adminV2) {
    return BoxDecoration(
      color: Tokens.surface,
      borderRadius: BorderRadius.circular(Tokens.radiusMd),
      border: Border.all(color: Tokens.border),
    );
  }
  return catalogCardDecoration();
}

/// Search / pill surface: flat on web.
BoxDecoration adminSearchDecoration({
  Color? borderColor,
  double borderWidth = 1,
  double? radius,
}) {
  if (adminV2) {
    final accent = borderColor != null && borderColor != kBorderColor;
    return BoxDecoration(
      color: accent ? Tokens.surfaceAlt : Tokens.surface,
      borderRadius: BorderRadius.circular(Tokens.radiusMd),
      border: Border.all(color: Tokens.border),
    );
  }
  return catalogSearchDecoration(
    borderColor: borderColor,
    borderWidth: borderWidth,
    radius: radius,
  );
}

/// Dialog surface: flat white on web.
BoxDecoration adminDialogDecoration() {
  if (adminV2) {
    return BoxDecoration(
      color: Tokens.surface,
      borderRadius: BorderRadius.circular(Tokens.radiusLg),
      boxShadow: Tokens.popoverShadow,
    );
  }
  return catalogDialogDecoration();
}

class AdminMessageCard extends StatelessWidget {
  const AdminMessageCard({
    super.key,
    required this.text,
    this.isError = false,
    this.maxWidth,
  });

  final String text;
  final bool isError;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    if (adminV2) {
      return Align(
        alignment: Alignment.topLeft,
        child: AdminEmptyV2(text: text, error: isError),
      );
    }
    return Center(
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(maxWidth: maxWidth ?? 460),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: catalogCardDecoration().copyWith(
          border: Border.all(
            color: isError ? BrandTheme.redTop : kBorderColor,
            width: isError ? 1.2 : 1,
          ),
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: adminCommandStyle(
            size: 13,
            color: isError ? BrandTheme.redTop : kTextMuted,
            letterSpacing: 0.8,
            height: 1.25,
          ),
        ),
      ),
    );
  }
}

Future<bool> showAdminConfirmDialog({
  required BuildContext context,
  required String title,
  required String message,
  String? cancelLabel,
  String? confirmLabel,
  bool destructive = false,
}) async {
  final ru = Localizations.localeOf(context).languageCode == 'ru';
  final cancelText = cancelLabel ?? (ru ? 'Отмена' : 'Cancel');
  final confirmText = confirmLabel ?? (ru ? 'Да' : 'Yes');
  if (adminV2) {
    final c = context.studio;
    final flat = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        backgroundColor: c.paper,
        title: Text(
          adminSentenceCase(title),
          style: AppText.h2.copyWith(color: c.ink),
        ),
        content: SizedBox(
          width: 420,
          child: Text(message, style: AppText.body.copyWith(color: c.ink)),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: c.ink),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(adminSentenceCase(cancelText)),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: c.accent,
                    foregroundColor: c.paper,
                  )
                : null,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(adminSentenceCase(confirmText)),
          ),
        ],
      ),
    );
    return flat ?? false;
  }
  final result = await showDialog<bool>(
    context: context,
    barrierColor: kTextDark.withValues(alpha: 0.34),
    builder: (dialogContext) => Dialog(
      elevation: 0,
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: DecoratedBox(
          decoration: catalogCardDecoration().copyWith(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.86)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: adminCommandStyle(
                    size: 16,
                    letterSpacing: 1.0,
                    weight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  style: adminBodyStyle(
                    size: 13,
                    color: kTextDark,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _AdminDialogButton(
                      label: cancelText,
                      onTap: () => Navigator.of(dialogContext).pop(false),
                    ),
                    const SizedBox(width: 10),
                    _AdminDialogButton(
                      label: confirmText,
                      dark: true,
                      destructive: destructive,
                      onTap: () => Navigator.of(dialogContext).pop(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return result ?? false;
}

class _AdminDialogButton extends StatelessWidget {
  const _AdminDialogButton({
    required this.label,
    required this.onTap,
    this.dark = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool dark;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final gradient = destructive
        ? BrandTheme.redPillGradient
        : dark
        ? BrandTheme.darkPillGradient
        : BrandTheme.lightPillGradient;
    final color = dark || destructive ? Colors.white : kTextDark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(999),
            border: dark || destructive
                ? null
                : Border.all(color: kBorderColor),
            boxShadow: BrandTheme.basePillShadow(isDark: dark || destructive),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              label,
              style: adminCommandStyle(
                size: 11,
                letterSpacing: 0.4,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AdminMenuOption<T> {
  const AdminMenuOption({
    required this.value,
    required this.label,
    this.icon,
    this.destructive = false,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool destructive;
  final bool enabled;
}

class AdminLoadMoreFooter extends StatelessWidget {
  const AdminLoadMoreFooter({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (adminV2) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: OutlinedButton(
            onPressed: onPressed,
            child: Text(adminSentenceCase(label)),
          ),
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onPressed,
            child: Ink(
              decoration: pillDecoration(isDark: true, radius: 999),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
                child: Text(
                  label,
                  style: adminCommandStyle(
                    size: 11,
                    letterSpacing: 0.5,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AdminMobileToolbar extends StatelessWidget {
  const AdminMobileToolbar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onSearchChanged,
    required this.filters,
    this.compactBreakpoint = 820,
  });

  final TextEditingController controller;
  final String hintText;
  final VoidCallback onSearchChanged;
  final List<Widget> filters;
  final double compactBreakpoint;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < compactBreakpoint;
        final search = _AdminSearchField(
          controller: controller,
          hintText: hintText,
          clearTooltip: ru ? 'Очистить' : 'Clear',
          onSearchChanged: onSearchChanged,
        );

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              search,
              if (filters.isNotEmpty) ...[
                const SizedBox(height: 10),
                if (adminV2)
                  Wrap(spacing: 8, runSpacing: 6, children: filters)
                else
                  _AdminMobileFilterGrid(filters: filters),
              ],
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: search),
            if (filters.isNotEmpty) ...[
              const SizedBox(width: 12),
              Flexible(
                child: Wrap(spacing: 8, runSpacing: 8, children: filters),
              ),
            ],
          ],
        );
      },
    );
  }
}

class AdminMobileCard extends StatelessWidget {
  const AdminMobileCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.meta,
    this.leading,
    this.badge,
    this.action,
    this.onOpen,
  });

  final String title;
  final String subtitle;
  final String meta;
  final Widget? leading;
  final Widget? badge;
  final Widget? action;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final content = DecoratedBox(
      decoration: adminV2
          ? BoxDecoration(
              color: Tokens.surface,
              borderRadius: BorderRadius.circular(Tokens.radiusMd),
              border: Border.all(color: Tokens.border),
            )
          : BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: kBorderColor),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 10)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          title.trim().isEmpty ? '—' : title.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: adminCommandStyle(
                            size: 14,
                            letterSpacing: 0.1,
                            weight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Align(
                            alignment: Alignment.topRight,
                            child: badge!,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (subtitle.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: adminBodyStyle(size: 11),
                    ),
                  ],
                  if (meta.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      meta,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: adminBodyStyle(size: 12, color: kTextDark),
                    ),
                  ],
                ],
              ),
            ),
            if (action != null) ...[
              const SizedBox(width: 4),
              SizedBox(width: 40, height: 40, child: action!),
            ],
          ],
        ),
      ),
    );

    if (onOpen == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onOpen,
        child: content,
      ),
    );
  }
}

class _AdminSearchField extends StatelessWidget {
  const _AdminSearchField({
    required this.controller,
    required this.hintText,
    required this.clearTooltip,
    required this.onSearchChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final String clearTooltip;
  final VoidCallback onSearchChanged;

  @override
  Widget build(BuildContext context) {
    if (adminV2) {
      return StudioSearchField(
        controller: controller,
        hint: hintText,
        clearTooltip: clearTooltip,
        onChanged: (_) => onSearchChanged(),
      );
    }
    return TextField(
      textCapitalization: TextCapitalization.sentences,
      controller: controller,
      onChanged: (_) => onSearchChanged(),
      style: adminBodyStyle(color: kTextDark),
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: controller.text.trim().isEmpty
            ? null
            : IconButton(
                onPressed: () {
                  controller.clear();
                  onSearchChanged();
                },
                icon: const Icon(Icons.close_rounded),
                tooltip: clearTooltip,
              ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: kBorderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: kBorderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: kTextDark, width: 1.2),
        ),
      ),
    );
  }
}

class _AdminMobileFilterGrid extends StatelessWidget {
  const _AdminMobileFilterGrid({required this.filters});

  final List<Widget> filters;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < filters.length; i += 2) {
      final hasPair = i + 1 < filters.length;
      rows.add(
        Row(
          children: [
            Expanded(child: filters[i]),
            if (hasPair) ...[
              const SizedBox(width: 8),
              Expanded(child: filters[i + 1]),
            ],
          ],
        ),
      );
      if (i + 2 < filters.length) {
        rows.add(const SizedBox(height: 8));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class AdminPopupMenuButton<T> extends StatelessWidget {
  const AdminPopupMenuButton({
    super.key,
    required this.tooltip,
    required this.options,
    required this.child,
    this.onSelected,
  });

  final String tooltip;
  final List<AdminMenuOption<T>> options;
  final Widget child;
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return PopupMenuButton<T>(
      tooltip: tooltip,
      onSelected: onSelected,
      color: c.paper,
      surfaceTintColor: Colors.transparent,
      elevation: adminV2 ? 6 : 16,
      shadowColor: adminV2 ? const Color(0x1F000000) : const Color(0x33000000),
      offset: const Offset(0, 8),
      constraints: const BoxConstraints(minWidth: 190, maxWidth: 300),
      menuPadding: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(adminV2 ? Tokens.radiusMd : 18),
        side: BorderSide(color: adminV2 ? c.line : kBorderColor),
      ),
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem<T>(
            value: option.value,
            enabled: option.enabled,
            height: 44,
            padding: EdgeInsets.zero,
            child: _AdminPopupMenuItem(option: option, colors: c),
          ),
      ],
      child: child,
    );
  }
}

class _AdminPopupMenuItem<T> extends StatelessWidget {
  const _AdminPopupMenuItem({required this.option, required this.colors});
  final StudioPalette colors;

  final AdminMenuOption<T> option;

  @override
  Widget build(BuildContext context) {
    final color = !option.enabled
        ? colors.muted
        : option.destructive
        ? colors.accent
        : colors.ink;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          if (option.icon != null) ...[
            Icon(option.icon, size: 17, color: color),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              option.label,
              style: AppText.smallStrong.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class AdminCompactSummary extends StatelessWidget {
  const AdminCompactSummary({
    super.key,
    required this.title,
    required this.items,
  });

  final String title;
  final List<(String, int)> items;

  @override
  Widget build(BuildContext context) {
    final first = items.isEmpty ? '' : '${items.first.$1}: ${items.first.$2}';
    return AdminPopupMenuButton<int>(
      tooltip: title,
      options: [
        for (var i = 0; i < items.length; i++)
          AdminMenuOption<int>(
            value: i,
            label: '${items[i].$1}: ${items[i].$2}',
            enabled: false,
            icon: i == 0 ? Icons.analytics_outlined : Icons.circle_outlined,
          ),
      ],
      child: _AdminCompactPill(
        icon: Icons.analytics_outlined,
        label: first.isEmpty ? title : '$title · $first',
        trailing: Icons.keyboard_arrow_down_rounded,
      ),
    );
  }
}

class AdminMenuFilter<T> extends StatelessWidget {
  const AdminMenuFilter({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.options,
    required this.onSelected,
  });

  final String label;
  final String valueLabel;
  final List<AdminMenuOption<T>> options;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    // PopupMenuButton treats null as cancellation, so the option itself is
    // the menu value at every width: "All" (null) must reach onSelected.
    final compact = adminV2 && MediaQuery.sizeOf(context).width < 700;
    return AdminPopupMenuButton<AdminMenuOption<T>>(
      tooltip: label,
      onSelected: (choice) => onSelected(choice.value),
      options: [
        for (final option in options)
          AdminMenuOption(
            value: option,
            label: option.label,
            enabled: option.enabled,
            icon: option.icon,
          ),
      ],
      child: _AdminCompactPill(
        icon: Icons.tune_rounded,
        compact: compact,
        label: compact ? valueLabel : '$label: $valueLabel',
        trailing: Icons.keyboard_arrow_down_rounded,
      ),
    );
  }
}

class _AdminCompactPill extends StatelessWidget {
  const _AdminCompactPill({
    required this.icon,
    this.compact = false,
    required this.label,
    required this.trailing,
  });

  final bool compact;
  final IconData icon;
  final String label;
  final IconData trailing;

  @override
  Widget build(BuildContext context) {
    if (adminV2) {
      final c = context.studio;
      return Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: c.dark ? c.veil : c.paper,
          borderRadius: BorderRadius.circular(compact ? 24 : Tokens.radiusMd),
          border: Border.all(color: c.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact) ...[
              Icon(icon, size: 16, color: c.muted),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                style: AppText.smallStrong.copyWith(color: c.ink),
              ),
            ),
            const SizedBox(width: 4),
            Icon(trailing, size: 18, color: c.muted),
          ],
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: kBorderColor),
        boxShadow: BrandTheme.basePillShadow(isDark: false),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: kTextDark),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: adminCommandStyle(size: 12, letterSpacing: 0.2),
              ),
            ),
            const SizedBox(width: 4),
            Icon(trailing, size: 18, color: kTextMuted),
          ],
        ),
      ),
    );
  }
}
