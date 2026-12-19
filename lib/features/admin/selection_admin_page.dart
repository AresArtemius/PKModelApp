import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/admin_action_log_service.dart';
import '../../core/app_error_mapper.dart';
import '../../core/router.dart';
import '../../core/supabase_provider.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/brand_admin_header.dart';
import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../../ui/brand/studio_theme.dart';
import 'selection_studio.dart';
import 'admin_shell_v2.dart';
import 'admin_style.dart';
import 'selection_providers.dart';
import 'selection_status.dart';

const _bg = BrandTheme.greyMid;
const _text = kTextDark;

enum _KindFilter { all, castings, selections }

class SelectionAdminPage extends ConsumerStatefulWidget {
  const SelectionAdminPage({super.key});

  @override
  ConsumerState<SelectionAdminPage> createState() => _SelectionAdminPageState();
}

class _SelectionAdminPageState extends ConsumerState<SelectionAdminPage> {
  final _selected = <(String, String)>{};
  bool _choosing = false;
  bool _isDeleting = false;
  _KindFilter _kindFilter = _KindFilter.all;

  void _toggleSelected((String, String) key) {
    setState(() {
      if (!_selected.add(key)) _selected.remove(key);
    });
  }

  Future<bool> _confirmDelete({required int count}) async {
    final t = AppLocalizations.of(context)!;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: adminDialogDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                t.deleteUpper,
                textAlign: TextAlign.center,
                style: adminCommandStyle(size: 18, letterSpacing: 1.4),
              ),
              const SizedBox(height: 12),
              Text(
                t.deleteSelectedItemsConfirm(count),
                textAlign: TextAlign.center,
                style: adminBodyStyle(color: _text, height: 1.35),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _ActionButton(
                      label: t.cancelUpper,
                      isDark: false,
                      onTap: () => Navigator.of(dialogContext).pop(false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ActionButton(
                      label: t.deleteUpper,
                      isDark: true,
                      onTap: () => Navigator.of(dialogContext).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    return result ?? false;
  }

  Future<void> _deleteSelected({bool skipConfirm = false}) async {
    if (_selected.isEmpty || _isDeleting) return;

    final t = AppLocalizations.of(context)!;
    final confirmed =
        skipConfirm || await _confirmDelete(count: _selected.length);
    if (!mounted || !confirmed) return;

    setState(() => _isDeleting = true);

    try {
      final sb = ref.read(supabaseProvider);

      List<String> byKind(String kind) => [
        for (final key in _selected)
          if (key.$1 == kind) key.$2,
      ];
      final selectionIds = byKind('selection');
      final castingIds = byKind('casting');

      await sb.rpc(
        'admin_delete_selection_entities',
        params: {'p_selection_ids': selectionIds, 'p_casting_ids': castingIds},
      );
      await AdminActionLogService(sb).log(
        actionType: 'selection_entities_bulk_deleted',
        title: 'Массовое удаление подборок',
        description:
            'Удалено подборок: ${selectionIds.length}; кастингов: ${castingIds.length}.',
        targetTable: 'selections',
        targetText: '${selectionIds.length + castingIds.length} объектов',
        status: 'deleted',
        metadata: {
          'selection_ids': selectionIds,
          'casting_ids': castingIds,
          'total': selectionIds.length + castingIds.length,
        },
      );

      if (!mounted) return;

      _choosing = false;
      setState(_selected.clear);
      ref.invalidate(adminSelectionListProvider);

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '${t.deleteUpper}: ${selectionIds.length + castingIds.length}',
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${t.errorUpper}: ${AppErrorMapper.message(e, t)}'),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _isDeleting = false);
      }
    }
  }

  Future<void> _deleteSelectedV2(List<Map<String, dynamic>> items) async {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final marked = items.where((r) => _selected.contains(_rowKey(r))).toList();
    if (marked.isEmpty || marked.length != _selected.length) return;
    final count = marked.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(ru ? 'Удалить выбранное?' : 'Delete selected?'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              ru
                  ? 'Выбрано проектов: $count. Удаление проектов и связанных с ними записей нельзя отменить.'
                  : 'Projects selected: $count. Deleting these projects and related entries cannot be undone.',
            ),
            for (final r in marked)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('${_kind(r, ru)} · ${_title(r, ru)}'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(ru ? 'Отмена' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Tokens.danger),
            child: Text(ru ? 'Удалить' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        !identical(ref.read(adminSelectionListProvider).asData?.value, items) ||
        marked.length != _selected.length ||
        !marked.every((r) => _selected.contains(_rowKey(r)))) {
      return;
    }
    await _deleteSelected(skipConfirm: true);
  }

  String _dateV2(dynamic raw, bool ru) {
    final at = DateTime.tryParse('${raw ?? ''}');
    if (at == null) return '';
    final local = at.toLocal();
    const monthsRu = [
      'янв',
      'фев',
      'мар',
      'апр',
      'мая',
      'июн',
      'июл',
      'авг',
      'сен',
      'окт',
      'ноя',
      'дек',
    ];
    const monthsEn = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final month = ru ? monthsRu[local.month - 1] : monthsEn[local.month - 1];
    final sameYear = local.year == DateTime.now().year;
    if (ru) {
      return sameYear
          ? '${local.day} $month'
          : '${local.day} $month ${local.year}';
    }
    return sameYear
        ? '$month ${local.day}'
        : '$month ${local.day}, ${local.year}';
  }

  (String, String) _rowKey(Map<String, dynamic> row) =>
      ((row['_kind'] ?? '').toString(), (row['id'] ?? '').toString());
  String _title(Map<String, dynamic> row, bool ru) {
    final title = (row['title'] ?? '').toString().trim();
    return title.isNotEmpty ? title : (ru ? 'Без названия' : 'Untitled');
  }

  String _kind(Map<String, dynamic> row, bool ru) => row['_kind'] == 'casting'
      ? (ru ? 'Кастинг' : 'Casting')
      : (ru ? 'Подборка' : 'Selection');

  Widget _buildV2(
    AppLocalizations t,
    AsyncValue<List<Map<String, dynamic>>> result,
  ) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    final items = result.asData?.value ?? const <Map<String, dynamic>>[];
    final castings = items.where((e) => e['_kind'] == 'casting').length;
    final selections = items.length - castings;
    final counts = {
      for (final kind in ['casting', 'selection'])
        kind: ref.watch(selectionDeskCountsProvider(kind)).asData?.value,
    };
    final subtitle = [
      deskCount(
        castings,
        ru,
        'casting',
        'castings',
        'кастинг',
        'кастинга',
        'кастингов',
      ),
      deskCount(
        selections,
        ru,
        'selection',
        'selections',
        'подборка',
        'подборки',
        'подборок',
      ),
    ].join(' · ');
    final rows = items
        .where(
          (r) => switch (_kindFilter) {
            _KindFilter.all => true,
            _KindFilter.castings => r['_kind'] == 'casting',
            _KindFilter.selections => r['_kind'] == 'selection',
          },
        )
        .toList();
    void cancel() {
      _choosing = false;
      _selected.clear();
    }

    void refresh() {
      setState(cancel);
      ref.invalidate(adminSelectionListProvider);
    }

    Widget card(Map<String, dynamic> row) {
      final kind = row['_kind'].toString();
      final casting = kind == 'casting';
      final id = (row['id'] ?? '').toString();
      final count = counts[kind]?[id];
      final key = _rowKey(row);
      final checked = _selected.contains(key);
      final state = selectionStatusFromString(row['status']);
      final caption = casting
          ? (count == null
                ? (ru ? 'Отклики' : 'Responses')
                : deskCount(
                    count,
                    ru,
                    'response',
                    'responses',
                    'отклик',
                    'отклика',
                    'откликов',
                  ))
          : row['status'] == null
          ? (ru ? 'Статус недоступен' : 'Status unavailable')
          : adminSentenceCase(selectionStatusLabel(t, state));
      final link = casting
          ? (ru ? 'К откликам' : 'Responses')
          : count == null
          ? (ru ? 'К анкетам' : 'Profiles')
          : deskCount(
              count,
              ru,
              'profile',
              'profiles',
              'анкета',
              'анкеты',
              'анкет',
            );
      void tap() {
        if (_choosing) {
          _toggleSelected(key);
          return;
        }
        context.push(
          '${casting ? Routes.adminSelection : Routes.adminSelectionProject}/$id',
        );
      }

      final disabled = _isDeleting || id.isEmpty;
      return SelectionCard(
        key: ValueKey(key),
        selected: checked,
        onTap: disabled ? null : tap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (_choosing)
                    Checkbox(
                      value: checked,
                      onChanged: disabled ? null : (_) => tap(),
                      activeColor: c.accent,
                      checkColor: c.paper,
                    )
                  else
                    Icon(
                      casting
                          ? Icons.movie_creation_outlined
                          : Icons.folder_open_rounded,
                      color: c.accent,
                      size: 19,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _kind(row, ru),
                      style: AppText.smallStrong.copyWith(color: c.accent),
                    ),
                  ),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        _dateV2(row['created_at'], ru),
                        textAlign: TextAlign.end,
                        style: AppText.caption.copyWith(color: c.muted),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Text(
                _title(row, ru),
                style: AppText.h2.copyWith(
                  fontSize: 19,
                  letterSpacing: -.45,
                  color: c.ink,
                ),
              ),
              Divider(height: 25, color: c.line),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text(caption, style: AppText.small.copyWith(color: c.muted)),
                  if (!_choosing)
                    Text(
                      '$link →',
                      style: AppText.smallStrong.copyWith(color: c.accent),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final ready = items.isNotEmpty && !result.isLoading && !result.hasError;
    return AdminShellV2(
      title: ru ? 'Отбор' : 'Selection desk',
      subtitle: ready ? subtitle : null,
      onBack: () => context.go(Routes.admin),
      actions: [
        if (ready)
          TextButton(
            onPressed: _isDeleting
                ? null
                : () => setState(() {
                    if (_choosing) {
                      cancel();
                    } else {
                      _choosing = true;
                    }
                  }),
            style: TextButton.styleFrom(
              foregroundColor: c.accent,
              textStyle: AppText.smallStrong,
            ),
            child: Text(
              _choosing
                  ? (ru ? 'Отмена' : 'Cancel')
                  : (ru ? 'Выбрать' : 'Select'),
            ),
          ),
        if (!_choosing)
          IconButton(
            tooltip: ru ? 'Обновить' : 'Refresh',
            onPressed: result.isLoading ? null : refresh,
            icon: Icon(Icons.refresh_rounded, color: c.muted, size: 21),
          ),
      ],
      body: result.when(
        skipLoadingOnRefresh: false,
        loading: () =>
            Center(child: CircularProgressIndicator(color: c.accent)),
        error: (e, _) => ListView(
          children: [
            Text(
              AppErrorMapper.message(e, t),
              style: AppText.small.copyWith(color: c.ink),
            ),
            TextButton(
              onPressed: refresh,
              child: Text(ru ? 'Повторить' : 'Retry'),
            ),
          ],
        ),
        data: (_) => ListView(
          padding: const EdgeInsets.only(bottom: 36),
          children: [
            if (MediaQuery.sizeOf(context).width < kAdminShellWideBreakpoint &&
                items.isNotEmpty)
              Text(subtitle, style: AppText.small.copyWith(color: c.muted)),
            if (castings >= selectionDeskLimit ||
                selections >= selectionDeskLimit)
              Text(
                ru
                    ? 'Показаны последние $selectionDeskLimit проектов каждого типа.'
                    : 'Showing the latest $selectionDeskLimit projects of each type.',
                style: AppText.caption.copyWith(color: c.muted),
              ),
            if (items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: SelectionTabs(
                  options: [
                    (ru ? 'Все' : 'All', items.length),
                    (ru ? 'Кастинги' : 'Castings', castings),
                    (ru ? 'Подборки' : 'Selections', selections),
                  ],
                  active: _kindFilter.index,
                  onSelect: _isDeleting
                      ? null
                      : (i) => setState(() {
                          if (i != _kindFilter.index) cancel();
                          _kindFilter = _KindFilter.values[i];
                        }),
                ),
              ),
            if (_choosing)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${ru ? 'Выбрано' : 'Selected'}: ${_selected.length}',
                      style: AppText.smallStrong.copyWith(color: c.ink),
                    ),
                  ),
                  IconButton(
                    tooltip:
                        '${ru ? 'Удалить' : 'Delete'} (${_selected.length})',
                    onPressed: _isDeleting || _selected.isEmpty
                        ? null
                        : () => _deleteSelectedV2(items),
                    icon: const Icon(Icons.delete_outline_rounded),
                    color: c.accent,
                  ),
                ],
              ),
            if (rows.isEmpty)
              AdminEmptyV2(
                text: items.isEmpty
                    ? (ru
                          ? 'Создайте подборку из каталога или кастинг — они появятся здесь.'
                          : 'Create a selection from the catalogue or a casting to get started.')
                    : (ru ? 'Ничего не найдено' : 'Nothing found'),
              ),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: card(row),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final itemsAsync = ref.watch(adminSelectionListProvider);
    final rows = itemsAsync.valueOrNull;
    if (rows != null && _selected.isNotEmpty) {
      final keys = rows.map(_rowKey).toSet();
      _selected.retainAll(keys);
    }
    if (uiV2) {
      return _buildV2(t, itemsAsync);
    }

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              BrandAdminHeader(
                title: _selected.isEmpty
                    ? t.selectionUpper
                    : '${t.selectionUpper} (${_selected.length})',
                onBack: () => context.go(Routes.admin),
                trailing: _selected.isEmpty
                    ? null
                    : IconButton(
                        onPressed: _isDeleting ? null : _deleteSelected,
                        icon: _isDeleting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.delete_outline_rounded,
                                color: BrandTheme.redTop,
                              ),
                        splashRadius: 22,
                      ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: itemsAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(
                    child: _CardPill(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Text(
                          '${t.errorUpper}: ${AppErrorMapper.message(e, t)}',
                          textAlign: TextAlign.center,
                          style: adminCommandStyle(
                            size: 13,
                            letterSpacing: 0.9,
                          ),
                        ),
                      ),
                    ),
                  ),
                  data: (items) {
                    if (items.isEmpty) {
                      return Center(
                        child: _CardPill(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            child: Text(
                              t.noCastingsMessage,
                              textAlign: TextAlign.center,
                              style: adminCommandStyle(
                                size: 13,
                                letterSpacing: 0.9,
                                color: kTextMuted,
                              ),
                            ),
                          ),
                        ),
                      );
                    }

                    return _CardPill(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, i) {
                          final row = items[i];
                          final id = (row['id'] ?? '').toString();
                          final title = (row['title'] ?? '').toString();
                          final kind = (row['_kind'] ?? '').toString();
                          final isCasting = kind == 'casting';
                          final isSelected = _selected.contains((kind, id));
                          final status = selectionStatusFromString(
                            row['status'],
                          );

                          return Container(
                            decoration: adminSearchDecoration(
                              radius: kCardRadius,
                              borderColor: kBorderColor,
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 2,
                              ),
                              leading: Checkbox(
                                value: isSelected,
                                activeColor: BrandTheme.redTop,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                onChanged: id.isEmpty
                                    ? null
                                    : (_) => _toggleSelected((kind, id)),
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      title,
                                      style: adminCommandStyle(
                                        size: 16,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ),
                                  if (!isCasting)
                                    _SelectionStatusBadge(status: status)
                                  else
                                    const _KindBadge(label: 'CASTING'),
                                ],
                              ),
                              trailing: const Icon(
                                Icons.chevron_right,
                                color: BrandTheme.redTop,
                              ),
                              onTap: id.isEmpty
                                  ? null
                                  : () => context.go(
                                      isCasting
                                          ? '${Routes.adminSelection}/$id'
                                          : '${Routes.adminSelectionProject}/$id',
                                    ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardPill extends StatelessWidget {
  const _CardPill({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxWidth: 460),
      padding: const EdgeInsets.all(14),
      decoration: adminCardDecoration(),
      child: child,
    );
  }
}

class _KindBadge extends StatelessWidget {
  const _KindBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: kBorderColor, width: 1),
      ),
      child: Text(
        label,
        style: adminCommandStyle(size: 11, letterSpacing: 0.8),
      ),
    );
  }
}

class _SelectionStatusBadge extends StatelessWidget {
  const _SelectionStatusBadge({required this.status});

  final SelectionStatus status;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final color = selectionStatusColor(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 1),
      ),
      child: Text(
        selectionStatusLabel(t, status).toUpperCase(),
        style: adminCommandStyle(size: 10, letterSpacing: 0.7, color: color),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: pillDecoration(isDark: isDark, radius: kPillRadius),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: adminCommandStyle(
              letterSpacing: 1.0,
              color: isDark ? Colors.white : _text,
            ),
          ),
        ),
      ),
    );
  }
}
