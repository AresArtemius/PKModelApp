import 'package:flutter/material.dart';

import '../../core/pop_or.dart';

import 'appearance_button.dart';
import 'design_tokens.dart';
import 'studio_theme.dart';

/// Studio service pages use cards. Unmigrated editors retain the flat layout.
class SettingsPageV2 extends StatelessWidget {
  const SettingsPageV2({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.backLabel,
    this.onBack,
    this.actions = const [],
    this.maxWidth = double.infinity,
    this.controller,
  });

  final String title;
  final String? subtitle;
  final String? backLabel;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final List<Widget> children;
  final double maxWidth;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 960;
    final gutter = wide ? 32.0 : 16.0;

    final studio = Theme.of(context).extension<StudioPalette>() != null;
    final c = context.studio;
    return Scaffold(
      backgroundColor: studio ? c.canvas : Tokens.bg,
      body: SafeArea(
        child: ListView(
          controller: controller,
          keyboardDismissBehavior: studio
              ? ScrollViewKeyboardDismissBehavior.onDrag
              : null,
          padding: EdgeInsets.fromLTRB(
            gutter,
            onBack == null ? 28 : 16,
            gutter,
            studio ? 104 : 48,
          ),
          children: [
            Align(
              alignment: studio ? Alignment.topCenter : Alignment.topLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: studio && maxWidth > 820 ? 820 : maxWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (onBack != null)
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Transform.translate(
                                offset: const Offset(-8, 0),
                                child: TextButton.icon(
                                  onPressed: () => popOr(context, onBack),
                                  icon: const Icon(
                                    Icons.arrow_back_rounded,
                                    size: 18,
                                  ),
                                  label: Text(backLabel ?? ''),
                                  style: TextButton.styleFrom(
                                    foregroundColor: studio
                                        ? c.muted
                                        : Tokens.textSecondary,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    minimumSize: Size(0, studio ? 48 : 36),
                                    textStyle: AppText.smallStrong,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (studio && width < 900) const AppearanceButton(),
                        ],
                      ),
                    if (onBack != null) const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: AppText.h1.copyWith(
                                  fontSize: wide
                                      ? 32
                                      : (studio && width < 360 ? 23 : 28),
                                  color: studio ? c.ink : null,
                                ),
                              ),
                              if (subtitle != null && subtitle!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  subtitle!,
                                  style: AppText.caption.copyWith(
                                    fontSize: 13,
                                    color: studio ? c.muted : null,
                                    height: studio ? 1.45 : null,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (actions.isNotEmpty) ...[
                          const SizedBox(width: 16),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 0; i < actions.length; i++) ...[
                                if (i > 0) const SizedBox(width: 8),
                                actions[i],
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: studio ? 22 : 8),
                    ...children,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.child,
    this.highlighted = false,
  });
  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Container(
      padding: EdgeInsets.all(
        MediaQuery.sizeOf(context).width >= 600 ? 22 : 16,
      ),
      decoration: BoxDecoration(
        color: highlighted
            ? Color.alphaBlend(
                c.accent.withValues(alpha: c.dark ? .14 : .075),
                c.canvas,
              )
            : c.dark
            ? c.veil
            : c.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: highlighted ? c.accent.withValues(alpha: .16) : c.line,
        ),
      ),
      child: child,
    );
  }
}

/// A quiet heading above a card, or a tinted lead card with its own heading.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.child,
    this.hint,
    this.trailing,
    this.highlighted = false,
  });

  final String title;
  final String? hint;
  final bool highlighted;
  final Widget? trailing;
  final Widget child;

  /// Width of the title column on wide screens; the content takes the rest.
  static const double titleColumnWidth = 300;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 960;
    if (Theme.of(context).extension<StudioPalette>() != null) {
      final c = context.studio;
      final heading = Row(
        children: [
          Expanded(
            child: Text(
              highlighted ? title : title.toUpperCase(),
              style: highlighted
                  ? AppText.h2.copyWith(color: c.ink, fontSize: 20)
                  : AppText.label.copyWith(color: c.muted, letterSpacing: 1.05),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!highlighted && title.isNotEmpty) ...[
              heading,
              const SizedBox(height: 10),
            ],
            SettingsCard(
              highlighted: highlighted,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (highlighted && title.isNotEmpty) ...[
                    heading,
                    const SizedBox(height: 8),
                  ],
                  if (hint != null && hint!.isNotEmpty) ...[
                    Text(
                      hint!,
                      style: AppText.small.copyWith(
                        color: c.muted,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  child,
                ],
              ),
            ),
          ],
        ),
      );
    }
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          wide ? title : title.toUpperCase(),
          style: wide
              ? AppText.smallStrong.copyWith(fontSize: 15, color: Tokens.text)
              : AppText.label.copyWith(color: Tokens.textTertiary),
        ),
        if (hint != null && hint!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            hint!,
            style: AppText.small.copyWith(
              color: Tokens.textSecondary,
              height: 1.45,
            ),
          ),
        ],
      ],
    );

    if (wide) {
      // Settings pattern: the section name and its hint in a column on the
      // left, the controls on the right — the page uses the whole width.
      return Container(
        padding: const EdgeInsets.only(top: 28, bottom: 28),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Tokens.border)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: titleColumnWidth,
              child: Padding(
                padding: const EdgeInsets.only(right: 32, top: 2),
                child: heading,
              ),
            ),
            Expanded(child: child),
            if (trailing != null) ...[const SizedBox(width: 16), trailing!],
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.only(top: 24, bottom: 24),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Tokens.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: heading),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

