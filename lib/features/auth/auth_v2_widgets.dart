import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../legal/legal_documents.dart';
import 'auth_split_layout.dart';

/// Frame for every auth screen in the v2 style: on wide screens the brand
/// panel on the left and the form on the right ([AuthSplitLayout]); on
/// narrow screens the same canvas with the form stretched to the width.
class AuthPageFrame extends StatelessWidget {
  const AuthPageFrame({
    super.key,
    required this.child,
    this.topBar,
    this.maxWidth = Tokens.formMaxWidth,
  });

  final Widget child;
  final Widget? topBar;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= kAuthDesktopBreakpoint;
    if (wide) {
      return AuthSplitLayout(topBar: topBar, child: child);
    }
    return ColoredBox(
      color: context.studio.canvas,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (topBar != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: topBar,
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: child,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keep sign-in, registration and verification fields in the same palette.
InputDecoration authFieldDecoration(
  BuildContext context, {
  required String label,
  String? errorText,
  String? hintText,
  Widget? suffixIcon,
}) {
  final palette = context.studio;
  InputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: color, width: width),
  );
  return InputDecoration(
    labelText: label,
    filled: true,
    fillColor: palette.paper,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: border(palette.line),
    enabledBorder: border(palette.line),
    focusedBorder: border(palette.ink, 1.5),
    errorBorder: border(palette.accent),
    focusedErrorBorder: border(palette.accent, 1.5),
    labelStyle: AppText.small.copyWith(color: palette.muted),
    floatingLabelStyle: AppText.caption.copyWith(color: palette.ink),
    hintText: hintText,
    errorText: errorText,
    errorMaxLines: 6,
    suffixIcon: suffixIcon,
  );
}

/// Quiet message strip above a form: an error or a confirmation.
class AuthMessageBanner extends StatelessWidget {
  const AuthMessageBanner({
    super.key,
    required this.message,
    this.isError = true,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isError ? context.studio.highlight : context.studio.veil,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        style: AppText.small.copyWith(
          color: isError ? context.studio.accent : context.studio.ink,
        ),
      ),
    );
  }
}

/// «Назад» link for the top bar of auth pages.
class AuthBackLink extends StatelessWidget {
  const AuthBackLink({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(Icons.arrow_back_rounded, size: 18),
      label: Text(label),
      style: TextButton.styleFrom(
        foregroundColor: context.studio.muted,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 36),
        textStyle: AppText.smallStrong.copyWith(color: context.studio.ink),
      ),
    );
  }
}

/// Checkbox row «Я принимаю документы…» with the legal links underneath.
class AuthConsentRow extends StatelessWidget {
  const AuthConsentRow({
    super.key,
    required this.accepted,
    required this.onChanged,
    this.errorText,
    this.enabled = true,
  });

  final bool accepted;
  final ValueChanged<bool> onChanged;
  final String? errorText;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final links = <(String, LegalDocumentKind)>[
      (ru ? 'Конфиденциальность' : 'Privacy', LegalDocumentKind.privacy),
      (ru ? 'Условия' : 'Terms', LegalDocumentKind.terms),
      (
        ru ? 'Безопасность детей' : 'Child safety',
        LegalDocumentKind.childSafety,
      ),
      ('Cookies', LegalDocumentKind.cookies),
      (
        ru ? 'Обработка данных' : 'Data processing',
        LegalDocumentKind.processingNotice,
      ),
      (ru ? 'Реквизиты' : 'Legal details', LegalDocumentKind.requisites),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(Tokens.radiusSm),
          onTap: enabled ? () => onChanged(!accepted) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: Checkbox(
                    value: accepted,
                    onChanged: enabled
                        ? (value) => onChanged(value ?? false)
                        : null,
                    activeColor: context.studio.ink,
                    checkColor: context.studio.paper,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(
                      color: errorText != null
                          ? context.studio.accent
                          : context.studio.muted,
                      width: 1.5,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      ru
                          ? 'Я принимаю документы и согласие на обработку данных'
                          : 'I accept the documents and the data processing consent',
                      style: AppText.small.copyWith(color: context.studio.ink),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Keep document links legible as the text size or form width changes.
        Padding(
          padding: const EdgeInsets.only(left: 34, top: 2),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final widthPerLink =
                  MediaQuery.textScalerOf(context).scale(12) * 11.5;
              final columns = ((constraints.maxWidth + 8) / (widthPerLink + 8))
                  .floor()
                  .clamp(1, 3);
              final width =
                  (constraints.maxWidth - 8 * (columns - 1)) / columns;
              return Wrap(
                spacing: 8,
                runSpacing: 0,
                children: [
                  for (final link in links)
                    SizedBox(
                      width: width,
                      child: _LegalLinkV2(
                        label: link.$1,
                        route: legalDocumentByKind(link.$2).route,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsets.only(left: 34, top: 4),
            child: Text(
              errorText!,
              style: AppText.caption.copyWith(color: context.studio.accent),
            ),
          ),
      ],
    );
  }
}

class _LegalLinkV2 extends StatelessWidget {
  const _LegalLinkV2({required this.label, required this.route});

  final String label;
  final String route;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: () => context.push(route),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: Text(
          label,
          style: AppText.caption.copyWith(
            color: context.studio.muted,
            decoration: TextDecoration.underline,
            decorationColor: context.studio.muted,
          ),
        ),
      ),
    );
  }
}

/// Two-choice row of bordered options (e.g. «Модель / участник» vs
/// «Заказчик»); the selected one gets an ink border.
class AuthChoiceRow<T> extends StatelessWidget {
  const AuthChoiceRow({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<(T, String, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      for (final (id, title, caption) in options)
        Semantics(
          selected: id == value,
          button: true,
          child: _ChoiceTile(
            title: title,
            subtitle: caption,
            selected: id == value,
            onTap: () => onChanged(id),
          ),
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final minWidth = MediaQuery.textScalerOf(context).scale(14) * 10 + 26;
        if (constraints.maxWidth < (minWidth + 10) * tiles.length - 10) {
          return Column(
            spacing: 10,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: tiles,
          );
        }
        return IntrinsicHeight(
          child: Row(
            spacing: 10,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final tile in tiles) Expanded(child: tile)],
          ),
        );
      },
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(Tokens.radiusMd),
        onTap: onTap,
        child: AnimatedContainer(
          duration: Tokens.fast,
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            color: selected ? context.studio.veil : context.studio.paper,
            borderRadius: BorderRadius.circular(Tokens.radiusMd),
            border: Border.all(
              color: selected ? context.studio.accent : context.studio.line,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppText.smallStrong.copyWith(
                  color: selected ? context.studio.accent : context.studio.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AppText.caption.copyWith(color: context.studio.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
