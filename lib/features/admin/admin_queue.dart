part of 'admin_page.dart';

/// Admin tools use the same shell and permissions as the desktop workspace.
class _PhoneQueue extends StatelessWidget {
  const _PhoneQueue();
  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(17, 10, 17, 40),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: const AdminWordmark(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        key: const ValueKey('admin-sections'),
                        style: TextButton.styleFrom(
                          textStyle: AppText.button,
                          foregroundColor: c.ink,
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        icon: const Icon(Icons.grid_view_rounded, size: 18),
                        label: Text(ru ? 'Разделы' : 'Sections'),
                        onPressed: () =>
                            context.push('${Routes.admin}?view=sections'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const _AdminWorkspaceTable(),
                  const AdminSeparateRequests(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _QueueScope { all, critical, mine }

class _QueueControls extends StatelessWidget {
  const _QueueControls({
    required this.search,
    required this.searchOpen,
    required this.onSearch,
    required this.toggleSearch,
    required this.filter,
    required this.changeFilter,
    required this.scope,
    required this.changeScope,
    required this.allCount,
    required this.criticalCount,
    required this.mineCount,
  });
  final TextEditingController search;
  final bool searchOpen;
  final VoidCallback toggleSearch;
  final ValueChanged<String> onSearch;
  final _AdminWorkspaceFilter filter;
  final ValueChanged<_AdminWorkspaceFilter> changeFilter;
  final _QueueScope scope;
  final ValueChanged<_QueueScope> changeScope;
  final int? allCount, criticalCount, mineCount;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final phone = MediaQuery.sizeOf(context).width < kAdminShellWideBreakpoint;
    final types = {
      _AdminWorkspaceFilter.all: ru ? 'Все типы' : 'All types',
      _AdminWorkspaceFilter.profiles: ru ? 'Анкеты' : 'Profiles',
      _AdminWorkspaceFilter.applications: ru
          ? 'Заявки и объединения'
          : 'Requests and merges',
      _AdminWorkspaceFilter.safety: ru ? 'Безопасность' : 'Safety',
    };
    final field = StudioSearchField(
      controller: search,
      onChanged: onSearch,
      hint: ru ? 'Поиск по задачам' : 'Search tasks',
    );
    final byType = PopupMenuButton<_AdminWorkspaceFilter>(
      tooltip: ru ? 'Тип задачи' : 'Task type',
      initialValue: filter,
      onSelected: changeFilter,
      icon: Icon(
        Icons.tune_rounded,
        color: filter == _AdminWorkspaceFilter.all ? c.muted : c.accent,
      ),
      itemBuilder: (_) => [
        for (final entry in types.entries)
          PopupMenuItem(value: entry.key, child: Text(entry.value)),
      ],
    );
    Widget pill(_QueueScope mode, String label, int? count) {
      final selected = scope == mode;
      final text = count == null ? label : '$label  $count';
      return Semantics(
        selected: selected,
        child: TextButton(
          key: ValueKey('queue-${mode.name}'),
          onPressed: () => changeScope(mode),
          style: TextButton.styleFrom(
            foregroundColor: selected ? c.paper : c.ink,
            backgroundColor: selected ? c.action : c.veil,
            minimumSize: const Size(44, 36),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            textStyle: AppText.button.copyWith(fontSize: 13),
            shape: const StadiumBorder(),
          ),
          child: Text(text),
        ),
      );
    }

    final chips = Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        pill(_QueueScope.all, ru ? 'Все' : 'All', allCount),
        pill(_QueueScope.critical, ru ? 'Критично' : 'Critical', criticalCount),
        pill(_QueueScope.mine, ru ? 'Мои' : 'Mine', mineCount),
        if (!phone) byType,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (phone) ...[
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    ru ? 'Рабочий стол' : 'Dashboard',
                    style: AppText.h1.copyWith(
                      fontSize: MediaQuery.sizeOf(context).width < 370
                          ? 24
                          : 30,
                      letterSpacing: -1.1,
                      color: c.ink,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: searchOpen
                    ? (ru ? 'Закрыть поиск' : 'Close search')
                    : (ru ? 'Поиск' : 'Search'),
                icon: Icon(
                  searchOpen ? Icons.close_rounded : Icons.search_rounded,
                  color: c.muted,
                ),
                onPressed: toggleSearch,
              ),
              byType,
            ],
          ),
          if (searchOpen) ...[const SizedBox(height: 8), field],
          const SizedBox(height: 6),
          chips,
        ] else
          Row(
            children: [
              Expanded(child: chips),
              const SizedBox(width: 14),
              SizedBox(width: 290, child: field),
            ],
          ),
        if (filter != _AdminWorkspaceFilter.all)
          Align(
            alignment: Alignment.centerLeft,
            child: InputChip(
              label: Text(types[filter]!),
              onDeleted: () => changeFilter(_AdminWorkspaceFilter.all),
            ),
          ),
      ],
    );
  }
}

