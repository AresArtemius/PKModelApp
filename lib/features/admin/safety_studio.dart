part of 'safety_admin_page.dart';

String _suspendLabel(ModerationCase item, bool ru) {
  if (item.first.contentRemoved) {
    return ru
        ? 'Закрыть жалобы и заблокировать автора'
        : 'Close reports and suspend author';
  }
  if (item.kind == 'profile') {
    return ru
        ? 'Снять анкету и заблокировать автора'
        : 'Unpublish profile and suspend author';
  }
  if (item.kind == 'account') {
    return ru ? 'Заблокировать аккаунт' : 'Suspend account';
  }
  return ru ? 'Удалить и заблокировать автора' : 'Delete and suspend author';
}

String _outcome(ModerationCase item, bool ru) {
  if (item.allDismissed) return ru ? 'Нарушения нет' : 'No violation';
  if (item.first.contentRemoved) return _removedState(item.kind, ru);
  return ru ? 'Рассмотрено' : 'Resolved';
}

extension _StudioSafety on _SafetyAdminPageState {
  // Only a local stale-view guard; the RPC remains responsible for concurrency.
  bool _caseUnchanged(ModerationCase item) {
    if (!adminV2) return true;
    final data = ref.read(moderationReportsProvider);
    final current = data.asData?.value
        ?.where(
          (r) =>
              r.kind == item.kind &&
              r.targetId == item.targetId &&
              r.isOpen == item.isOpen,
        )
        .toList();
    if (!data.isLoading &&
        !data.hasError &&
        current != null &&
        current.length == item.reports.length &&
        current.every((r) => item.reports.contains(r))) {
      return true;
    }
    _toast(
      _ru
          ? 'Данные изменились. Проверьте жалобы ещё раз.'
          : 'Reports changed. Review them again.',
    );
    return false;
  }

