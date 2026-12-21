import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/admin_action_log_service.dart';
import '../../core/auth_providers.dart';
import '../../core/profile_action_log_service.dart';
import '../../core/roles_provider.dart';
import '../../core/router.dart';
import '../../core/supabase_provider.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import 'admin_shell_v2.dart';
import 'audit_log.dart';
import 'audit_studio.dart';

Future<List<T>?> _readSource<T>(Future<List<T>?> request) async {
  try {
    return await request;
  } on Exception {
    // As with an unavailable table, keep the other source usable.
    return null;
  }
}

final _auditProvider = FutureProvider.autoDispose.family<AuditLogData, String>((
  ref,
  userId,
) async {
  final sb = ref.watch(supabaseProvider);
  final (profiles, admin) = await (
    _readSource(ProfileActionLogService(sb).fetchAdminLogs(limit: auditLimit)),
    _readSource(AdminActionLogService(sb).fetch(limit: auditLimit)),
  ).wait;
  return AuditLogData(profileLogs: profiles, adminLogs: admin);
});

bool _allowed(AsyncValue<bool> role) =>
    !role.isLoading && !role.hasError && role.asData?.value == true;

class ProfileActionAuditPage extends ConsumerWidget {
  const ProfileActionAuditPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final id = ref.watch(currentUserIdProvider);
    final role = ref.watch(isAdminProvider);
    final c = context.studio;
    return AdminPageScaffold(
      title: ru ? 'Журнал действий' : 'Action log',
      backgroundColor: c.canvas,
      onBack: () => context.go(Routes.admin),
      children: [
        Expanded(
          child: role.isLoading
              ? const Center(child: CircularProgressIndicator())
              : id == null || !_allowed(role)
              ? Center(
                  child: Text(
                    ru ? 'Только для админа' : 'Admin only',
                    style: AppText.bodyStrong.copyWith(color: c.muted),
                  ),
                )
              : _Journal(key: ValueKey(id), userId: id, ru: ru),
        ),
      ],
    );
  }
}

class _Journal extends ConsumerStatefulWidget {
  const _Journal({super.key, required this.userId, required this.ru});
  final String userId;
  final bool ru;
  @override
  ConsumerState<_Journal> createState() => _JournalState();
}

class _JournalState extends ConsumerState<_Journal> {
  bool get ru => widget.ru;
  final _query = TextEditingController();
  final _actor = TextEditingController();
  final _profile = TextEditingController();
  final _list = ScrollController();
  AuditLogScope _scope = AuditLogScope.all;
  ProfileActionLogType _type = ProfileActionLogType.all;
  DateTime? _from, _to;
  String _selectedId = '';
  final _selectedAuditIds = <String>{};
  bool _picking = false, _expanded = false, _isDeletingSelectedAudit = false;
  bool get _advanced =>
      _actor.text.isNotEmpty ||
      _profile.text.isNotEmpty ||
      _from != null ||
      _to != null ||
      _type != ProfileActionLogType.all;
  bool get _hasFilters =>
      _advanced || _query.text.isNotEmpty || _scope != AuditLogScope.all;
  bool get _authorized =>
      mounted &&
      ref.read(currentUserIdProvider) == widget.userId &&
      _allowed(ref.read(isAdminProvider));
  @override
  void dispose() {
    _query.dispose();
    _actor.dispose();
    _profile.dispose();
    _list.dispose();
    super.dispose();
  }

  void _change(VoidCallback fn) {
    setState(() {
      fn();
      _selectedId = '';
      _selectedAuditIds.clear();
    });
    if (_list.hasClients && _list.offset > 0) _list.jumpTo(0);
  }

  void _clear() => _change(() {
    _query.clear();
    _actor.clear();
    _profile.clear();
    _scope = AuditLogScope.all;
    _from = _to = null;
    _type = ProfileActionLogType.all;
    _expanded = false;
  });
  void _reload() {
    if (!_authorized) return;
    _change(() {
      _picking = false;
    });
    ref.invalidate(_auditProvider(widget.userId));
  }

