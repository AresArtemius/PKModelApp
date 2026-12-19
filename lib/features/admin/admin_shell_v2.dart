import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/admin_dashboard_counts_provider.dart';
import '../../core/pop_or.dart';
import '../../core/router.dart';
import '../../ui/brand/brand_admin_header.dart';
import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../../ui/brand/studio_theme.dart';
import '../support/support_unread_provider.dart';
import 'selection_providers.dart';

/// Web admin layout: a 240 px section menu on the left, the page header and
/// the page body on the right. Every admin page uses it, so the sections
/// look the same and switching between them is one click.
const double kAdminShellNavWidth = 240;

/// Width below which the side menu collapses into a horizontal strip.
const double kAdminShellWideBreakpoint = 1100;

class AdminShellSection {
  const AdminShellSection({
    required this.route,
    required this.label,
    required this.icon,
    this.badge = 0,
  });

  final String route;
  final String label;
  final IconData icon;
  final int badge;
}

class AdminShellGroup {
  const AdminShellGroup({required this.title, required this.items});

  final String title;
  final List<AdminShellSection> items;
}

/// Converts an admin label written in capitals («ВСЕ АНКЕТЫ») to sentence
/// case for the v2 headings.
String adminSentenceCase(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return trimmed;
  final cyrillic = RegExp(r'[А-ЯЁ]');
  final words = trimmed.split(' ').map((word) {
    if (word != word.toUpperCase() || word == word.toLowerCase()) return word;
    // Cyrillic capitals are never acronyms here («ВСЕ», «НЕТ»); Latin
    // ones up to three letters usually are (PDF, CSV, SLA, 2FA).
    final isAcronym = !cyrillic.hasMatch(word) && word.length <= 3;
    return isAcronym ? word : word.toLowerCase();
  }).toList();
  final joined = words.join(' ');
  return joined[0].toUpperCase() + joined.substring(1);
}

/// Page frame for admin sections. On the web it is the [AdminShellV2]
/// (side menu + header); on native it is the old card header inside a
/// Scaffold, exactly as before.
class AdminPageScaffold extends StatelessWidget {
  const AdminPageScaffold({
    super.key,
    required this.title,
    required this.onBack,
    required this.children,
    this.subtitle,
    this.trailing,
    this.actions = const [],
    this.headerSideWidth = kTopBarIconBoxW,
    this.backgroundColor,
    this.brandBackground = false,
    this.padding = const EdgeInsets.all(16),
    this.headerGap = 12,
    this.scrollable = false,
    this.webPadding,
  });

  /// Header title (may be in capitals: the web shell lowercases it).
  final String title;
  final String? subtitle;
  final VoidCallback onBack;

  /// Native: widget on the right of the card header. Web: placed in the
  /// header actions unless [actions] is given.
  final Widget? trailing;

  /// Web header actions (buttons on the right of the title).
  final List<Widget> actions;
  final double headerSideWidth;

  /// Native look.
  final Color? backgroundColor;
  final bool brandBackground;
  final EdgeInsets padding;
  final double headerGap;

  /// Content that goes after the header. With [scrollable] the children
  /// are put in a ListView, otherwise in a Column (use Expanded inside).
  final List<Widget> children;
  final bool scrollable;

  /// Web: padding around the body (defaults to the shell gutter).
  final EdgeInsets? webPadding;

  @override
  Widget build(BuildContext context) {
    if (uiV2) {
      return AdminShellV2(
        title: title,
        subtitle: subtitle,
        onBack: onBack,
        actions: actions.isNotEmpty
            ? actions
            : [if (trailing != null) trailing!],
        bodyPadding: webPadding,
        body: scrollable
            ? ListView(padding: EdgeInsets.zero, children: children)
            : Column(children: children),
      );
    }

    final header = BrandAdminHeader(
      title: title,
      onBack: onBack,
      trailing: trailing,
      sideWidth: headerSideWidth,
    );
    final content = scrollable
        ? ListView(
            padding: padding,
            children: [
              header,
              SizedBox(height: headerGap),
              ...children,
            ],
          )
        : Padding(
            padding: padding,
            child: Column(
              children: [
                header,
                SizedBox(height: headerGap),
                ...children,
              ],
            ),
          );
    if (brandBackground) {
      return Scaffold(
        body: Stack(
          children: [
            const BrandBackground(),
            SafeArea(child: content),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: backgroundColor ?? BrandTheme.greyMid,
      body: SafeArea(child: content),
    );
  }
}

class AdminWordmark extends StatelessWidget {
  const AdminWordmark({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: 'PK ',
            style: AppText.h2.copyWith(
              fontSize: 22,
              letterSpacing: -1.4,
              color: c.accent,
            ),
          ),
          TextSpan(
            text: ' MANAGEMENT',
            style: AppText.label.copyWith(color: c.ink, letterSpacing: 1),
          ),
        ],
      ),
      semanticsLabel: 'PK Management',
      textScaler: TextScaler.noScaling,
    );
  }
}

