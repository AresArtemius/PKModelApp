part of 'admin_support_page.dart';

enum _SupportGroup {
  free,
  mine,
  team;

  String label(bool ru) => switch (this) {
    free => ru ? 'Свободные' : 'Unassigned',
    mine => ru ? 'Мои' : 'Mine',
    team => ru ? 'Команда' : 'Team',
  };

  static _SupportGroup of(_AdminSupportTicket ticket, String admin) {
    if (ticket.assignedTo == null) return free;
    if (admin.isNotEmpty && ticket.assignedTo == admin) return mine;
    return team;
  }
}

_AdminSupportMessage? _latestPublicMessage(Object? rows) {
  if (rows is! List) return null;
  for (final row in rows.whereType<Map<String, dynamic>>()) {
    if (row['is_internal'] != false) continue;
    final message = _AdminSupportMessage.fromMap(row);
    if (message.body.trim().isNotEmpty) return message;
  }
  return null;
}

bool _russian(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ru';

String _time(BuildContext context, DateTime? value) {
  if (value == null) return '';
  final format = MaterialLocalizations.of(context);
  if (!DateUtils.isSameDay(value, DateTime.now())) {
    return format.formatShortDate(value);
  }
  return format.formatTimeOfDay(
    TimeOfDay.fromDateTime(value),
    alwaysUse24HourFormat: true,
  );
}

Widget _supportError(BuildContext context, String title, VoidCallback retry) =>
    StudioListMessage(
      title: title,
      hint: '',
      actionLabel: _russian(context) ? 'Повторить' : 'Retry',
      icon: Icons.cloud_off_outlined,
      onAction: retry,
    );

String _status(String status, bool ru) {
  if (status == 'all') return ru ? 'Все статусы' : 'All statuses';
  if (status == 'bot_answered') return ru ? 'Ответил бот' : 'Bot replied';
  if (ru) return _supportStatus(status, true);
  return switch (status) {
    'queued_for_admin' => 'Awaiting staff',
    'in_progress' => 'In progress',
    'waiting_for_user' => 'Waiting for user',
    'resolved' => 'Resolved',
    'closed' => 'Closed',
    _ => 'New',
  };
}

class _SupportStatus extends StatelessWidget {
  const _SupportStatus(this.value);
  final String value;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final color = switch (value) {
      'resolved' || 'closed' => c.muted,
      'in_progress' => c.success,
      'waiting_for_user' || 'bot_answered' => c.amber,
      _ => c.accent,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 7, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            _status(value, _russian(context)),
            style: AppText.caption.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _SupportInbox extends StatelessWidget {
  const _SupportInbox({
    required this.tickets,
    required this.group,
    required this.selectedId,
    required this.filter,
    required this.onGroup,
    required this.onFilter,
    required this.onOpen,
    required this.admin,
    required this.onRefresh,
    required this.unread,
  });
  final List<_AdminSupportTicket> tickets;
  final _SupportGroup group;
  final String admin, filter;
  final String? selectedId;
  final Map<String, int> unread;
  final ValueChanged<_SupportGroup> onGroup;
  final ValueChanged<String> onFilter;
  final ValueChanged<_AdminSupportTicket> onOpen;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final ru = _russian(context);
    final c = context.studio;
    final grouped = {
      for (final g in _SupportGroup.values) g: <_AdminSupportTicket>[],
    };
    for (final ticket in tickets) {
      grouped[_SupportGroup.of(ticket, admin)]!.add(ticket);
    }
    final shown = grouped[group]!;
    final count = shown.fold(0, (n, t) => n + (unread[t.id] ?? 0));
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: CustomScrollView(
        key: PageStorageKey('support-${group.name}-$filter'),
        primary: false,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    AdminPopupMenuButton<String>(
                      tooltip: ru ? 'Фильтр по статусу' : 'Filter by status',
                      onSelected: onFilter,
                      options: [
                        for (final status in [
                          ..._filterStatuses,
                          'new',
                          'bot_answered',
                        ])
                          AdminMenuOption(
                            value: status,
                            label: _status(status, ru),
                            icon: status == filter ? Icons.check_rounded : null,
                          ),
                      ],
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                _status(filter, ru),
                                style: AppText.smallStrong.copyWith(
                                  color: c.ink,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.expand_more_rounded,
                              color: c.ink,
                              size: 19,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Text(
                      ru ? 'Непрочитанных: $count' : 'Unread: $count',
                      style: AppText.caption.copyWith(color: c.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _GroupTabs(
                  active: group,
                  onGroup: onGroup,
                  counts: grouped.map(
                    (key, value) => MapEntry(key, value.length),
                  ),
                ),
                // The counters above cover only what is loaded. At the limit
                // the oldest tickets are left out, so say it.
                if (tickets.length >= _ticketLimit)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      filter == 'all'
                          ? (ru
                                ? 'Загружено $_ticketLimit обращений, это не все: давние не показаны. Чтобы увидеть их, выберите статус.'
                                : '$_ticketLimit requests loaded, not all of them: the oldest are left out. Pick a status to see them.')
                          : (ru
                                ? 'Загружено $_ticketLimit обращений с этим статусом, это не все: давние не показаны.'
                                : '$_ticketLimit requests with this status loaded, not all of them: the oldest are left out.'),
                      key: const ValueKey('inbox-partial'),
                      style: AppText.caption.copyWith(color: c.muted),
                    ),
                  ),
                const SizedBox(height: 14),
              ],
            ),
          ),
          if (shown.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.inbox_outlined, color: c.muted, size: 30),
                      const SizedBox(height: 10),
                      Text(
                        ru
                            ? 'Здесь пока нет обращений'
                            : 'No requests here yet',
                        textAlign: TextAlign.center,
                        style: AppText.smallStrong.copyWith(color: c.muted),
                      ),
                      if (filter != 'all')
                        TextButton(
                          onPressed: () => onFilter('all'),
                          child: Text(ru ? 'Все статусы' : 'All statuses'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final t = shown[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _SupportCard(
                  ticket: t,
                  selected: t.id == selectedId,
                  unread: unread[t.id] ?? 0,
                  onTap: () => onOpen(t),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _GroupTabs extends StatelessWidget {
  const _GroupTabs({
    required this.active,
    required this.onGroup,
    required this.counts,
  });
  final _SupportGroup active;
  final ValueChanged<_SupportGroup> onGroup;
  final Map<_SupportGroup, int> counts;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = _russian(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.veil,
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final large =
              MediaQuery.textScalerOf(context).scale(296) > box.maxWidth;
          Widget tab(_SupportGroup g) {
            final selected = active == g;
            return Semantics(
              selected: selected,
              button: true,
              child: Material(
                color: selected ? c.paper : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                child: InkWell(
                  key: ValueKey('inbox-${g.name}'),
                  onTap: () => onGroup(g),
                  borderRadius: BorderRadius.circular(11),
                  child: Container(
                    alignment: Alignment.center,
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 5,
                    ),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: g.label(ru)),
                          TextSpan(
                            text: '  ${counts[g]}',
                            style: TextStyle(color: c.accent),
                          ),
                        ],
                      ),
                      textAlign: TextAlign.center,
                      style: AppText.smallStrong.copyWith(
                        fontSize: 13,
                        color: selected ? c.ink : c.muted,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          if (large) {
            return Column(
              children: [for (final g in _SupportGroup.values) tab(g)],
            );
          }
          return Row(
            children: [
              Expanded(flex: 14, child: tab(_SupportGroup.free)),
              Expanded(flex: 9, child: tab(_SupportGroup.mine)),
              Expanded(flex: 12, child: tab(_SupportGroup.team)),
            ],
          );
        },
      ),
    );
  }
}

class _SupportCard extends StatelessWidget {
  const _SupportCard({
    required this.ticket,
    required this.selected,
    required this.unread,
    required this.onTap,
  });
  final _AdminSupportTicket ticket;
  final bool selected;
  final int unread;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = _russian(context);
    final preview = ticket.preview;
    final time = _time(context, ticket.updated);
    final note = preview?.body.trim().replaceAll(RegExp(r'\s+'), ' ');
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: c.dark ? c.veil : c.paper,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: selected ? c.accent : c.line,
            width: selected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(17),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _SupportStatus(ticket.status),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (ticket.priority == 'urgent' ||
                            ticket.priority == 'high')
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: Icon(
                              Icons.flag_rounded,
                              size: 16,
                              color: ticket.priority == 'urgent'
                                  ? c.accent
                                  : c.amber,
                              semanticLabel: ticket.priority == 'urgent'
                                  ? (ru ? 'Срочно' : 'Urgent')
                                  : (ru
                                        ? 'Высокий приоритет'
                                        : 'High priority'),
                            ),
                          ),
                        if (unread > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              vertical: 2,
                              horizontal: 6,
                            ),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: c.accent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              '$unread',
                              style: AppText.caption.copyWith(
                                color: c.paper,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (time.isNotEmpty)
                          Flexible(
                            child: Text(
                              time,
                              style: AppText.caption.copyWith(color: c.muted),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  ticket.subject,
                  style: AppText.h2.copyWith(
                    fontSize: 18,
                    color: c.ink,
                    letterSpacing: -.35,
                  ),
                ),
                if (note != null) ...[
                  const SizedBox(height: 7),
                  Text(
                    preview?.authorKind == 'admin'
                        ? (ru ? 'Поддержка: $note' : 'Support: $note')
                        : note,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.small.copyWith(color: c.muted),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${_channelLabel(ticket.channel, ru)} · ${_categoryLabel(ticket.category, ru)}',
                      style: AppText.caption.copyWith(color: c.muted),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          selected
                              ? (ru ? 'Открыто' : 'Selected')
                              : (ru ? 'Открыть' : 'Open'),
                          style: AppText.smallStrong.copyWith(
                            color: c.accent,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          selected
                              ? Icons.check_rounded
                              : Icons.north_east_rounded,
                          size: 16,
                          color: c.accent,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