class _QueueProblem extends StatelessWidget {
  const _QueueProblem({required this.failed});
  final Map<String, VoidCallback> failed;
  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SettingsCard(
        highlighted: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                ru
                    ? 'Не удалось загрузить: ${failed.keys.join(', ')}'
                    : 'Could not load: ${failed.keys.join(', ')}',
                style: AppText.smallStrong.copyWith(color: c.ink),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(textStyle: AppText.button),
              onPressed: () {
                for (final retry in failed.values) {
                  retry();
                }
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(ru ? 'Повторить' : 'Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminRowsTableV2 extends StatelessWidget {
  const _AdminRowsTableV2({
    required this.rows,
    required this.selected,
    required this.onToggle,
    required this.onOpen,
    required this.showAssignment,
    this.sortKey,
    this.sortAscending = true,
    this.onSort,
  });
  final List<_AdminWorkspaceRow> rows;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final ValueChanged<_AdminWorkspaceRow> onOpen;
  final bool showAssignment;
  final String? sortKey;
  final bool sortAscending;
  final ValueChanged<String>? onSort;

  Widget _check(_AdminWorkspaceRow row, bool ru) => Checkbox(
    key: ValueKey('check-${row.id}'),
    semanticLabel: ru
        ? 'Выбрать: ${row.displayTitle(ru)}'
        : 'Select: ${row.displayTitle(ru)}',
    value: selected.contains(row.id),
    onChanged: (_) => onToggle(row.id),
  );

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    if (MediaQuery.sizeOf(context).width >= kAdminShellWideBreakpoint) {
      return _desktop(context, ru);
    }
    final c = context.studio;
    final normal = <_AdminWorkspaceRow>[];
    final priority = <_AdminWorkspaceRow>[];
    for (final row in rows) {
      (row.isOverdue || row.priorityRank > 1 ? priority : normal).add(row);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in priority)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _mobileTask(context, row, ru, urgent: true),
          ),
        if (normal.isNotEmpty)
          Material(
            color: c.dark ? c.veil : c.paper,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
              side: BorderSide(color: c.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final row in normal) ...[
                  if (row != normal.first)
                    Divider(
                      height: 1,
                      color: c.line,
                      indent: 16,
                      endIndent: 16,
                    ),
                  _mobileTask(context, row, ru, urgent: false),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _mobileTask(
    BuildContext context,
    _AdminWorkspaceRow row,
    bool ru, {
    required bool urgent,
  }) {
    final c = context.studio;
    final tint = Color.alphaBlend(
      c.accent.withValues(alpha: c.dark ? .15 : .075),
      c.canvas,
    );
    final name = row.assignmentLabel;
    final meta = [
      row.kind,
      row.displayStatus(ru),
      if (showAssignment && name.isNotEmpty) name,
      if (!urgent && showAssignment && row.dueAt != null) row.dueLabel(ru),
    ];
    return Material(
      borderRadius: BorderRadius.circular(urgent ? 17 : 0),
      clipBehavior: Clip.antiAlias,
      color: urgent ? tint : Colors.transparent,
      child: InkWell(
        key: ValueKey('task-${row.id}'),
        onTap: () => onOpen(row),
        onLongPress: () => onToggle(row.id),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            0,
            urgent ? 15 : 11,
            12,
            urgent ? 15 : 11,
          ),
          child: Row(
            children: [
              _check(row, ru),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (urgent) ...[
                      Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 16,
                            color: c.accent,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              row.slaLabel(ru),
                              style: AppText.caption.copyWith(
                                color: c.accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      row.displayTitle(ru),
                      style: AppText.bodyStrong.copyWith(
                        fontSize: urgent ? 18 : 15,
                        letterSpacing: -.35,
                        color: c.ink,
                        height: 1.22,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta.join(' · '),
                      style: AppText.caption.copyWith(
                        color: urgent ? c.ink : c.muted,
                      ),
                    ),
                    if (row.displaySubtitle.isNotEmpty ||
                        row.dateText.isNotEmpty)
                      Text(
                        [
                          if (row.displaySubtitle.isNotEmpty)
                            row.displaySubtitle,
                          if (row.dateText.isNotEmpty) row.dateText,
                        ].join(' · '),
                        style: AppText.caption.copyWith(color: c.muted),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              Icon(
                urgent ? Icons.north_east_rounded : Icons.chevron_right_rounded,
                size: 17,
                color: urgent ? c.accent : c.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _desktop(BuildContext context, bool ru) {
    final c = context.studio;
    final normal = AppText.small.copyWith(color: c.muted, fontSize: 13);
    final strong = AppText.smallStrong.copyWith(color: c.ink);
    final columns = [
      const AdminTableCellSpec('', width: 48),
      AdminTableCellSpec(ru ? 'Тип' : 'Type', flex: 14, sortKey: 'kind'),
      AdminTableCellSpec(ru ? 'Название' : 'Title', flex: 19, sortKey: 'title'),
      AdminTableCellSpec(
        ru ? 'Детали' : 'Details',
        flex: 19,
        sortKey: 'details',
      ),
      AdminTableCellSpec(ru ? 'Срок' : 'Due', flex: 15, sortKey: 'sla'),
      AdminTableCellSpec(
        ru ? 'Ответственный' : 'Assignee',
        flex: 16,
        sortKey: 'assignee',
      ),
      AdminTableCellSpec(ru ? 'Статус' : 'Status', flex: 12, sortKey: 'status'),
      AdminTableCellSpec(ru ? 'Дата' : 'Date', width: 67, sortKey: 'date'),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final minimum = 1000.0 * scale.clamp(1.0, 2.0);
        final table = Column(
          children: [
            AdminTableHeaderV2(
              cells: columns,
              sortKey: sortKey,
              sortAscending: sortAscending,
              onSort: onSort,
            ),
            for (final row in rows)
              AdminTableRowV2(
                key: ValueKey('task-${row.id}'),
                selected: selected.contains(row.id),
                onTap: () => onOpen(row),
                last: row == rows.last,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    SizedBox(width: 48, child: _check(row, ru)),
                    columns[1].wrap(Text(row.kind, style: normal)),
                    columns[2].wrap(Text(row.displayTitle(ru), style: strong)),
                    columns[3].wrap(
                      Text(
                        row.displaySubtitle.isEmpty ? '—' : row.displaySubtitle,
                        style: normal,
                      ),
                    ),
                    columns[4].wrap(
                      !showAssignment
                          ? Text('—', style: normal)
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  row.priorityLabel(ru),
                                  style: strong.copyWith(
                                    color: row.priorityRank > 1
                                        ? c.accent
                                        : c.ink,
                                  ),
                                ),
                                Text(
                                  row.dueLabel(ru),
                                  style: AppText.caption.copyWith(
                                    color: row.isOverdue ? c.accent : c.muted,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    columns[5].wrap(
                      Text(
                        !showAssignment || row.assignmentLabel.isEmpty
                            ? '—'
                            : row.assignmentLabel,
                        style: normal,
                      ),
                    ),
                    columns[6].wrap(
                      Text(
                        row.displayStatus(ru),
                        style: normal.copyWith(color: c.ink),
                      ),
                    ),
                    columns[7].wrap(
                      Text(
                        row.dateText.isEmpty ? '—' : row.dateText,
                        style: normal,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
        if (box.maxWidth >= minimum) return table;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          primary: false,
          child: SizedBox(width: minimum, child: table),
        );
      },
    );
  }
}