/// The web admin frame itself.
class AdminShellV2 extends ConsumerWidget {
  const AdminShellV2({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.onBack,
    this.actions = const [],
    this.bodyPadding,
    this.headerBottom,
    this.menu = false,
  });

  final bool menu;

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final Widget body;
  final EdgeInsets? bodyPadding;

  /// Optional strip under the header (stats, tabs).
  final Widget? headerBottom;

  List<AdminShellGroup> _groups(
    BuildContext context, {
    required AdminDashboardCounts counts,
    required int selections,
    required int support,
  }) => adminShellGroups(
    context,
    counts: counts,
    selections: selections,
    support: support,
  );

  String _activeRoute(BuildContext context, List<AdminShellGroup> groups) {
    final location = GoRouterState.of(context).uri.path;
    String best = '';
    for (final group in groups) {
      for (final item in group.items) {
        final match =
            location == item.route || location.startsWith('${item.route}/');
        if (match && item.route.length > best.length) best = item.route;
      }
    }
    if (best.isEmpty) {
      // Pages without a menu entry (selection project, casting responses,
      // create casting) highlight the section they belong to.
      if (location.startsWith(Routes.adminSelectionProject)) {
        return Routes.adminSelection;
      }
      if (location.startsWith(Routes.createCastingAdmin)) {
        return Routes.adminCastings;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= kAdminShellWideBreakpoint;
    final counts = ref
        .watch(adminDashboardCountsProvider)
        .maybeWhen(data: (v) => v, orElse: () => const AdminDashboardCounts());
    final selections = ref
        .watch(adminSelectionCountProvider)
        .maybeWhen(data: (v) => v, orElse: () => 0);
    final support = ref.watch(supportUnreadTotalProvider);
    final groups = _groups(
      context,
      counts: counts,
      selections: selections,
      support: support,
    );
    final active = _activeRoute(context, groups);
    final ru = Localizations.localeOf(context).languageCode == 'ru';

    final gutter = wide ? 32.0 : 16.0;
    // With the side menu on screen a «Назад» link is noise; it stays for
    // the narrow layout where the menu is a strip.
    final location = GoRouterState.of(context).uri.path;
    final projectDetail = location.startsWith('${Routes.adminSelection}/') ||
        location.startsWith('${Routes.adminSelectionProject}/');
    final onBack = wide ? null : this.onBack;
    if (!wide) {
      // Phone: one compact header line (back + title + icon actions),
      // optional strip below, then the body. Sections are reached from
      // the admin menu (Routes.admin), not from a tab strip.
      final isMenu = menu;
      final iconActions = actions.whereType<IconButton>().toList();
      final otherActions = actions.where((a) => a is! IconButton).toList();
      final dataPage = const {
        Routes.profileActionAuditAdmin,
        Routes.adminSelection,
        Routes.adminUsers,
        Routes.adminProfiles,
        Routes.moderationAdmin,
        Routes.adminSupport,
        Routes.safetyAdmin,
        Routes.castingAgentApplicationsAdmin,
        Routes.accountMergeRequestsAdmin,
        Routes.profileSlotRequestsAdmin,
        Routes.adminCastings,
        Routes.adminSelectionsTable,
      }.contains(location) || projectDetail;
      final header = dataPage
          ? Padding(
              padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () => popOr(
                          context,
                          onBack ?? () => context.go(Routes.admin),
                        ),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: Text(ru ? 'Назад' : 'Back'),
                        style: TextButton.styleFrom(
                          textStyle: AppText.smallStrong,
                          foregroundColor: context.studio.muted,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 44),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, box) {
                            if (box.maxWidth < 92 &&
                                (projectDetail ||
                                    location == Routes.adminSelection ||
                                    location == Routes.profileActionAuditAdmin)) {
                              return const SizedBox.shrink();
                            }
                            return const Align(
                              alignment: Alignment.centerRight,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: AdminWordmark(),
                              ),
                            );
                          },
                        ),
                      ),
                      ...actions,
                    ],
                  ),
                  if (!projectDetail || subtitle == null) ...[
                    const SizedBox(height: 4),
                    Text(
                      adminSentenceCase(title),
                      style: AppText.h1.copyWith(
                        fontSize: width < 360 ? 23 : 30,
                        letterSpacing: -.9,
                        color: context.studio.ink,
                      ),
                    ),
                  ],
                ],
              ),
            )
          : Padding(
              padding: EdgeInsets.fromLTRB(isMenu ? gutter : 4, 6, 8, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      if (!isMenu)
                        IconButton(
                          tooltip: ru ? 'Назад' : 'Back',
                          onPressed: () => popOr(
                            context,
                            onBack ?? () => context.go(Routes.admin),
                          ),
                          icon: const Icon(Icons.arrow_back_rounded),
                          color: context.studio.ink,
                        ),
                      Expanded(
                        child: Text(
                          adminSentenceCase(title),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.h2.copyWith(color: context.studio.ink),
                        ),
                      ),
                      ...iconActions,
                    ],
                  ),
                  if (otherActions.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.fromLTRB(isMenu ? 0 : 12, 8, 8, 0),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: otherActions,
                      ),
                    ),
                  if (headerBottom != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(isMenu ? 0 : 12, 10, 0, 0),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: headerBottom!,
                      ),
                    ),
                ],
              ),
            );
      return Scaffold(
        backgroundColor: context.studio.canvas,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // The outer navigation scaffold has already consumed the keyboard insets.
              final compact = dataPage && constraints.maxHeight < 460;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (compact && !projectDetail && location != Routes.adminSelection)
                    Row(
                      children: [
                        IconButton(
                          tooltip: ru ? 'Назад' : 'Back',
                          onPressed: () => popOr(
                            context,
                            onBack ?? () => context.go(Routes.admin),
                          ),
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                        Expanded(
                          child: Text(
                            adminSentenceCase(title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodyStrong.copyWith(
                              color: context.studio.ink,
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    header,
                  Expanded(
                    child: Padding(
                      padding:
                          bodyPadding ??
                          EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
                      child: body,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
    }
    final header = Padding(
      padding: EdgeInsets.fromLTRB(gutter, onBack == null ? 28 : 16, gutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onBack != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Transform.translate(
                offset: const Offset(-8, 0),
                child: TextButton.icon(
                  onPressed: () => popOr(context, onBack),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text(ru ? 'Назад' : 'Back'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.studio.muted,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 36),
                    textStyle: AppText.smallStrong,
                  ),
                ),
              ),
            ),
          if (onBack != null) const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      projectDetail ? title : adminSentenceCase(title),
                      maxLines: projectDetail ? 3 : (wide ? 1 : 2),
                      overflow: TextOverflow.ellipsis,
                      style: AppText.h1.copyWith(
                        fontSize: wide ? 28 : 24,
                        color: context.studio.ink,
                        letterSpacing: -.9,
                      ),
                    ),
                    if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: AppText.caption.copyWith(
                          fontSize: 13,
                          color: context.studio.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              // Wide: actions next to the title. Narrow (phone): below it,
              // so the title keeps its width.
              if (actions.isNotEmpty && wide) ...[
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
          if (actions.isNotEmpty && !wide) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
          if (headerBottom != null) ...[
            const SizedBox(height: 16),
            // On a phone the strip scrolls sideways instead of wrapping
            // into several rows that would push the body off the screen.
            wide
                ? headerBottom!
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: headerBottom!,
                  ),
          ],
          const SizedBox(height: 20),
        ],
      ),
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(
          child: Padding(
            padding: bodyPadding ?? EdgeInsets.fromLTRB(gutter, 0, gutter, 24),
            child: body,
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: context.studio.canvas,
      body: SafeArea(
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AdminShellNav(groups: groups, active: active),
                  Expanded(child: content),
                ],
              )
            : content,
      ),
    );
  }
}

class _AdminShellNav extends StatelessWidget {
  const _AdminShellNav({required this.groups, required this.active});

  final List<AdminShellGroup> groups;
  final String active;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: kAdminShellNavWidth,
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: context.studio.line)),
      ),
      child: ListView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 24),
        children: [
          for (final group in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
              child: Text(
                group.title.toUpperCase(),
                style: AppText.label.copyWith(color: context.studio.muted),
              ),
            ),
            for (final item in group.items)
              _AdminShellNavItem(item: item, active: item.route == active),
          ],
        ],
      ),
    );
  }
}