  List<AuditLogItem> _filtered(AuditLogData data) {
    final query = auditText(_query.text);
    final actor = auditText(_actor.text);
    final related = auditText(_profile.text);
    final to = _to;
    final until = to == null ? null : DateTime(to.year, to.month, to.day + 1);
    return data.items
        .where((e) {
          if (_scope != AuditLogScope.all && _scope != e.scope) return false;
          if (_type != ProfileActionLogType.all &&
              (e.isAdminAction || e.actionType != _type.name)) {
            return false;
          }
          final date = e.createdAt;
          if (_from != null && (date == null || date.isBefore(_from!))) {
            return false;
          }
          if (until != null && (date == null || !date.isBefore(until))) {
            return false;
          }
          if (actor.isNotEmpty &&
              !auditText('${e.actorLabel} ${e.actorUserId}').contains(actor)) {
            return false;
          }
          if (related.isNotEmpty &&
              !auditText(
                '${e.profileId} ${e.relatedId} ${e.relatedText}',
              ).contains(related)) {
            return false;
          }
          return e.matches(query, ru);
        })
        .toList(growable: false);
  }

  Future<void> _pick(bool from) async {
    final day = await showDatePicker(
      context: context,
      initialDate:
          (from ? _from : _to) ?? (from ? _to : _from) ?? DateTime.now(),
      firstDate: !from && _from != null ? _from! : DateTime(2020),
      lastDate: from && _to != null ? _to! : DateTime(2035, 12, 31),
    );
    if (day == null || !mounted) return;
    _change(() {
      if (from) {
        _from = day;
      } else {
        _to = day;
      }
    });
  }

  void _toggle(AuditLogItem e) {
    setState(() {
      if (!_selectedAuditIds.add(e.id)) _selectedAuditIds.remove(e.id);
    });
  }