  Widget _studioPage() {
    final ru = _ru;
    final data = ref.watch(moderationReportsProvider);
    final personal = ref.watch(moderationBlocksProvider);
    final admin = ref.watch(moderationSuspensionsProvider);
    final open = _tab == 'open';
    final access = _tab == 'blocks';
    final split = MediaQuery.sizeOf(context).width >= 900;
    final rows = data.asData?.value;
    // Partition before grouping: a previous decision on the same material
    // must not change the new case's reasons, reports or deadline.
    final cases = _groupCases([
      if (rows != null)
        for (final row in rows)
          if (row.isOpen == open) row,
    ]);
    final id = _selectedReport;
    final index = id == null
        ? 0
        : cases.indexWhere(
            (c) => c.reports.any((r) => (r.reportTable, r.reportId) == id),
          );
    void back() => _navigate(_tab);
    void reload() => ref.invalidate(moderationReportsProvider);
    Widget message(String title, {bool error = false, VoidCallback? other}) =>
        StudioListMessage(
          title: title,
          hint: '',
          icon: error ? Icons.cloud_off_outlined : Icons.inbox_outlined,
          actionLabel: other != null
              ? (ru ? 'К списку' : 'Back to list')
              : error
              ? (ru ? 'Повторить' : 'Retry')
              : (ru ? 'Обновить' : 'Refresh'),
          onAction: other ?? reload,
        );
    Widget body;
    if (access) {
      body = _accessLists(personal, admin, split);
    } else if (data.isLoading && (data.hasError || rows == null)) {
      // The first load, or a retry after a failure: while the request is on
      // its way the old failure is not shown, so «Повторить» visibly works.
      body = const Center(child: CircularProgressIndicator());
    } else if (data.hasError || rows == null) {
      body = message(
        ru ? 'Не удалось загрузить жалобы' : 'Could not load reports',
        error: true,
      );
    } else if (index < 0) {
      body = message(
        ru ? 'Жалоба больше не в этом списке' : 'Report no longer in this list',
        other: back,
      );
    } else if (cases.isEmpty) {
      body = message(
        open
            ? (ru ? 'Новых жалоб нет' : 'No new reports')
            : (ru ? 'Решённых жалоб пока нет' : 'Nothing resolved yet'),
      );
    } else {
      final current = cases[index];
      final total = cases.fold<int>(0, (n, c) => n + c.reports.length);
      final heading = ru
          ? '${cases.length} ${_plural(cases.length, "дело", "дела", "дел")} · ${_reportsCount(total, true)}'
          : '${cases.length} ${cases.length == 1 ? "case" : "cases"} · ${_reportsCount(total, false)}';
      void select(int i) => _navigate(_tab, cases[i]);
      final queue = ListView.separated(
        key: PageStorageKey('safety-$_tab'),
        primary: false,
        padding: const EdgeInsets.only(bottom: 18),
        itemCount: cases.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) => i == 0
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      _hint(context, heading),
                      _hint(
                        context,
                        open
                            ? (ru ? 'Сначала срочные' : 'Most urgent first')
                            : (ru ? 'Сначала новые' : 'Newest first'),
                      ),
                    ],
                  ),
                  if (rows.length >= _reportLimit)
                    _hint(
                      context,
                      ru
                          ? 'Загружено $_reportLimit жалоб, это не все. Решение охватит все открытые жалобы на материал.'
                          : '$_reportLimit reports loaded, not all of them. Decisions apply to all open reports for the item.',
                    ),
                ],
              )
            : _casePreview(
                cases[i - 1],
                split && index == i - 1,
                () => select(i - 1),
              ),
      );

      final detail = _caseDetail(current, rows.length >= _reportLimit);
      if (!split && id != null) {
        return BackButtonListener(
          onBackButtonPressed: () async {
            if (ModalRoute.isCurrentOf(context) != true) return false;
            back();
            return true;
          },
          child: Scaffold(
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: _busy ? null : back,
                                  icon: const Icon(
                                    Icons.arrow_back_rounded,
                                    size: 18,
                                  ),
                                  label: Text(ru ? 'К списку' : 'Back to list'),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: ru ? 'Предыдущее дело' : 'Previous case',
                              icon: const Icon(Icons.chevron_left_rounded),
                              onPressed: _busy || index == 0
                                  ? null
                                  : () => select(index - 1),
                            ),
                            Text(
                              ru
                                  ? '${index + 1} из ${cases.length}'
                                  : '${index + 1} of ${cases.length}',
                              style: AppText.smallStrong.copyWith(
                                color: context.studio.ink,
                              ),
                            ),
                            IconButton(
                              tooltip: ru ? 'Следующее дело' : 'Next case',
                              icon: const Icon(Icons.chevron_right_rounded),
                              onPressed: _busy || index + 1 >= cases.length
                                  ? null
                                  : () => select(index + 1),
                            ),
                          ],
                        ),
                        Expanded(child: detail),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      body = split
          ? LayoutBuilder(
              builder: (_, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: (box.maxWidth * .40).clamp(300.0, 430.0),
                    child: queue,
                  ),
                  VerticalDivider(
                    width: 36,
                    thickness: 1,
                    color: context.studio.line,
                  ),
                  Expanded(child: detail),
                ],
              ),
            )
          : queue;
    }
    return AdminPageScaffold(
      title: ru ? 'Безопасность' : 'Safety',
      onBack: () => context.go(Routes.admin),
      children: [
        Align(
          alignment: split ? Alignment.centerLeft : Alignment.center,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: split ? 460 : 620),
            child: _SafetyTabs(active: _tab, onSelect: _navigate, ru: ru),
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: split
              ? body
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: body,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _casePreview(ModerationCase item, bool selected, VoidCallback onTap) {
    final c = context.studio;
    final ru = _ru;
    final f = item.first;
    final reason = adminReportReasonLabel(item.reasons.first.key, ru);
    final extra = item.reasons
        .skip(1)
        .map((e) => adminReportReasonLabel(e.key, ru))
        .join(', ');
    return _SafetyCard(
      selected: selected,
      onTap: _busy ? null : onTap,
      key: ValueKey('case-${item.kind}-${item.targetId}'),
      children: [
        _CaseMeta(item, ru),
        const SizedBox(height: 10),
        Text(
          reason,
          style: AppText.h2.copyWith(
            fontSize: 18,
            letterSpacing: -.35,
            color: c.ink,
          ),
        ),
        if (extra.isNotEmpty) _hint(context, extra),
        const SizedBox(height: 6),
        _hint(context, _byline(f, ru)),
        Divider(height: 22, color: c.line),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _hint(
              context,
              adminDateV2(item.isOpen ? item.oldestOpen : item.latest),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    selected
                        ? (ru ? 'Открыто' : 'Selected')
                        : item.isOpen
                        ? (ru ? 'Разобрать' : 'Review')
                        : (ru ? 'Подробнее' : 'Details'),
                    style: AppText.smallStrong.copyWith(color: c.accent),
                  ),
                ),
                const SizedBox(width: 5),
                Icon(
                  selected ? Icons.check_rounded : Icons.arrow_forward_rounded,
                  size: 16,
                  color: c.accent,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _caseDetail(ModerationCase item, bool partial) {
    final c = context.studio;
    final ru = _ru;
    final f = item.first;
    final canOpen = item.kind == 'comment'
        ? item.postId.isNotEmpty
        : !f.contentRemoved && item.targetId.isNotEmpty;
    final photo = f.contentImage;
    final label = ru ? 'Открыть анкету' : 'Open profile';
    final group = (_tab, item.kind, item.targetId);
    final expanded = _expandedNotes == group;
    final all = item.isOpen ? item.reports.reversed : item.reports;
    final notes = expanded ? all : all.take(1);
    return SingleChildScrollView(
      primary: false,
      key: ValueKey('detail-${item.kind}-${item.targetId}-$_tab'),
      padding: const EdgeInsets.only(bottom: 18),
      child: _SafetyCard(
        children: [
          _CaseMeta(item, ru),
          const SizedBox(height: 12),
          Text(
            f.authorName.isEmpty ? _noName(f, ru) : f.authorName,
            style: AppText.h2.copyWith(
              color: c.ink,
              letterSpacing: -.55,
              fontSize: 21,
            ),
          ),
          if (f.authorTag.isNotEmpty) _hint(context, '@${f.authorTag}'),
          if (f.authorSuspended)
            _hint(
              context,
              item.kind == 'account'
                  ? (ru
                        ? 'Аккаунт заблокирован администрацией'
                        : 'Account suspended by admins')
                  : (ru
                        ? 'Автор заблокирован администрацией'
                        : 'Author suspended by admins'),
            ),
          if (f.contentRemoved) _hint(context, _removedState(item.kind, ru)),
          if (photo.isNotEmpty || f.contentText.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photo.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: CachedNetworkImage(
                        imageUrl: photo,
                        fit: BoxFit.cover,
                        width: 64,
                        height: 76,
                        errorWidget: (_, _, _) =>
                            Icon(Icons.broken_image_outlined, color: c.muted),
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    f.contentText,
                    style: AppText.body.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ],
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 4,
                  children: [
                    if (canOpen)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: () => _openContent(item),
                        child: Text(switch (item.kind) {
                          'profile' => label,
                          'account' => ru ? 'Открыть аккаунт' : 'Open account',
                          _ => ru ? 'Открыть пост' : 'Open post',
                        }),
                      ),
                    // For a report on an account the button above already
                    // opens that account.
                    if (f.authorId.isNotEmpty && item.kind != 'account')
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: () => _openAccount(f.authorId, f.authorTag),
                        child: Text(ru ? 'Аккаунт автора' : 'Author account'),
                      ),
                  ],
                ),
              ),
              AdminPopupMenuButton<String>(
                tooltip: ru ? 'Ещё' : 'More',
                options: [
                  AdminMenuOption(
                    value: 'delete',
                    label: ru
                        ? 'Удалить жалобы (тест или ошибка)'
                        : 'Delete reports (test or mistake)',
                    icon: Icons.delete_outline_rounded,
                    destructive: true,
                    enabled: !_busy,
                  ),
                ],
                onSelected: (_) {
                  if (!_busy) _deleteReports(item);
                },
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.more_horiz_rounded, color: c.muted),
                ),
              ),
            ],
          ),
          Divider(color: c.line, height: 22),
          Text(
            ru ? 'Обращения' : 'Reports',
            style: AppText.bodyStrong.copyWith(color: c.ink),
          ),
          if (partial && item.isOpen)
            _hint(
              context,
              ru
                  ? 'Список может быть неполным. Решение затронет все открытые жалобы на этот материал.'
                  : 'Some reports may be missing. Decisions affect all open reports for this item.',
            ),
          for (final r in notes) ...[
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  r.reporterName.isEmpty
                      ? (ru ? 'Пользователь' : 'User')
                      : r.reporterName,
                  style: AppText.smallStrong.copyWith(color: c.ink),
                ),
                _hint(context, adminDateV2(r.createdAt)),
              ],
            ),
            _hint(context, adminReportReasonLabel(r.reason, ru)),
            if (r.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(r.note, style: AppText.body.copyWith(color: c.ink)),
              ),
            if (!identical(r, notes.last)) Divider(height: 16, color: c.line),
          ],

          if (item.reports.length > 1)
            TextButton.icon(
              key: const ValueKey('all-notes'),
              onPressed: () => _toggleNotes(group),
              icon: Icon(
                expanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                color: c.accent,
              ),
              label: Text(
                expanded
                    ? (ru ? 'Свернуть обращения' : 'Collapse reports')
                    : (ru
                          ? 'Все обращения · ${item.reports.length}'
                          : 'All reports · ${item.reports.length}'),
                style: AppText.smallStrong.copyWith(color: c.accent),
              ),
            ),
          const SizedBox(height: 16),
          if (item.isOpen)
            FilledButton(
              key: const ValueKey('choose-decision'),
              onPressed: _busy || item.targetId.isEmpty
                  ? null
                  : () => _choose(item),
              child: Text(
                ru ? 'Перейти к решению' : 'Review decision',
                textAlign: TextAlign.center,
              ),
            )
          else if (f.authorSuspended && f.authorId.isNotEmpty)
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _unsuspend(userId: f.authorId, name: f.authorName),
              child: Text(
                ru
                    ? (item.kind == 'account'
                          ? 'Разблокировать аккаунт'
                          : 'Разблокировать автора')
                    : 'Lift suspension',
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _choose(ModerationCase item) async {
    final ru = _ru;
    final f = item.first;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final c = ctx.studio;
        Widget option(String value, String label) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: OutlinedButton(
            key: ValueKey('decision-$value'),
            onPressed: () {
              if (ModalRoute.isCurrentOf(ctx) == true) {
                Navigator.pop(ctx, value);
              }
            },
            child: Text(
              label,
              style: AppText.smallStrong.copyWith(
                color: value == 'dismiss' ? c.ink : c.accent,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        );
        return Dialog(
          insetPadding: const EdgeInsets.all(14),
          backgroundColor: c.paper,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    ru ? 'Решение' : 'Decision',
                    style: AppText.h2.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: 10),
                  _CaseMeta(item, ru),
                  const SizedBox(height: 8),
                  Text(
                    _byline(f, ru),
                    style: AppText.bodyStrong.copyWith(color: c.ink),
                  ),
                  _hint(
                    ctx,
                    item.kind == 'account'
                        ? (ru
                              ? 'Решение затронет все открытые жалобы на этот аккаунт.'
                              : 'Applies to all open reports on this account.')
                        : (ru
                              ? 'Решение затронет все открытые жалобы на этот материал.'
                              : 'Applies to all open reports for this item.'),
                  ),
                  if (!f.contentRemoved)
                    option('dismiss', ru ? 'Нарушения нет' : 'No violation'),
                  option(
                    'remove',
                    f.contentRemoved
                        ? (ru ? 'Закрыть жалобы' : 'Close reports')
                        : _removeLabel(item.kind, ru),
                  ),
                  if (f.authorId.isNotEmpty && !f.authorSuspended)
                    option('remove_and_suspend', _suspendLabel(item, ru)),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(ru ? 'Назад' : 'Back'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (result != null && mounted && !_busy && _caseUnchanged(item)) {
      await _decide(item, result);
    }
  }

  Widget _accessLists(
    AsyncValue<List<Map<String, dynamic>>> personal,
    AsyncValue<List<Map<String, dynamic>>> admins,
    bool split,
  ) {
    final ru = _ru;
    final c = context.studio;
    List<Widget> section(bool admin) {
      final data = admin ? admins : personal;
      void retry() {
        if (admin) {
          ref.invalidate(moderationSuspensionsProvider);
        } else {
          ref.invalidate(moderationBlocksProvider);
        }
      }

      final rows = data.asData?.value;
      final label = admin
          ? (ru ? 'Администрация' : 'Admin suspensions')
          : (ru ? 'Личные' : 'User blocks');
      return [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                rows == null ? label : '$label · ${rows.length}',
                style: AppText.bodyStrong.copyWith(color: c.ink),
              ),
              const SizedBox(height: 8),
              // During a retry the old failure gives way to the progress bar.
              if (data.hasError && !data.isLoading)
                _SafetyCard(
                  children: [
                    _hint(
                      context,
                      ru
                          ? 'Не удалось загрузить блокировки'
                          : 'Could not load blocks',
                    ),
                    TextButton(
                      onPressed: retry,
                      child: Text(ru ? 'Повторить' : 'Retry'),
                    ),
                  ],
                )
              else if (rows == null)
                const LinearProgressIndicator()
              else if (rows.isEmpty)
                _SafetyCard(
                  children: [
                    _hint(
                      context,
                      admin
                          ? (ru
                                ? 'Заблокированных аккаунтов нет'
                                : 'No suspended accounts')
                          : (ru
                                ? 'Пользователи пока никого не блокировали'
                                : 'No user blocks'),
                    ),
                    TextButton(
                      onPressed: retry,
                      child: Text(ru ? 'Обновить' : 'Refresh'),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (rows != null && !data.hasError)
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _accessCard(rows[i], admin),
            ),
          ),
      ];
    }

    if (split) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final admin in [false, true]) ...[
            if (admin) const SizedBox(width: 20),
            Expanded(
              child: CustomScrollView(primary: false, slivers: section(admin)),
            ),
          ],
        ],
      );
    }
    return CustomScrollView(
      primary: false,
      slivers: [
        ...section(false),
        const SliverToBoxAdapter(child: SizedBox(height: 14)),
        ...section(true),
      ],
    );
  }

  Widget _accessCard(Map<String, dynamic> row, bool admin) {
    final ru = _ru;
    final c = context.studio;
    String s(String key) => (row[key] ?? '').toString().trim();
    final uid = s(admin ? 'user_id' : 'blocked_id');
    final name = s(admin ? 'full_name' : 'blocked_name');
    final tag = s(admin ? 'account_tag' : 'blocked_tag');
    final who = name.isNotEmpty
        ? name
        : s('email').isNotEmpty
        ? s('email')
        : (ru ? 'Аккаунт' : 'Account');
    final blocker = s('blocker_name');
    final suspended = row['blocked_suspended'] == true;
    return _SafetyCard(
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 10,
          runSpacing: 5,
          children: [
            Text(
              admin
                  ? (ru ? 'Вход ограничен' : 'Sign-in disabled')
                  : (ru ? 'Личная блокировка' : 'Personal block'),
              style: AppText.smallStrong.copyWith(color: c.accent),
            ),
            _hint(
              context,
              adminDateV2(DateTime.tryParse(s('created_at'))?.toLocal()),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (!admin) ...[
          Text(
            blocker.isEmpty ? (ru ? 'Пользователь' : 'User') : blocker,
            style: AppText.bodyStrong.copyWith(color: c.ink),
          ),
          _hint(
            context,
            ru ? 'Заблокировал для себя' : 'Blocked for themselves',
          ),
          const SizedBox(height: 6),
        ],
        Text(
          who,
          style: AppText.h2.copyWith(
            color: c.ink,
            fontSize: 18,
            letterSpacing: -.35,
          ),
        ),
        if (tag.isNotEmpty) _hint(context, '@$tag'),
        if (admin && name.isNotEmpty && s('email').isNotEmpty)
          _hint(context, s('email')),
        if (admin && s('reason').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              s('reason'),
              style: AppText.body.copyWith(color: c.ink),
            ),
          ),
        if (!admin)
          _hint(
            context,
            suspended
                ? (ru
                      ? 'Вход также ограничен администрацией'
                      : 'Also suspended by admins')
                : (ru
                      ? 'Личная блокировка не ограничивает вход.'
                      : 'A personal block does not prevent sign-in.'),
          ),
        if (uid.isNotEmpty) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _openAccount(uid, tag),
            child: Text(
              ru ? 'Открыть аккаунт' : 'Open account',
              textAlign: TextAlign.center,
            ),
          ),
          if (admin || !suspended) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: _busy
                  ? null
                  : admin
                  ? () => _unsuspend(userId: uid, name: who)
                  : () => _suspend(
                      userId: uid,
                      name: who,
                      reason: ru
                          ? 'Проверка после блокировки пользователем'
                          : 'Review after a user block',
                    ),
              child: Text(
                admin
                    ? (ru ? 'Разблокировать' : 'Lift suspension')
                    : (ru ? 'Ограничить вход в приложение' : 'Suspend account'),
                style: AppText.smallStrong.copyWith(color: c.accent),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

// A report on an account has no author: the name is the account's own.
String _noName(ModerationReport f, bool ru) => f.kind == 'account'
    ? (ru ? 'Аккаунт без имени' : 'Unnamed account')
    : (ru ? 'Автор неизвестен' : 'Unknown author');
String _byline(ModerationReport f, bool ru) => [
  f.authorName.isEmpty ? _noName(f, ru) : f.authorName,
  if (f.authorTag.isNotEmpty) '@${f.authorTag}',
].join(' · ');
Widget _hint(BuildContext context, String text) => Text(
  text,
  style: AppText.small.copyWith(color: context.studio.muted, fontSize: 13),
);

class _SafetyCard extends StatelessWidget {
  const _SafetyCard({
    super.key,
    required this.children,
    this.selected = false,
    this.onTap,
  });
  final List<Widget> children;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final child = Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
    return Material(
      color: c.dark ? c.veil : c.paper,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: selected ? c.accent : c.line),
      ),
      child: onTap == null
          ? child
          : Semantics(
              selected: selected,
              button: true,
              child: InkWell(onTap: onTap, child: child),
            ),
    );
  }
}