/// Label on the left, value on the right — a line of a facts table.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.label,
    this.value,
    this.child,
    this.trailing,
    this.labelWidth = 180,
    this.selectable = true,
  });

  final String label;
  final String? value;
  final Widget? child;
  final Widget? trailing;
  final double labelWidth;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 560;
    final valueWidget =
        child ??
        (selectable
            ? SelectableText(
                value ?? '',
                style: AppText.small.copyWith(
                  fontSize: 15,
                  color: context.studio.ink,
                ),
              )
            : Text(
                value ?? '',
                style: AppText.small.copyWith(
                  fontSize: 15,
                  color: context.studio.ink,
                ),
              ));
    final labelWidget = Text(
      label,
      style: AppText.small.copyWith(color: context.studio.muted),
    );

    if (narrow) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [labelWidget, const SizedBox(height: 2), valueWidget],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: labelWidth, child: labelWidget),
          Expanded(child: valueWidget),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}

/// List row with an icon circle, title, subtitle and an optional trailing
/// control — devices, sessions, tickets, FAQ entries.
class SettingsListRow extends StatelessWidget {
  const SettingsListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.onTap,
    this.active = false,
    this.last = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool active;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final studio = Theme.of(context).extension<StudioPalette>() != null;
    final below =
        studio &&
        trailing is ButtonStyleButton &&
        (MediaQuery.sizeOf(context).width < 540 ||
            MediaQuery.textScalerOf(context).scale(14) > 20);
    final lead =
        leading ??
        (icon == null
            ? null
            : Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: studio
                      ? context.studio.accent.withValues(
                          alpha: active ? .16 : .08,
                        )
                      : active
                      ? Tokens.ink
                      : Tokens.surfaceAlt,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: studio
                      ? context.studio.accent
                      : active
                      ? Colors.white
                      : Tokens.textSecondary,
                ),
              ));
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(bottom: BorderSide(color: context.studio.line)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (lead != null) ...[lead, const SizedBox(width: 14)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: studio ? null : 2,
                          overflow: studio
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: AppText.small.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: context.studio.ink,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: studio ? null : 3,
                            overflow: studio
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: context.studio.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!below && trailing != null) ...[
                    const SizedBox(width: 12),
                    trailing!,
                  ],
                  if (trailing == null && onTap != null)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: context.studio.muted,
                    ),
                ],
              ),
              if (below) ...[const SizedBox(height: 10), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Quiet note or an error/success strip inside a section.
class SettingsNote extends StatelessWidget {
  const SettingsNote({
    super.key,
    required this.text,
    this.tone = SettingsNoteTone.quiet,
  });

  final String text;
  final SettingsNoteTone tone;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).extension<StudioPalette>();
    if (tone == SettingsNoteTone.quiet) {
      return Text(
        text,
        style: AppText.small.copyWith(
          color: c?.muted ?? Tokens.textSecondary,
          height: 1.45,
        ),
      );
    }
    final (bg, fg) = switch (tone) {
      SettingsNoteTone.danger => (
        c?.accent.withValues(alpha: .10) ?? Tokens.accentSoft,
        c?.accent ?? Tokens.danger,
      ),
      SettingsNoteTone.success => (
        c?.success.withValues(alpha: .10) ?? const Color(0xFFE8F4EC),
        c?.success ?? Tokens.success,
      ),
      SettingsNoteTone.info => (
        c?.veil ?? Tokens.surfaceAlt,
        c?.ink ?? Tokens.text,
      ),
      SettingsNoteTone.quiet => (
        Colors.transparent,
        c?.muted ?? Tokens.textSecondary,
      ),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: AppText.small.copyWith(color: fg, height: 1.4)),
    );
  }
}

class SettingsLoadError extends StatelessWidget {
  const SettingsLoadError({
    super.key,
    required this.text,
    required this.onRetry,
  });
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsNote(text: text, tone: SettingsNoteTone.danger),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(ru ? 'Повторить' : 'Retry'),
        ),
      ],
    );
  }
}

enum SettingsNoteTone { quiet, info, success, danger }

/// Small status dot + text («Включено», «Не настроено»).
class SettingsStatus extends StatelessWidget {
  const SettingsStatus({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text,
            style: AppText.small.copyWith(color: context.studio.ink),
          ),
        ),
      ],
    );
  }
}
