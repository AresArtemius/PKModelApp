import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_top_bar.dart';
import '../../core/auth_providers.dart';
import '../../core/page_titles.dart';
import '../../core/pop_or.dart';
import '../../core/router.dart';
import '../../ui/brand/appearance_button.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import 'document_links.dart';
import 'requisites_card.dart';
import 'section_navigation.dart';

part 'account_deletion_guide.dart';

/// One section of a legal / information page.
class LegalSectionV2 {
  const LegalSectionV2({required this.title, required this.body});

  final String title;
  final String body;
}

// Local to the running app. No account data or consent state is persisted.
final _largeText = StateProvider<bool>((_) => false);

/// Shared reader for public links, registration and account settings.
class LegalPageV2 extends ConsumerStatefulWidget {
  const LegalPageV2({
    super.key,
    required this.title,
    required this.sections,
    this.updated,
    this.lead,
    this.currentRoute,
  });

  final String title;
  final List<LegalSectionV2> sections;

  /// Document version as `YYYY-MM-DD`; shown as «Обновлено 15 июля 2026 г.».
  final String? updated;

  /// Line under the title (the legal entity, for example).
  final String? lead;

  /// Route of this page, to leave it out of the «other documents» list.
  final String? currentRoute;

  static const double textWidth = 720;
  static const double tocWidth = 240;
  static const double tocBreakpoint = 1180;

  @override
  ConsumerState<LegalPageV2> createState() => _LegalPageV2State();
}

class _LegalPageV2State extends ConsumerState<LegalPageV2> {
  // Both translations of the child safety standards put reporting in §04.
  static const _reportSection = 3;

  bool _expanded = false;
  final _openCards = <int>{};
  bool get _company => widget.currentRoute == Routes.requisites;
  bool get _deletion =>
      widget.currentRoute == Routes.accountDeletion &&
      widget.sections.length >= _DeletionGuide.methods;
  int _section = 0;
  bool get _paged =>
      widget.sections.length > 1 &&
      (widget.currentRoute == Routes.termsOfService ||
          widget.currentRoute == Routes.processingNotice ||
          widget.currentRoute == Routes.cookiePolicy ||
          widget.currentRoute == Routes.childSafety);
  final _scroll = ScrollController();
  late List<GlobalKey> _keys;

  @override
  void initState() {
    super.initState();
    _keys = List.generate(widget.sections.length, (_) => GlobalKey());
  }

  @override
  void didUpdateWidget(covariant LegalPageV2 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentRoute != widget.currentRoute ||
        oldWidget.sections.length != widget.sections.length) {
      _section = 0;
      _expanded = false;
      _openCards.clear();
      _keys = List.generate(widget.sections.length, (_) => GlobalKey());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Duration get _duration => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 260);

  void _toggleCard(int index) {
    if (_openCards.contains(index)) {
      setState(() => _openCards.remove(index));
    } else {
      _jumpTo(index);
    }
  }