class _AdminShellNavItem extends StatelessWidget {
  const _AdminShellNavItem({required this.item, required this.active});

  final AdminShellSection item;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: active ? context.studio.veil : Colors.transparent,
        borderRadius: BorderRadius.circular(Tokens.radiusSm),
        child: InkWell(
          borderRadius: BorderRadius.circular(Tokens.radiusSm),
          onTap: active ? null : () => context.go(item.route),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 18,
                  color: active ? context.studio.ink : context.studio.muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.label,
                    style: AppText.small.copyWith(
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: context.studio.ink,
                    ),
                  ),
                ),
                if (item.badge > 0) ...[
                  const SizedBox(width: 8),
                  AdminCountBadge(count: item.badge),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Narrow screens: the sections as a horizontal strip under the top bar.
class AdminCountBadge extends StatelessWidget {
  const AdminCountBadge({super.key, required this.count, this.onInk = false});

  final int count;
  final bool onInk;

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),

      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: onInk
            ? Colors.white.withValues(alpha: 0.18)
            : context.studio.accent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: AppText.caption.copyWith(
          color: onInk ? Colors.white : context.studio.paper,
          fontWeight: FontWeight.w600,
          height: 1,
        ),
      ),
    );
  }
}

/// A row of counters under the page title: label on top, number below.
class AdminStatsRow extends StatelessWidget {
  const AdminStatsRow({super.key, required this.items});

