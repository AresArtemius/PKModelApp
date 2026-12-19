import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import 'legal_documents.dart';

// Account tools live inside the app shell; the public reader is above it.
// Replace the reader before entering a tool to avoid pushing a second shell.
void _openAccountTool(
  BuildContext context,
  String route, {
  required bool fromReader,
}) {
  if (fromReader && context.canPop()) {
    context.pushReplacement(route);
  } else {
    context.push(route);
  }
}

/// The deletion guide is a public page, not an account action.
enum DocumentLink {
  privacy(LegalDocumentKind.privacy, Icons.shield_outlined),
  terms(LegalDocumentKind.terms, Icons.article_outlined),
  processing(LegalDocumentKind.processingNotice, Icons.fact_check_outlined),
  cookies(LegalDocumentKind.cookies, Icons.cookie_outlined),
  safety(LegalDocumentKind.childSafety, Icons.health_and_safety_outlined),
  requisites(LegalDocumentKind.requisites, Icons.business_outlined),
  deletion(null, Icons.person_remove_outlined);

  const DocumentLink(this.kind, this.icon);
  final LegalDocumentKind? kind;
  final IconData icon;

  LegalDocument? get document =>
      kind == null ? null : legalDocumentByKind(kind!);
  String get route => document?.route ?? Routes.accountDeletion;

  String label(bool ru) {
    if (this == cookies && ru) return 'Файлы cookie';
    return document?.title(ru) ??
        (ru ? 'Удаление аккаунта' : 'Account deletion');
  }
}

class DocumentLinks extends StatelessWidget {
  const DocumentLinks({
    super.key,
    required this.links,
    this.inReader = false,
    this.selected,
  });

  final Iterable<DocumentLink> links;
  final bool inReader;
  final String? selected;

  void _open(BuildContext context, String route) {
    if (!inReader) {
      context.push(route);
    } else if (context.canPop()) {
      // Replace only the reader, keeping the caller and its form state alive.
      context.pushReplacement(route);
    } else {
      context.go(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    return Material(
      color: c.dark ? c.veil : c.paper,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: c.line),
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (index, item) in links.indexed) ...[
            if (index > 0) Divider(height: 1, indent: 44, color: c.line),
            Semantics(
              selected: item.route == selected,
              child: TextButton(
                key: ValueKey('document:${item.route}'),
                onPressed: () => _open(context, item.route),
                style: TextButton.styleFrom(
                  shape: const RoundedRectangleBorder(),
                  minimumSize: const Size.fromHeight(54),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 12,
                  ),
                  backgroundColor: item.route == selected ? c.highlight : null,
                  foregroundColor: item.route == selected ? c.accent : c.ink,
                  textStyle: AppText.smallStrong.copyWith(height: 1.35),
                ),
                child: Row(
                  children: [
                    Icon(item.icon, size: 20, color: c.accent),
                    const SizedBox(width: 11),
                    Expanded(
                      child: DocumentTitle(
                        item.label(ru),
                        style: AppText.smallStrong.copyWith(
                          height: 1.35,
                          color: item.route == selected ? c.accent : c.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      item.route == selected
                          ? Icons.check_rounded
                          : Icons.chevron_right_rounded,
                      size: 18,
                      color: item.route == selected ? c.accent : c.muted,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class DocumentHub extends StatelessWidget {
  const DocumentHub({super.key, this.selected});
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 22, 2, 9),
      child: Text(
        text.toUpperCase(),
        style: AppText.label.copyWith(color: c.muted),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          key: const ValueKey('open-export'),
          style: FilledButton.styleFrom(
            backgroundColor: c.action,
            foregroundColor: c.paper,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          onPressed: () => _openAccountTool(
            context,
            '${Routes.dataPrivacy}?view=export',
            fromReader: selected != null,
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: c.paper.withValues(alpha: .14),
                child: Icon(
                  Icons.file_download_outlined,
                  color: c.paper,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ru ? 'Экспорт данных' : 'Export data',
                      style: AppText.bodyStrong.copyWith(
                        color: c.paper,
                        height: 1.32,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      ru
                          ? 'Копия данных аккаунта · JSON'
                          : 'Account data copy · JSON',
                      style: AppText.caption.copyWith(
                        color: c.paper.withValues(alpha: .86),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, size: 19),
            ],
          ),
        ),
        heading(ru ? 'Документы' : 'Documents'),
        DocumentLinks(
          links: const [
            DocumentLink.privacy,
            DocumentLink.terms,
            DocumentLink.processing,
            DocumentLink.cookies,
          ],
          selected: selected,
          inReader: selected != null,
        ),
        heading(ru ? 'Безопасность и контакты' : 'Safety and contacts'),
        DocumentLinks(
          links: const [
            DocumentLink.safety,
            DocumentLink.requisites,
            DocumentLink.deletion,
          ],
          selected: selected,
          inReader: selected != null,
        ),
        const SizedBox(height: 12),
        DocumentSupportButton(fromReader: selected != null),
      ],
    );
  }
}

class DocumentSupportButton extends StatelessWidget {
  const DocumentSupportButton({super.key, required this.fromReader});
  final bool fromReader;
  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return TextButton.icon(
      onPressed: () =>
          _openAccountTool(context, Routes.support, fromReader: fromReader),
      style: TextButton.styleFrom(
        foregroundColor: context.studio.accent,
        minimumSize: const Size(0, 48),
      ),
      icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
      label: Text(ru ? 'Помощь и поддержка' : 'Help & support'),
    );
  }
}

/// Keep complete words on narrow screens. Only the title's scale is bounded:
/// paragraphs and interactive controls still respect the system font size.
class DocumentTitle extends StatelessWidget {
  const DocumentTitle(
    this.text, {
    super.key,
    required this.style,
    this.selectable = false,
  });
  final String text;
  final TextStyle style;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final title = selectable
        ? SelectableText(text, style: style)
        : Text(text, style: style);
    final size = style.fontSize!;
    if (MediaQuery.textScalerOf(context).scale(size) <= size) return title;
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          // Measure without tight tracking: spacing does not scale with text.
          text: TextSpan(text: text, style: style.copyWith(letterSpacing: 0)),
          textDirection: Directionality.of(context),
          locale: Localizations.localeOf(context),
        )..layout();
        final longestWord = painter.minIntrinsicWidth;
        painter.dispose();
        if (longestWord <= 0) return title;
        final limit = (box.maxWidth / (longestWord + 8)).clamp(
          1.0,
          double.infinity,
        );
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: limit,
          child: title,
        );
      },
    );
  }
}
