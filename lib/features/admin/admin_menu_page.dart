import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/admin_dashboard_counts_provider.dart';
import '../../core/router.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../support/support_unread_provider.dart';
import 'admin_shell_v2.dart';
import 'selection_providers.dart';

/// Menu and queue shortcuts share counts and the same route definitions.
List<AdminShellGroup> _groups(BuildContext context, WidgetRef ref) {
  return adminShellGroups(
    context,
    counts:
        ref.watch(adminDashboardCountsProvider).valueOrNull ??
        const AdminDashboardCounts(),
    selections: ref.watch(adminSelectionCountProvider).valueOrNull ?? 0,
    support: ref.watch(supportUnreadTotalProvider),
  );
}

class AdminMenuPage extends ConsumerWidget {
  const AdminMenuPage({
    super.key,
    required this.onCreateCasting,
    required this.onExit,
  });

  final VoidCallback onCreateCasting;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    return SettingsPageV2(
      title: ru ? 'Разделы' : 'Sections',
      backLabel: ru ? 'Рабочий стол' : 'Dashboard',
      onBack: () => context.go(Routes.admin),
      actions: [
        IconButton(
          tooltip: ru ? 'Создать кастинг' : 'Create casting',
          onPressed: onCreateCasting,
          icon: Icon(Icons.add_rounded, color: c.ink),
        ),
        IconButton(
          tooltip: ru ? 'Выйти' : 'Sign out',
          onPressed: onExit,
          icon: Icon(Icons.logout_rounded, color: c.muted),
        ),
      ],
      children: [
        for (final group in _groups(context, ref))
          if (!group.items.any((item) => item.route == Routes.admin))
            _Links(title: group.title, items: group.items),
      ],
    );
  }
}

class AdminSeparateRequests extends ConsumerWidget {
  const AdminSeparateRequests({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final links = _groups(context, ref).expand((group) => group.items);
    return _Links(
      title: ru ? 'Отдельные запросы' : 'Separate requests',
      items: [
        for (final route in [
          Routes.profileSlotRequestsAdmin,
          Routes.adminSupport,
        ])
          links.firstWhere((item) => item.route == route),
      ],
    );
  }
}

class _Links extends StatelessWidget {
  const _Links({required this.title, required this.items});
  final String title;
  final List<AdminShellSection> items;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final compact =
        MediaQuery.sizeOf(context).width <
        290 * MediaQuery.textScalerOf(context).scale(15) / 15;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 18, 0, 8),
          child: Text(
            title.toUpperCase(),
            style: AppText.label.copyWith(color: c.muted),
          ),
        ),
        Material(
          color: c.dark ? c.veil : c.paper,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: c.line),
            borderRadius: BorderRadius.circular(17),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              children: [
                for (final item in items)
                  SettingsListRow(
                    title: item.label,
                    last: item == items.last,
                    leading: compact
                        ? null
                        : Icon(item.icon, size: 20, color: c.muted),
                    trailing: item.badge > 0
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AdminCountBadge(count: item.badge),
                              if (!compact) const SizedBox(width: 8),
                              if (!compact)
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                  color: c.muted,
                                ),
                            ],
                          )
                        : null,
                    onTap: () => context.push(item.route),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
