import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'studio_theme.dart';

/// The caller owns the query and its debounce, if any. Clearing must notify
/// onChanged too: TextEditingController.clear only fires controller listeners.
class StudioSearchField extends StatelessWidget {
  const StudioSearchField({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.clearTooltip,
    this.loading = false,
    this.trailing,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final String? clearTooltip;
  final bool loading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.studio;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: colors.line),
    );
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      enableSuggestions: false,
      style: AppText.body.copyWith(color: colors.ink, height: 1.35),
      cursorColor: colors.accent,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: Tokens.s12),
        fillColor: WidgetStateColor.resolveWith(
          (states) => colors.porcelain || states.contains(WidgetState.focused)
              ? colors.paper
              : colors.veil,
        ),
        enabledBorder: colors.porcelain
            ? border
            : const OutlineInputBorder(
                borderRadius: BorderRadius.all(
                  Radius.circular(Tokens.radiusMd),
                ),
                borderSide: BorderSide.none,
              ),
        focusedBorder: colors.porcelain
            ? border.copyWith(borderSide: BorderSide(color: colors.accent))
            : null,
        hintText: hint,
        hintStyle: AppText.body.copyWith(color: colors.muted),
        prefixIcon: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: loading
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  Icons.search_rounded,
                  size: 22,
                  color: colors.porcelain ? colors.accent : colors.muted,
                ),
        ),
        suffixIconConstraints: const BoxConstraints(minWidth: Tokens.s12),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (value.text.isNotEmpty)
                IconButton(
                  tooltip:
                      clearTooltip ??
                      MaterialLocalizations.of(context).clearButtonTooltip,
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () {
                    controller.clear();
                    onChanged?.call('');
                  },
                ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}

/// Scroll even when empty: on small screens the keyboard or large type can
/// leave less than a line of space for the result and retry button.
class StudioListMessage extends StatelessWidget {
  const StudioListMessage({
    super.key,
    required this.title,
    required this.hint,
    required this.actionLabel,
    required this.onAction,
    this.icon = Icons.search_off_rounded,
  });

  final String title;
  final String hint;
  final String actionLabel;
  final VoidCallback onAction;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 360),
              padding: const EdgeInsets.all(Tokens.s20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 32, color: context.studio.muted),
                  const SizedBox(height: Tokens.s16),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: AppText.h2.copyWith(color: context.studio.ink),
                    ),
                  ),
                  if (hint.isNotEmpty) ...[
                    const SizedBox(height: Tokens.s8),
                    Text(
                      hint,
                      textAlign: TextAlign.center,
                      style: AppText.small.copyWith(
                        color: context.studio.muted,
                      ),
                    ),
                  ],
                  const SizedBox(height: Tokens.s20),
                  FilledButton(
                    onPressed: onAction,
                    child: Text(actionLabel, textAlign: TextAlign.center),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