  final List<({String label, int value, bool alert})> items;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < kAdminShellWideBreakpoint;
    // Inside a horizontal scroller (narrow shell) a Wrap has no width to
    // wrap in, so it degrades to a single row — that is what we want.
    return Wrap(
      spacing: narrow ? 24 : 36,
      runSpacing: 14,
      children: [
        for (final item in items)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.label,
                style: AppText.caption.copyWith(color: context.studio.muted),
              ),
              const SizedBox(height: 2),
              Text(
                '${item.value}',
                style: AppText.h2.copyWith(
                  fontSize: 22,
                  color: item.alert && item.value > 0
                      ? context.studio.accent
                      : context.studio.ink,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Status with a coloured dot («Одобрено», «На модерации»).
class AdminStatusV2 extends StatelessWidget {
  const AdminStatusV2({
    super.key,
    required this.text,
    required this.color,
    this.wrap = false,
  });
  final bool wrap;

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            text,
            maxLines: wrap ? null : 1,
            overflow: wrap ? TextOverflow.visible : TextOverflow.ellipsis,
            style: AppText.small.copyWith(
              color: context.studio.ink,
              fontSize: wrap ? 13 : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// Flat filter chip for the admin toolbars.
class AdminChipV2 extends StatelessWidget {
  const AdminChipV2({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(Tokens.radiusSm),
        onTap: onTap,
        child: AnimatedContainer(
          duration: Tokens.fast,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? Tokens.ink : Tokens.bg,
            borderRadius: BorderRadius.circular(Tokens.radiusSm),
            border: Border.all(color: selected ? Tokens.ink : Tokens.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                adminSentenceCase(label),
                style: AppText.smallStrong.copyWith(
                  color: selected ? Colors.white : Tokens.text,
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 6),
                Text(
                  '$count',
                  style: AppText.small.copyWith(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.7)
                        : Tokens.textTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Header row of a flat table: small grey labels, hairline below.
class AdminTableHeaderV2 extends StatelessWidget {
  const AdminTableHeaderV2({
    super.key,
    required this.cells,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    this.sortKey,
    this.sortAscending = true,
    this.onSort,
  });

  /// Each cell is (label, flex or fixed width). Use `width` for a fixed
  /// column and `flex` otherwise.
  final List<AdminTableCellSpec> cells;
  final EdgeInsets padding;

  /// Step 55: the column the table is sorted by (a cell's `sortKey`); a
  /// click on a sortable header calls [onSort] with that key — the same
  /// key again flips the direction.
  final String? sortKey;
  final bool sortAscending;
  final ValueChanged<String>? onSort;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: padding,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.studio.line)),
      ),
      child: Row(
        children: [
          for (final cell in cells) cell.wrap(_headerCell(context, cell)),
        ],
      ),
    );
  }

  Widget _headerCell(BuildContext context, AdminTableCellSpec cell) {
    final active = cell.sortKey != null && cell.sortKey == sortKey;
    final label = Text(
      adminSentenceCase(cell.label),

      style: AppText.caption.copyWith(
        color: active ? context.studio.ink : context.studio.muted,
        fontWeight: FontWeight.w600,
      ),
    );
    if (cell.sortKey == null || onSort == null) return label;
    return InkWell(
      onTap: () => onSort!(cell.sortKey!),
      borderRadius: BorderRadius.circular(Tokens.radiusSm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: label),
          const SizedBox(width: 2),
          Icon(
            active
                ? (sortAscending
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded)
                : Icons.unfold_more_rounded,
            size: 14,
            color: active ? context.studio.ink : context.studio.muted,
          ),
        ],
      ),
    );
  }
}

class AdminTableCellSpec {
  const AdminTableCellSpec(this.label, {this.flex, this.width, this.sortKey});

  final String label;
  final int? flex;
  final double? width;

  /// Set to make the column sortable (step 55).
  final String? sortKey;

  Widget wrap(Widget child) {
    if (width != null) {
      return SizedBox(
        width: width,
        child: Padding(padding: const EdgeInsets.only(right: 12), child: child),
      );
    }
    return Expanded(
      flex: flex ?? 1,
      child: Padding(padding: const EdgeInsets.only(right: 12), child: child),
    );
  }
}

/// Table row: hairline below, hover tint, optional selection tint.
class AdminTableRowV2 extends StatelessWidget {
  const AdminTableRowV2({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
    this.last = false,
    this.minHeight = 52,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  final bool last;
  final double minHeight;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? context.studio.veil : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: context.studio.veil.withValues(alpha: 0.6),
        child: Container(
          constraints: BoxConstraints(minHeight: minHeight),
          padding: padding,
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(bottom: BorderSide(color: context.studio.line)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Empty / loading / error text in place of a table.
class AdminEmptyV2 extends StatelessWidget {
  const AdminEmptyV2({super.key, required this.text, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
      child: Text(
        adminSentenceCase(text),
        textAlign: TextAlign.center,
        style: AppText.small.copyWith(
          color: error ? context.studio.accent : context.studio.muted,
          height: 1.45,
        ),
      ),
    );
  }
}

/// Queue row (web): title, a line of details, a note, the date on the
/// right and the decision buttons. Replaces the per-page cards.
class AdminQueueRowV2 extends StatelessWidget {
  const AdminQueueRowV2({
    super.key,
    required this.title,
    this.subtitle,
    this.details,
    this.note,
    this.date,
    this.status,
    this.actions = const [],
    this.last = false,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? details;
  final String? note;
  final String? date;
  final Widget? status;
  final List<Widget> actions;
  final bool last;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 760;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodyStrong,
              ),
            ),
            if (status != null) ...[const SizedBox(width: 12), status!],
          ],
        ),
        if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.small.copyWith(color: Tokens.text),
          ),
        ],
        if (details != null && details!.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            details!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.small.copyWith(color: Tokens.textSecondary),
          ),
        ],
        if (note != null && note!.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            note!,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: AppText.small.copyWith(
              color: Tokens.textSecondary,
              height: 1.45,
            ),
          ),
        ],
        if (narrow && date != null && date!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(date!, style: AppText.caption),
        ],
      ],
    );
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          actions[i],
        ],
      ],
    );

    return AdminTableRowV2(
      last: last,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text,
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  buttons,
                ],
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: text),
                if (date != null && date!.isNotEmpty) ...[
                  const SizedBox(width: 16),
                  Text(date!, style: AppText.caption),
                ],
                if (actions.isNotEmpty) ...[const SizedBox(width: 20), buttons],
              ],
            ),
    );
  }
}