  void _jumpTo(int index) {
    if (_paged || (_deletion && index < _DeletionGuide.methods)) {
      setState(() {
        _expanded = false;
        _section = index;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    // The title moves when the inline contents collapse. Measure after layout.
    if (_expanded) setState(() => _expanded = false);
    if (_deletion ||
        (_company &&
            RequisitesGroup.at(index, widget.sections.length).collapsible)) {
      setState(() => _openCards.add(index));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || index >= _keys.length) return;
      final target = _keys[index].currentContext?.findRenderObject();
      if (target == null) return;
      _scroll.position.ensureVisible(
        target,
        alignment: .03,
        duration: _duration,
        curve: Curves.easeOutCubic,
      );
    });
  }

  String _updatedLabel(bool ru) {
    final raw = widget.updated?.trim() ?? '';
    if (raw.isEmpty) return '';
    final parsed = DateTime.tryParse(raw);
    final text = parsed == null
        ? raw
        : DateFormat.yMMMMd(ru ? 'ru' : 'en').format(parsed);
    return ru ? 'Обновлено $text' : 'Updated $text';
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final sideToc = width >= LegalPageV2.tocBreakpoint;
    final signedIn = ref.watch(isAuthenticatedProvider);
    final large = ref.watch(_largeText);
    final c = context.studio;
    final origin = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri.path;
    final fromHub = signedIn && origin == Routes.dataPrivacy;
    final sideHub = fromHub && width >= 1320;
    final back = fromHub
        ? (ru ? 'Документы' : 'Documents')
        : origin == Routes.register
        ? (ru ? 'К регистрации' : 'Registration')
        : (ru ? 'Назад' : 'Back');
    final toc = _Contents(
      sections: widget.sections,
      onTap: _jumpTo,
      selected: _paged ? _section : null,
      expanded: sideToc || _expanded,
      toggle: sideToc ? null : () => setState(() => _expanded = !_expanded),
    );
    final updated = _updatedLabel(ru);
    final showReportLink =
        widget.currentRoute == Routes.childSafety &&
        widget.sections.length > _reportSection &&
        _section != _reportSection;
    final scale = large ? 1.3 : 1.0;
    final heading = AppText.h2.copyWith(
      color: c.ink,
      fontSize: (wide ? 22 : 19) * scale,
      letterSpacing: -.42,
      fontWeight: FontWeight.w700,
    );
    final body = AppText.body.copyWith(
      color: c.ink,
      fontSize: (wide ? 16 : 15) * scale,
      height: 1.6,
    );
    final otherTitle = Text(
      (ru ? 'Другие документы' : 'Other documents').toUpperCase(),
      style: AppText.label.copyWith(color: c.muted),
    );
    final otherLinks = DocumentLinks(
      links: DocumentLink.values.where((e) => e.route != widget.currentRoute),
      inReader: true,
    );

    final article = SingleChildScrollView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(
        wide ? 32 : 16,
        wide ? 20 : 12,
        wide ? 32 : 16,
        44,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: LegalPageV2.textWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: DocumentTitle(
                  widget.title,
                  selectable: true,
                  style: AppText.h1.copyWith(
                    color: c.ink,
                    fontSize: wide
                        ? 32
                        : width < 360
                        ? 22
                        : 26,
                    letterSpacing: -1.05,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if ((widget.lead ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                SelectableText(
                  widget.lead!,
                  style: _deletion
                      ? AppText.small.copyWith(
                          color: c.muted,
                          fontSize: (wide ? 14 : 13) * scale,
                        )
                      : body,
                ),
              ],
              if (updated.isNotEmpty) ...[
                const SizedBox(height: 9),
                Text(
                  updated,
                  style: AppText.small.copyWith(color: c.muted, fontSize: 13),
                ),
              ],
              if (showReportLink) ...[
                const SizedBox(height: 18),
                FilledButton(
                  key: const ValueKey('child-safety-report'),
                  onPressed: () => _jumpTo(_reportSection),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.highlight,
                    foregroundColor: c.accent,
                    minimumSize: const Size.fromHeight(52),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user_outlined, size: 20),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          widget.sections[_reportSection].title,
                          style: AppText.smallStrong.copyWith(
                            color: c.accent,
                            fontSize: 14,
                            height: 1.35,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.chevron_right_rounded, size: 20),
                    ],
                  ),
                ),
              ],
              if (!sideToc && !_company && !_deletion) ...[
                SizedBox(height: showReportLink ? 10 : 20),
                toc,
              ],
              if (_paged)
                SectionProgress(index: _section, count: widget.sections.length)
              else if (_deletion) ...[
                const SizedBox(height: 20),
                _DeletionGuide(
                  sections: widget.sections,
                  anchors: _keys,
                  style: body.copyWith(height: 1.52, letterSpacing: -.1),
                  method: _section,
                  openCards: _openCards,
                  onSelect: (i) => setState(() => _section = i),
                  onToggle: _toggleCard,
                ),
              ] else if (!_company)
                const SizedBox(height: 26),
              for (final (i, section) in widget.sections.indexed)
                if (_company) ...[
                  SizedBox(height: i == 0 ? 18 : 10),
                  RequisitesCard(
                    key: _keys[i],
                    group: RequisitesGroup.at(i, widget.sections.length),
                    title: section.title,
                    body: section.body,
                    style: body,
                    expanded: _openCards.contains(i),
                    onToggle: () => _toggleCard(i),
                    mailButton: (email) =>
                        _Contact.mailButton(context, email, ru),
                  ),
                ] else if (!_deletion && (!_paged || i == _section)) ...[
                  if (!_paged && i != 0) Divider(height: 45, color: c.line),
                  Semantics(
                    header: true,
                    key: _keys[i],
                    child: SelectableText(section.title, style: heading),
                  ),
                  const SizedBox(height: 10),
                  SelectableText(section.body, key: ValueKey(i), style: body),
                ],
              if (!_company) ...[
                Divider(height: 45, color: c.line),
                _Contact(route: widget.currentRoute, signedIn: signedIn),
              ] else if (signedIn)
                const DocumentSupportButton(fromReader: true),
              if (!sideHub && _paged && _section < widget.sections.length - 1)
                ExpansionTile(
                  key: const ValueKey('terms-documents'),
                  tilePadding: EdgeInsets.zero,
                  iconColor: c.accent,
                  collapsedIconColor: c.muted,
                  shape: const Border(),
                  title: otherTitle,
                  children: [otherLinks],
                )
              else if (!sideHub) ...[
                const SizedBox(height: 24),
                otherTitle,
                const SizedBox(height: 10),
                otherLinks,
              ],
              if (!_paged) ...[
                const SizedBox(height: 14),
                TextButton.icon(
                  onPressed: () => _duration == Duration.zero
                      ? _scroll.jumpTo(0)
                      : _scroll.animateTo(
                          0,
                          duration: _duration,
                          curve: Curves.easeOutCubic,
                        ),
                  style: TextButton.styleFrom(
                    foregroundColor: c.accent,
                    minimumSize: const Size(0, 48),
                  ),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  label: Text(ru ? 'К началу' : 'Back to top'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    final sizeLabel = large
        ? (ru ? 'Обычный размер текста' : 'Default text size')
        : (ru ? 'Увеличить текст' : 'Enlarge text');
    return PageTitle(
      title: widget.title,
      child: Scaffold(
        backgroundColor: c.canvas,
        body: SafeArea(
          child: Column(
            children: [
              if (wide) const AppTopBar(currentIndex: 3),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: sideHub
                          ? 1480
                          : sideToc
                          ? 1120
                          : 784,
                    ),
                    child: Column(
                      children: [
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: wide ? 18 : 4,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    key: const ValueKey('legal-back'),
                                    onPressed: () => popOr(
                                      context,
                                      () => context.go(
                                        signedIn
                                            ? Routes.dataPrivacy
                                            : Routes.login,
                                      ),
                                    ),
                                    style: TextButton.styleFrom(
                                      foregroundColor: c.accent,
                                      minimumSize: const Size(0, 48),
                                      textStyle: AppText.smallStrong.copyWith(
                                        fontSize: 13,
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.arrow_back_rounded,
                                      size: 19,
                                    ),
                                    label: Text(back),
                                  ),
                                ),
                              ),
                              if (_company && widget.sections.isNotEmpty)
                                _ContactsShortcut(
                                  title: widget.sections.last.title,
                                  onTap: () =>
                                      _jumpTo(widget.sections.length - 1),
                                ),
                              Semantics(
                                toggled: large,
                                child: Tooltip(
                                  message: sizeLabel,
                                  child: TextButton(
                                    key: const ValueKey('legal-size'),
                                    style: TextButton.styleFrom(
                                      foregroundColor: c.accent,
                                      backgroundColor: large
                                          ? c.highlight
                                          : null,
                                      minimumSize: const Size.square(48),
                                    ),
                                    onPressed: () =>
                                        ref.read(_largeText.notifier).state =
                                            !large,
                                    child: Text(
                                      'Аа',
                                      semanticsLabel: sizeLabel,
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (!wide) AppearanceButton(color: c.accent),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (sideHub)
                                SizedBox(
                                  width: 360,
                                  child: SingleChildScrollView(
                                    primary: false,
                                    padding: const EdgeInsets.fromLTRB(
                                      32,
                                      20,
                                      0,
                                      32,
                                    ),
                                    child: DocumentHub(
                                      selected: widget.currentRoute,
                                    ),
                                  ),
                                ),
                              Expanded(
                                child: _paged
                                    ? Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(child: article),
                                          SectionNavigation(
                                            index: _section,
                                            count: widget.sections.length,
                                            onSelect: _jumpTo,
                                          ),
                                        ],
                                      )
                                    : article,
                              ),
                              if (sideToc)
                                SizedBox(
                                  width: LegalPageV2.tocWidth + 32,
                                  child: SingleChildScrollView(
                                    primary: false,
                                    padding: const EdgeInsets.fromLTRB(
                                      0,
                                      20,
                                      32,
                                      32,
                                    ),
                                    child: toc,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContactsShortcut extends StatelessWidget {
  const _ContactsShortcut({required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const key = ValueKey('requisites-contacts');
    final c = context.studio;
    if (MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(13) > 16) {
      return IconButton(
        key: key,
        tooltip: title,
        onPressed: onTap,
        color: c.accent,
        icon: const Icon(Icons.contact_mail_outlined, size: 20),
      );
    }
    return TextButton.icon(
      key: key,
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: c.accent,
        textStyle: AppText.smallStrong.copyWith(fontSize: 13),
        minimumSize: const Size(0, 48),
      ),
      iconAlignment: IconAlignment.end,
      icon: const Icon(Icons.arrow_downward_rounded, size: 16),
      label: Text(title),
    );
  }
}

class _Contents extends StatelessWidget {
  const _Contents({
    required this.sections,
    required this.onTap,
    required this.expanded,
    this.selected,
    this.toggle,
  });
  final List<LegalSectionV2> sections;
  final ValueChanged<int> onTap;
  final bool expanded;
  final int? selected;
  final VoidCallback? toggle;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    final n = sections.length;
    final unit = ru
        ? (n == 1
              ? 'раздел'
              : n >= 2 && n <= 4
              ? 'раздела'
              : 'разделов')
        : (n == 1 ? 'section' : 'sections');
    final title = Text(
      ru ? 'Содержание' : 'Contents',
      style: AppText.smallStrong.copyWith(color: c.ink),
    );
    return Material(
      color: c.dark ? c.veil : c.paper,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: c.line),
        borderRadius: BorderRadius.circular(15),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (toggle == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 15, 14, 10),
              child: title,
            )
          else
            Semantics(
              expanded: expanded,
              child: InkWell(
                key: const ValueKey('legal-toc'),
                onTap: toggle,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.format_list_bulleted_rounded,
                          size: 20,
                          color: c.accent,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Wrap(
                            spacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              title,
                              Text(
                                '$n $unit',
                                style: AppText.caption.copyWith(color: c.muted),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: c.muted,
                          size: 21,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (expanded)
            for (final (i, section) in sections.indexed) ...[
              Divider(height: 1, color: c.line, indent: 14),
              Semantics(
                selected: selected == null ? null : i == selected,
                child: Material(
                  color: i == selected ? c.highlight : Colors.transparent,
                  child: InkWell(
                    key: ValueKey('legal-toc-entry-$i'),
                    onTap: () => onTap(i),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 46),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Text(
                              (i + 1).toString().padLeft(2, '0'),
                              style: AppText.caption.copyWith(
                                color: c.accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                section.title,
                                style: AppText.small.copyWith(
                                  color: i == selected ? c.accent : c.ink,
                                  fontWeight: i == selected
                                      ? FontWeight.w700
                                      : null,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
        ],
      ),
    );
  }
}

class _Contact extends StatelessWidget {
  const _Contact({required this.route, required this.signedIn});
  final String? route;
  final bool signedIn;

  static Widget mailButton(BuildContext context, String email, bool ru) =>
      IconButton(
        tooltip: ru ? 'Написать на $email' : 'Email $email',
        onPressed: () => _write(context, email, ru),
        icon: Icon(
          Icons.mail_outline_rounded,
          color: context.studio.accent,
          size: 19,
        ),
      );

  static Future<void> _write(
    BuildContext context,
    String email,
    bool ru,
  ) async {
    try {
      if (await launchUrl(Uri(scheme: 'mailto', path: email))) return;
    } catch (_) {
      // Mail apps are not available on every device. Keep the address selectable.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ru
                ? 'Почта не открылась. Скопируйте адрес, удерживая его.'
                : 'Unable to open mail. Press and hold to copy the address.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    final safety = route == Routes.childSafety;
    final email = safety ? 'artem@president-kids.ru' : 'info@president-kids.ru';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          safety
              ? (ru ? 'Контакт по безопасности детей' : 'Child safety contact')
              : (ru ? 'Связаться с нами' : 'Contact us'),
          style: AppText.bodyStrong.copyWith(color: c.ink),
        ),
        Row(
          children: [
            Expanded(
              child: SelectableText(
                email,
                style: AppText.smallStrong.copyWith(color: c.accent),
              ),
            ),
            mailButton(context, email, ru),
          ],
        ),
        if (signedIn) const DocumentSupportButton(fromReader: true),
      ],
    );
  }
}