// A single clock for the visible cases. Updating a deadline must not
// refetch the queue or invalidate a decision the admin is confirming.
final _minuteTick = Provider.autoDispose((ref) {
  final tick = Timer(const Duration(minutes: 1), ref.invalidateSelf);
  ref.onDispose(tick.cancel);
  return DateTime.now();
});

class _CaseMeta extends ConsumerWidget {
  const _CaseMeta(this.item, this.ru);
  final ModerationCase item;
  final bool ru;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.studio;
    final since = item.oldestOpen;
    final left = since
        ?.add(const Duration(hours: 24))
        .difference(ref.watch(_minuteTick));
    final overdue = left?.isNegative ?? false;
    final minutes = left == null
        ? 0
        : (left.inSeconds.abs() / 60).ceil().clamp(1, 99999999);
    final time = minutes < 60
        ? (ru ? '$minutes мин' : '$minutes min')
        : (ru ? '${minutes ~/ 60} ч' : '${minutes ~/ 60} h');
    final status = !item.isOpen
        ? _outcome(item, ru)
        : left == null
        ? (ru ? 'Срок неизвестен' : 'No deadline')
        : overdue
        ? (ru ? 'Просрочено на $time' : '$time overdue')
        : (ru ? 'Осталось $time' : '$time left');
    final color = overdue
        ? c.accent
        : item.isOpen && minutes <= 360 && left != null
        ? c.amber
        : c.muted;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Text(
          '${_kindLabel(item.kind, ru)} · ${_reportsCount(item.reports.length, ru)}',
          style: AppText.smallStrong.copyWith(color: c.accent, fontSize: 13),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: color.withValues(alpha: c.dark ? .13 : .08),
          ),
          child: Text(
            status,
            style: AppText.caption.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _SafetyTabs extends StatelessWidget {
  const _SafetyTabs({
    required this.active,
    required this.onSelect,
    required this.ru,
  });
  final bool ru;
  final String active;
  final ValueChanged<String> onSelect;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final entries = {
      'open': ru ? 'В работе' : 'Open',
      'done': ru ? 'Решённые' : 'Resolved',
      'blocks': ru ? 'Блокировки' : 'Blocks',
    };
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.veil,
        borderRadius: BorderRadius.circular(15),
      ),
      child: LayoutBuilder(
        builder: (_, box) {
          final large =
              MediaQuery.textScalerOf(context).scale(296) > box.maxWidth;
          Widget tab(String id) {
            final selected = active == id;
            return Semantics(
              selected: selected,
              button: true,
              child: Material(
                color: selected ? c.ink : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                child: InkWell(
                  key: ValueKey('safety-$id'),
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => onSelect(id),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 2,
                    ),
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Text(
                      entries[id]!,
                      style: AppText.smallStrong.copyWith(
                        fontSize: 13,
                        color: selected ? c.paper : c.muted,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            );
          }

          if (large) {
            return Column(children: [tab('open'), tab('done'), tab('blocks')]);
          }
          return Row(
            children: [
              for (final k in entries.keys)
                Expanded(flex: k == 'blocks' ? 12 : 10, child: tab(k)),
            ],
          );
        },
      ),
    );
  }
}