/// Small decision buttons for queue rows.
class AdminRowButton extends StatelessWidget {
  const AdminRowButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final text = Text(adminSentenceCase(label));
    if (primary) {
      return FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: AppText.smallStrong,
          backgroundColor: destructive ? Tokens.danger : null,
        ),
        child: text,
      );
    }
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        textStyle: AppText.smallStrong,
        foregroundColor: destructive ? Tokens.danger : null,
      ),
      child: text,
    );
  }
}

String adminDateV2(DateTime? date) {
  if (date == null) return '';
  final d = date.toLocal();
  return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
}

/// Admin sections, grouped — the side menu on wide screens and the menu
/// page on phones use the same list.
List<AdminShellGroup> adminShellGroups(
  BuildContext context, {
  required AdminDashboardCounts counts,
  required int selections,
  required int support,
}) {
  final ru = Localizations.localeOf(context).languageCode == 'ru';
  return [
    AdminShellGroup(
      title: ru ? 'Обзор' : 'Overview',
      items: [
        AdminShellSection(
          route: Routes.admin,
          label: ru ? 'Рабочий стол' : 'Dashboard',
          icon: Icons.space_dashboard_outlined,
        ),
      ],
    ),
    AdminShellGroup(
      title: ru ? 'Очередь' : 'Queue',
      items: [
        AdminShellSection(
          route: Routes.moderationAdmin,
          label: ru ? 'Модерация' : 'Moderation',
          icon: Icons.verified_user_outlined,
          badge: counts.moderation,
        ),
        AdminShellSection(
          route: Routes.adminSupport,
          label: ru ? 'Поддержка' : 'Support',
          icon: Icons.support_agent_outlined,
          badge: support,
        ),
        AdminShellSection(
          route: Routes.castingAgentApplicationsAdmin,
          label: ru ? 'Заявки на статус' : 'Status requests',
          icon: Icons.badge_outlined,
          badge: counts.agentApplications,
        ),
        AdminShellSection(
          route: Routes.accountMergeRequestsAdmin,
          label: ru ? 'Объединения' : 'Account merges',
          icon: Icons.merge_type_rounded,
          badge: counts.accountMerges,
        ),
        AdminShellSection(
          route: Routes.profileSlotRequestsAdmin,
          label: ru ? 'Дополнительные анкеты' : 'Extra profiles',
          icon: Icons.library_add_outlined,
          badge: counts.profileSlotRequests,
        ),
        AdminShellSection(
          route: Routes.safetyAdmin,
          label: ru ? 'Безопасность' : 'Safety',
          icon: Icons.health_and_safety_outlined,
          badge: counts.safety,
        ),
      ],
    ),
    AdminShellGroup(
      title: ru ? 'Данные' : 'Data',
      items: [
        AdminShellSection(
          route: Routes.adminUsers,
          label: ru ? 'Пользователи' : 'Users',
          icon: Icons.groups_outlined,
        ),
        AdminShellSection(
          route: Routes.adminProfiles,
          label: ru ? 'Анкеты' : 'Profiles',
          icon: Icons.view_list_outlined,
        ),
        AdminShellSection(
          route: Routes.adminCastings,
          label: ru ? 'Кастинги' : 'Castings',
          icon: Icons.videocam_outlined,
        ),
        AdminShellSection(
          route: Routes.adminSelectionsTable,
          label: ru ? 'Подборки' : 'Selections',
          icon: Icons.folder_copy_outlined,
        ),
        AdminShellSection(
          route: Routes.adminSelection,
          label: ru ? 'Отбор' : 'Selection desk',
          icon: Icons.dashboard_customize_outlined,
          badge: selections,
        ),
      ],
    ),
    AdminShellGroup(
      title: ru ? 'Контроль' : 'Control',
      items: [
        AdminShellSection(
          route: Routes.profileActionAuditAdmin,
          label: ru ? 'Журнал действий' : 'Action log',
          icon: Icons.history_rounded,
        ),
      ],
    ),
  ];
}