  // A modal lives above the page, so removing the page alone does not hide it.
  Widget _dismissRevoked(BuildContext context) {
    final route = ModalRoute.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && route?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    });
    return const SizedBox.shrink();
  }

  void _open(AuditLogItem e, bool wide) {
    if (_picking) {
      _toggle(e);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _selectedId = e.id);
    if (wide) return;
    final id = widget.userId;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.studio.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          if (ref.watch(currentUserIdProvider) != id ||
              !_allowed(ref.watch(isAdminProvider))) {
            return _dismissRevoked(context);
          }
          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .92,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(21, 8, 21, 24),
                child: AuditDetails(entry: e, sheet: true),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final source = ref.watch(_auditProvider(widget.userId));
    return source.when(
      skipLoadingOnRefresh: false,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(
        child: TextButton(
          onPressed: _reload,
          child: Text(ru ? 'Повторить загрузку' : 'Try again'),
        ),
      ),
      data: (data) => LayoutBuilder(
        builder: (context, box) {
          final c = context.studio;
          final wide = box.maxWidth >= 760;
          final logs = _filtered(data);
          final active =
              logs.where((e) => e.id == _selectedId).firstOrNull ??
              logs.firstOrNull;
          final selected = logs
              .where((e) => _selectedAuditIds.contains(e.id))
              .toList();
          final issues = [
            if (!data.profileLogAvailable)
              auditSource(AuditLogScope.profile, ru),
            if (!data.adminLogAvailable) auditSource(AuditLogScope.admin, ru),
          ];
          final entries = ListView.builder(
            controller: _list,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: logs.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (issues.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: c.card,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              ru
                                  ? 'Не загружено: ${issues.join(', ')}'
                                  : 'Not loaded: ${issues.join(', ')}',
                              style: AppText.smallStrong.copyWith(
                                color: c.amber,
                              ),
                            ),
                            TextButton(
                              onPressed: _isDeletingSelectedAudit
                                  ? null
                                  : _reload,
                              child: Text(ru ? 'Повторить' : 'Retry'),
                            ),
                          ],
                        ),
                      ),
                    if (issues.length < 2) ...[
                      _toolbar(data, logs, selected),
                      if (logs.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Column(
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 30,
                                color: c.muted,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _hasFilters
                                    ? (ru
                                          ? 'Совпадений среди загруженных событий нет'
                                          : 'No matches in loaded events')
                                    : (ru
                                          ? 'Записей пока нет'
                                          : 'No events yet'),
                                style: AppText.bodyStrong.copyWith(
                                  color: c.ink,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              if (_hasFilters)
                                TextButton(
                                  onPressed: _clear,
                                  child: Text(
                                    ru ? 'Сбросить фильтры' : 'Clear filters',
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ],
                );
              }
              final e = logs[index - 1];
              final date = e.createdAt?.toLocal();
              final newDay =
                  index == 1 ||
                  !DateUtils.isSameDay(
                    logs[index - 2].createdAt?.toLocal(),
                    date,
                  );
              return AuditRow(
                key: ValueKey(e.id),
                entry: e,
                groupStart: newDay,
                active: wide && !_picking && e.id == active?.id,
                checked: _picking ? _selectedAuditIds.contains(e.id) : null,
                onTap: _isDeletingSelectedAudit ? null : () => _open(e, wide),
              );
            },
          );
          if (!wide) {
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: entries,
              ),
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: (box.maxWidth * .45).clamp(350.0, 540.0),
                child: entries,
              ),
              VerticalDivider(width: 48, color: c.line),
              Expanded(
                child: active == null
                    ? const SizedBox.shrink()
                    : SingleChildScrollView(
                        key: ValueKey(active.id),
                        primary: false,
                        padding: const EdgeInsets.only(bottom: 32),
                        child: AuditDetails(entry: active, sheet: false),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _toolbar(
    AuditLogData data,
    List<AuditLogItem> logs,
    List<AuditLogItem> selected,
  ) {
    final c = context.studio;
    final all = logs.isNotEmpty && selected.length == logs.length;
    final busy = _isDeletingSelectedAudit;
    final count = selected.length;
    void search(String value) => _change(() {});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioSearchField(
          controller: _query,
          onChanged: search,
          hint: MediaQuery.textScalerOf(context).scale(16) > 20
              ? (ru ? 'Поиск' : 'Search')
              : (ru ? 'Имя, проект или статус' : 'Name, project or status'),
          trailing: IconButton(
            tooltip: ru ? 'Фильтры' : 'Filters',
            isSelected: _expanded,
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: Icon(
              Icons.tune_rounded,
              color: _expanded || _advanced ? c.accent : c.muted,
            ),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 10),
          if (_scope != AuditLogScope.admin)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final type in ProfileActionLogType.values)
                  ChoiceChip(
                    label: Text(auditType(type, ru)),
                    labelStyle: AppText.smallStrong.copyWith(
                      color: type == _type ? c.accent : c.muted,
                    ),
                    backgroundColor: c.paper,
                    selectedColor: c.highlight,
                    shape: const StadiumBorder(),
                    side: BorderSide(color: type == _type ? c.accent : c.line),
                    showCheckmark: false,
                    selected: type == _type,
                    onSelected: (_) => _change(() => _type = type),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          StudioSearchField(
            controller: _actor,
            hint: ru ? 'Автор' : 'Actor',
            onChanged: search,
          ),
          const SizedBox(height: 8),
          StudioSearchField(
            controller: _profile,
            hint: ru ? 'Объект / ID' : 'Target / ID',
            onChanged: search,
          ),
          Wrap(
            spacing: 12,
            children: [
              for (final from in [true, false])
                TextButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(
                    [
                      from ? (ru ? 'С' : 'From') : (ru ? 'По' : 'To'),
                      if ((from ? _from : _to) case final d?)
                        MaterialLocalizations.of(context).formatCompactDate(d),
                    ].join(' '),
                  ),
                  onPressed: () => _pick(from),
                ),
            ],
          ),
        ],
        if (_advanced)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _clear,
              icon: const Icon(Icons.close_rounded, size: 17),
              label: Text(ru ? 'Сбросить фильтры' : 'Clear filters'),
            ),
          ),
        AuditScopes(
          data: data,
          active: _scope,
          onSelect: (scope) => _change(() {
            _scope = scope;
            if (scope == AuditLogScope.admin) _type = ProfileActionLogType.all;
          }),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_picking)
              Text(
                ru ? 'Выбрано: $count' : 'Selected: $count',
                style: AppText.smallStrong.copyWith(color: c.accent),
              )
            else
              Text(
                ru
                    ? 'Найдено: ${logs.length} из ${data.items.length}'
                    : 'Showing ${logs.length} of ${data.items.length}',
                style: AppText.caption.copyWith(color: c.muted),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: c.accent),
                  onPressed: busy || (!_picking && logs.isEmpty)
                      ? null
                      : () => setState(() {
                          _picking = !_picking;
                          _selectedAuditIds.clear();
                        }),
                  child: Text(
                    _picking
                        ? (ru ? 'Готово' : 'Done')
                        : (ru ? 'Выбрать' : 'Select'),
                  ),
                ),
                if (busy)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else if (!_picking)
                  IconButton(
                    tooltip: ru ? 'Скопировать CSV' : 'Copy CSV',
                    icon: const Icon(Icons.file_copy_outlined, size: 19),
                    onPressed: logs.isEmpty
                        ? null
                        : () => _confirmCopy(data, logs),
                  )
                else
                  PopupMenuButton<_Action>(
                    tooltip: ru ? 'Действия' : 'Actions',
                    onSelected: (action) {
                      switch (action) {
                        case _Action.all:
                          setState(() {
                            _selectedAuditIds.clear();
                            if (!all) {
                              _selectedAuditIds.addAll(logs.map((e) => e.id));
                            }
                          });
                        case _Action.clear:
                          setState(_selectedAuditIds.clear);
                        case _Action.delete:
                          _deleteSelectedAuditLogs(data, selected, ru);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: _Action.all,
                        enabled: logs.isNotEmpty,
                        child: Text(
                          all
                              ? (ru ? 'Снять все' : 'Unselect all')
                              : (ru ? 'Выбрать все' : 'Select all'),
                        ),
                      ),
                      PopupMenuItem(
                        value: _Action.clear,
                        enabled: count > 0,
                        child: Text(ru ? 'Снять выделение' : 'Clear selection'),
                      ),
                      PopupMenuItem(
                        value: _Action.delete,
                        enabled: count > 0,
                        child: Text(
                          ru ? 'Удалить выбранные' : 'Delete selected',
                          style: TextStyle(color: count > 0 ? c.accent : null),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
        if ((data.adminLogs?.length ?? 0) >= auditLimit ||
            (data.profileLogs?.length ?? 0) >= auditLimit ||
            logs.isEmpty)
          Text(
            ru
                ? 'Поиск по последним $auditLimit записям каждого источника.'
                : 'Search covers the latest $auditLimit entries per source.',
            style: AppText.caption.copyWith(color: c.muted),
          ),
      ],
    );
  }

  bool _stillCurrent(AuditLogData data) =>
      _authorized &&
      identical(ref.read(_auditProvider(widget.userId)).asData?.value, data);

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
    List<AuditLogItem>? entries,
  }) async {
    if (!_authorized) return false;
    final user = widget.userId;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => Consumer(
            builder: (context, ref, _) {
              if (ref.watch(currentUserIdProvider) != user ||
                  !_allowed(ref.watch(isAdminProvider))) {
                return _dismissRevoked(context);
              }
              final c = context.studio;
              return AlertDialog(
                backgroundColor: c.paper,
                surfaceTintColor: Colors.transparent,
                title: Text(title, style: AppText.h2.copyWith(color: c.ink)),
                scrollable: true,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message,
                      style: AppText.small.copyWith(color: c.muted),
                    ),
                    if (entries != null) ...[
                      for (final e in entries.take(4))
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            [
                              e.headline(ru),
                              e.relatedText,
                              e.displayActor,
                              if (e.createdAt != null)
                                auditStamp(e.createdAt!, ru),
                            ].where((s) => s.isNotEmpty).join(' · '),
                            style: AppText.smallStrong.copyWith(color: c.ink),
                          ),
                        ),
                      if (entries.length > 4)
                        Text(
                          ru
                              ? 'И ещё ${entries.length - 4}'
                              : 'And ${entries.length - 4} more',
                        ),
                    ],
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(ru ? 'Отмена' : 'Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(action, style: TextStyle(color: c.accent)),
                  ),
                ],
              );
            },
          ),
        ) ??
        false;
  }

  Future<void> _confirmCopy(AuditLogData data, List<AuditLogItem> logs) async {
    final partial = !data.profileLogAvailable || !data.adminLogAvailable;
    final accepted = await _confirm(
      title: ru ? 'Скопировать CSV?' : 'Copy CSV?',
      message: [
        if (partial)
          ru
              ? 'Доступна только часть журнала.'
              : 'Only part of the log is available.',
        ru
            ? 'В буфер обмена попадут все загруженные записи по фильтру (${logs.length}), включая служебные данные.'
            : 'All loaded matches (${logs.length}), including technical details, will be copied to the clipboard.',
      ].join(' '),
      action: ru ? 'Скопировать' : 'Copy',
    );
    if (accepted && _stillCurrent(data)) await _copyCsv(logs, ru);
  }

  Future<void> _copyCsv(List<AuditLogItem> logs, bool isRu) async {
    final rows = <List<String>>[
      [
        'created_at',
        'scope',
        'action_type',
        'status',
        'actor',
        'profile_id',
        'related_table',
        'related_id',
        'related_text',
        'title',
        'description',
        'metadata',
      ],
      for (final item in logs)
        [
          item.createdAt?.toIso8601String() ?? '',
          item.scope.name,
          item.actionType,
          item.status,
          item.actorLabel,
          item.profileId,
          item.relatedTable,
          item.relatedId,
          item.relatedText,
          item.title,
          item.description,
          item.metadata.isEmpty
              ? ''
              : const JsonEncoder.withIndent('  ').convert(item.metadata),
        ],
    ];
    final csv = rows.map((row) => row.map(_csvCell).join(',')).join('\n');
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            isRu ? 'CSV скопирован в буфер обмена' : 'CSV copied to clipboard',
          ),
        ),
      );
  }

  Future<void> _deleteSelectedAuditLogs(
    AuditLogData data,
    List<AuditLogItem> entries,
    bool isRu,
  ) async {
    if (entries.isEmpty || _isDeletingSelectedAudit) return;
    final ids = entries.map((e) => e.id).toSet();
    final confirmed = await _confirm(
      title: ru ? 'Удалить выбранные?' : 'Delete selected?',
      message: ru
          ? 'Записей к удалению: ${ids.length}. Это действие нельзя отменить.'
          : 'Records to delete: ${ids.length}. This cannot be undone.',
      entries: entries,
      action: ru ? 'Удалить' : 'Delete',
    );
    if (!confirmed ||
        !_stillCurrent(data) ||
        !_selectedAuditIds.containsAll(ids) ||
        _selectedAuditIds.length != ids.length) {
      return;
    }
    final profileIds = <String>[];
    final adminIds = <String>[];
    for (final id in ids) {
      if (id.startsWith('profile:')) {
        profileIds.add(id.substring('profile:'.length));
      } else if (id.startsWith('admin:')) {
        adminIds.add(id.substring('admin:'.length));
      }
    }

    setState(() => _isDeletingSelectedAudit = true);
    // The two logs are deleted by two requests, so when the second one fails
    // the first part is already gone. The server also answers without an
    // error for a row it did not delete. So the deleted rows are counted and
    // the message says what really happened.
    var deleted = 0;
    try {
      final sb = ref.read(supabaseProvider);
      try {
        deleted += await ProfileActionLogService(sb).deleteByIds(profileIds);
        if (!_authorized) return;
        deleted += await AdminActionLogService(sb).deleteByIds(adminIds);
      } catch (_) {
        // Reported below, together with the rows that were deleted before it.
      }
      if (!mounted || !_authorized) return;
      _reload();
      final total = ids.length;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              deleted >= total
                  ? (isRu
                        ? 'Выбранные записи удалены'
                        : 'Selected records deleted')
                  : deleted > 0
                  ? (isRu
                        ? 'Удалено $deleted из $total. Остальные удалить не удалось.'
                        : 'Deleted $deleted of $total. The rest could not be deleted.')
                  : (isRu
                        ? 'Не удалось удалить выбранные записи.'
                        : 'Could not delete selected records.'),
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _isDeletingSelectedAudit = false);
    }
  }

  String _csvCell(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }
}

enum _Action { all, clear, delete }
