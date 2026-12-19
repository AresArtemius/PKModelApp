import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/router.dart';
import '../../core/roles_provider.dart';
import '../../core/supabase_compat.dart';
import '../../core/supabase_provider.dart';
import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../selection/selection_create_service.dart';
import 'admin_data_widgets.dart';
import 'admin_shell_v2.dart';
import 'admin_style.dart';
import 'selection_status.dart';

const _kSelectionsBg = BrandTheme.greyMid;
const _kSelectionsPad = 16.0;
const _kSelectionsDesktopBreakpoint = 920.0;
const _kSelectionsListCacheExtent = 900.0;
const _kSelectionsPageSize = 80;

class _AdminSelectionsPageData {
  const _AdminSelectionsPageData({required this.rows, required this.hasMore});

  final List<_AdminSelectionRow> rows;
  final bool hasMore;
}

class _AdminSelectionsQuery {
  const _AdminSelectionsQuery({
    required this.limit,
    required this.search,
    required this.status,
    required this.isPublic,
  });

  final int limit;
  final String search;
  final SelectionStatus? status;
  final bool? isPublic;

  @override
  bool operator ==(Object other) {
    return other is _AdminSelectionsQuery &&
        limit == other.limit &&
        search == other.search &&
        status == other.status &&
        isPublic == other.isPublic;
  }

  @override
  int get hashCode => Object.hash(limit, search, status, isPublic);
}

final _adminSelectionsProvider = FutureProvider.autoDispose
    .family<_AdminSelectionsPageData, _AdminSelectionsQuery>((
      ref,
      params,
    ) async {
      final sb = ref.watch(supabaseProvider);
      try {
        // The client name is kept with the project details, so a search by
        // client has to find its selections there first.
        final byClient = await _loadSelectionIdsByClient(sb, params.search);
        var request = sb
            .from('selections')
            .select(
              'id,title,status,is_public,client_name,brand_name,location,project_dates,created_by,created_at',
            );
        request = _applySelectionsServerFilters(
          request,
          params,
          includeStatusAndPublic: true,
          clientSelectionIds: byClient,
        );
        final rows = await request
            .order('created_at', ascending: false)
            .range(0, params.limit);
        final list = rows as List;
        final selectionIds = list
            .take(params.limit)
            .map((row) => ((row as Map)['id'] ?? '').toString().trim())
            .where((id) => id.isNotEmpty)
            .toList(growable: false);
        final owners = await _loadSelectionOwnerLabels(sb);
        final counts = await _loadSelectionItemCounts(sb, selectionIds);
        final clients = await _loadSelectionClientNames(sb, selectionIds);
        return _AdminSelectionsPageData(
          hasMore: list.length > params.limit,
          rows: list
              .take(params.limit)
              .map((row) {
                final map = Map<String, dynamic>.from(row as Map);
                final id = (map['id'] ?? '').toString();
                final ownerId = (map['created_by'] ?? '').toString();
                return _AdminSelectionRow.fromMap(
                  map,
                  ownerLabel: owners[ownerId] ?? ownerId,
                  itemCount: counts[id] ?? 0,
                  clientName: clients[id.trim()] ?? '',
                );
              })
              .toList(growable: false),
        );
      } on PostgrestException catch (e) {
        if (SupabaseCompat.isMissingAnyColumn(e, [
          'status',
          'is_public',
          'client_name',
          'brand_name',
          'location',
          'project_dates',
          'created_by',
        ])) {
          var request = sb.from('selections').select('id,title,created_at');
          request = _applySelectionsServerFilters(
            request,
            params,
            includeStatusAndPublic: false,
          );
          final rows = await request
              .order('created_at', ascending: false)
              .range(0, params.limit);
          final list = rows as List;
          final selectionIds = list
              .take(params.limit)
              .map((row) => ((row as Map)['id'] ?? '').toString().trim())
              .where((id) => id.isNotEmpty)
              .toList(growable: false);
          final counts = await _loadSelectionItemCounts(sb, selectionIds);
          return _AdminSelectionsPageData(
            hasMore: list.length > params.limit,
            rows: list
                .take(params.limit)
                .map((row) {
                  final map = Map<String, dynamic>.from(row as Map);
                  final id = (map['id'] ?? '').toString();
                  return _AdminSelectionRow.fromMap(
                    map,
                    ownerLabel: '',
                    itemCount: counts[id] ?? 0,
                  );
                })
                .toList(growable: false),
          );
        }
        if (SupabaseCompat.isMissingRelation(e, const ['selections'])) {
          return const _AdminSelectionsPageData(
            rows: <_AdminSelectionRow>[],
            hasMore: false,
          );
        }
        rethrow;
      }
    });

dynamic _applySelectionsServerFilters(
  dynamic request,
  _AdminSelectionsQuery params, {
  required bool includeStatusAndPublic,
  List<String> clientSelectionIds = const <String>[],
}) {
  var next = request;
  if (includeStatusAndPublic) {
    if (params.status != null) {
      next = next.eq('status', params.status!.storageValue);
    }
    if (params.isPublic != null) {
      next = next.eq('is_public', params.isPublic!);
    }
  }

  final clean = _adminSearchTerm(params.search);
  if (clean.isNotEmpty) {
    next = next.or(
      [
        'title.ilike.%$clean%',
        if (includeStatusAndPublic) 'status.ilike.%$clean%',
        if (includeStatusAndPublic) 'client_name.ilike.%$clean%',
        if (includeStatusAndPublic) 'brand_name.ilike.%$clean%',
        if (includeStatusAndPublic) 'location.ilike.%$clean%',
        if (includeStatusAndPublic) 'project_dates.ilike.%$clean%',
        if (clientSelectionIds.isNotEmpty)
          'id.in.(${clientSelectionIds.join(',')})',
      ].join(','),
    );
  }

  return next;
}

String _adminSearchTerm(String value) {
  return value
      .trim()
      .replaceAll(RegExp(r'[,()]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll('%', r'\%')
      .replaceAll('*', r'\*');
}

final _kSelectionIdPattern = RegExp(r'^[0-9A-Za-z-]+$');

/// Selections whose client, kept with the project details, matches the search.
/// A server without that table simply has none.
Future<List<String>> _loadSelectionIdsByClient(
  SupabaseClient sb,
  String search,
) async {
  final clean = _adminSearchTerm(search);
  if (clean.isEmpty) return const <String>[];
  try {
    final rows = await sb
        .from('selection_private_details')
        .select('selection_id')
        .ilike('client_name', '%$clean%')
        .limit(_kSelectionsPageSize);
    final ids = <String>[];
    for (final row in rows as List) {
      final id = ((row as Map)['selection_id'] ?? '').toString().trim();
      // Only plain identifiers go into the filter text.
      if (id.isNotEmpty && _kSelectionIdPattern.hasMatch(id)) ids.add(id);
    }
    return ids;
  } on PostgrestException catch (e) {
    if (isMissingSelectionPrivateDetails(e)) return const <String>[];
    rethrow;
  }
}

/// Client names of the listed selections, read where they are kept now.
Future<Map<String, String>> _loadSelectionClientNames(
  SupabaseClient sb,
  List<String> selectionIds,
) async {
  if (selectionIds.isEmpty) return const <String, String>{};
  try {
    final rows = await sb
        .from('selection_private_details')
        .select('selection_id,client_name')
        .inFilter('selection_id', selectionIds);
    final names = <String, String>{};
    for (final row in rows as List) {
      final map = row as Map;
      final id = (map['selection_id'] ?? '').toString().trim();
      final name = (map['client_name'] ?? '').toString().trim();
      if (id.isNotEmpty && name.isNotEmpty) names[id] = name;
    }
    return names;
  } on PostgrestException catch (e) {
    if (isMissingSelectionPrivateDetails(e)) return const <String, String>{};
    rethrow;
  }
}

Future<Map<String, int>> _loadSelectionItemCounts(
  SupabaseClient sb,
  List<String> selectionIds,
) async {
  if (selectionIds.isEmpty) return const <String, int>{};
  try {
    final rows = await sb.rpc(
      'admin_selection_item_counts',
      params: {'p_selection_ids': selectionIds},
    );
    final counts = <String, int>{};
    for (final row in rows as List) {
      final map = row as Map;
      final id = (map['selection_id'] ?? '').toString();
      if (id.isEmpty) continue;
      counts[id] = (map['item_count'] as num?)?.toInt() ?? 0;
    }
    return counts;
  } on PostgrestException catch (e) {
    if (SupabaseCompat.isMissingRpc(e, 'admin_selection_item_counts')) {
      return _loadSelectionItemCountsFallback(sb, selectionIds);
    }
    if (SupabaseCompat.isMissingRelation(e, const ['selection_items'])) {
      return const <String, int>{};
    }
    rethrow;
  }
}

Future<Map<String, int>> _loadSelectionItemCountsFallback(
  SupabaseClient sb,
  List<String> selectionIds,
) async {
  try {
    final rows = await sb
        .from('selection_items')
        .select('selection_id')
        .inFilter('selection_id', selectionIds);
    final counts = <String, int>{};
    for (final row in rows as List) {
      final id = ((row as Map)['selection_id'] ?? '').toString();
      if (id.isEmpty) continue;
      counts[id] = (counts[id] ?? 0) + 1;
    }
    return counts;
  } on PostgrestException catch (e) {
    if (SupabaseCompat.isMissingRelation(e, const ['selection_items'])) {
      return const <String, int>{};
    }
    rethrow;
  }
}

Future<Map<String, String>> _loadSelectionOwnerLabels(SupabaseClient sb) async {
  try {
    final rows = await sb
        .from('user_profiles')
        .select('user_id,email,phone,account_tag,full_name,company_name')
        .limit(1000);
    return {
      for (final row in rows as List)
        _ownerId(row): _ownerLabel(Map<String, dynamic>.from(row as Map)),
    };
  } on PostgrestException catch (e) {
    if (SupabaseCompat.isMissingRelation(e, const ['user_profiles'])) {
      return const <String, String>{};
    }
    if (SupabaseCompat.isMissingColumn(e, 'account_tag')) {
      final rows = await sb
          .from('user_profiles')
          .select('user_id,email,phone,full_name,company_name')
          .limit(1000);
      return {
        for (final row in rows as List)
          _ownerId(row): _ownerLabel(Map<String, dynamic>.from(row as Map)),
      };
    }
    rethrow;
  }
}

String _ownerId(Object row) {
  return ((row as Map)['user_id'] ?? '').toString().trim();
}

String _ownerLabel(Map<String, dynamic> map) {
  for (final key in [
    'account_tag',
    'full_name',
    'company_name',
    'email',
    'phone',
  ]) {
    final value = (map[key] ?? '').toString().trim();
    if (value.isEmpty) continue;
    return key == 'account_tag' ? '@$value' : value;
  }
  return '';
}

class AdminSelectionsTablePage extends ConsumerStatefulWidget {
  const AdminSelectionsTablePage({super.key});

  @override
  ConsumerState<AdminSelectionsTablePage> createState() =>
      _AdminSelectionsTablePageState();
}

class _AdminSelectionsTablePageState
    extends ConsumerState<AdminSelectionsTablePage> {
  final TextEditingController _searchC = TextEditingController();
  SelectionStatus? _statusFilter;
  bool? _publicFilter;
  int _selectionsLimit = _kSelectionsPageSize;

  bool get _ru => Localizations.localeOf(context).languageCode == 'ru';

  @override
  void dispose() {
    _searchC.dispose();
    super.dispose();
  }

  Future<bool> _confirmDelete(_AdminSelectionRow selection) async {
    return showAdminConfirmDialog(
      context: context,
      title: _ru ? 'Удалить подборку' : 'Delete selection',
      message: _ru
          ? 'Удалить подборку «${selection.title}»?'
          : 'Delete selection “${selection.title}”?',
      confirmLabel: _ru ? 'Удалить' : 'Delete',
      destructive: true,
    );
  }

  Future<void> _deleteSelection(_AdminSelectionRow selection) async {
    final confirmed = await _confirmDelete(selection);
    if (!confirmed) return;
    try {
      await ref
          .read(supabaseProvider)
          .rpc(
            'admin_delete_selection',
            params: {'p_selection_id': selection.id},
          );
      ref.invalidate(_adminSelectionsProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(_ru ? 'Подборка удалена' : 'Selection deleted'),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(_adminSelectionsActionError(e, _ru))),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final isAdminAsync = ref.watch(isAdminProvider);
    final selectionsQuery = _AdminSelectionsQuery(
      limit: _selectionsLimit,
      search: _searchC.text,
      status: _statusFilter,
      isPublic: _publicFilter,
    );
    final selectionsAsync = ref.watch(
      _adminSelectionsProvider(selectionsQuery),
    );

    return AdminPageScaffold(
      title: ru ? 'ВСЕ ПОДБОРКИ' : 'ALL SELECTIONS',
      subtitle: ru ? 'Статусы, клиенты, PDF' : 'Statuses, clients, PDF',
      onBack: () => context.go(Routes.admin),
      backgroundColor: _kSelectionsBg,
      padding: const EdgeInsets.all(_kSelectionsPad),
      children: [
        Expanded(
          child: isAdminAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => AdminMessageCard(
              text: ru ? 'Только для администратора' : 'Admins only',
              isError: true,
            ),
            data: (isAdmin) {
              if (!isAdmin) {
                return AdminMessageCard(
                  text: ru ? 'Только для администратора' : 'Admins only',
                  isError: true,
                );
              }
              final data = selectionsAsync.valueOrNull;
              return _SelectionsPanel(
                request: selectionsAsync,
                onRetry: () => ref.invalidate(_adminSelectionsProvider(selectionsQuery)),
                selections: data?.rows ?? const [],
                hasMore: data?.hasMore ?? false,
                controller: _searchC,
                statusFilter: _statusFilter,
                publicFilter: _publicFilter,
                onStatusChanged: (status) => setState(() {
                  _statusFilter = status;
                  _selectionsLimit = _kSelectionsPageSize;
                }),
                onPublicChanged: (value) => setState(() {
                  _publicFilter = value;
                  _selectionsLimit = _kSelectionsPageSize;
                }),
                onSearchChanged: () => setState(() {
                  _selectionsLimit = _kSelectionsPageSize;
                }),
                onLoadMore: () =>
                    setState(() => _selectionsLimit += _kSelectionsPageSize),
                onDeleteSelection: _deleteSelection,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SelectionsPanel extends StatelessWidget {
  const _SelectionsPanel({
    required this.selections,
    required this.hasMore,
    required this.request,
    required this.onRetry,
    required this.controller,
    required this.statusFilter,
    required this.publicFilter,
    required this.onStatusChanged,
    required this.onPublicChanged,
    required this.onSearchChanged,
    required this.onLoadMore,
    required this.onDeleteSelection,
  });

  final List<_AdminSelectionRow> selections;
  final bool hasMore;
  final AsyncValue<Object?> request;
  final VoidCallback onRetry;
  final TextEditingController controller;
  final SelectionStatus? statusFilter;
  final bool? publicFilter;
  final ValueChanged<SelectionStatus?> onStatusChanged;
  final ValueChanged<bool?> onPublicChanged;
  final VoidCallback onSearchChanged;
  final VoidCallback onLoadMore;
  final ValueChanged<_AdminSelectionRow> onDeleteSelection;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final query = controller.text.trim().toLowerCase();
    final filtered = selections
        .where((selection) {
          final statusOk =
              statusFilter == null || selection.status == statusFilter;
          final publicOk =
              publicFilter == null || selection.isPublic == publicFilter;
          final searchOk =
              query.isEmpty || selection.searchable.contains(query);
          return statusOk && publicOk && searchOk;
        })
        .toList(growable: false);
    final isDesktop =
        MediaQuery.sizeOf(context).width >= _kSelectionsDesktopBreakpoint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SelectionsToolbar(
          controller: controller,
          statusFilter: statusFilter,
          publicFilter: publicFilter,
          onStatusChanged: onStatusChanged,
          onPublicChanged: onPublicChanged,
          onSearchChanged: onSearchChanged,
        ),
        const SizedBox(height: 12),
        Expanded(
          child: AdminListResults(
            request: request,
            errorTitle: ru ? 'Не удалось загрузить подборки' : 'Could not load selections',
            onRetry: onRetry,
            child: filtered.isEmpty
                ? Column(
                    children: [
                      Expanded(
                        child: _EmptyState(
                          text: ru ? 'Подборки не найдены' : 'No selections',
                        ),
                      ),
                      if (hasMore)
                        AdminLoadMoreFooter(
                          label: ru ? 'Загрузить еще' : 'Load more',
                          onPressed: onLoadMore,
                        ),
                    ],
                  )
                : isDesktop
                ? _SelectionsTable(
                    selections: filtered,
                    hasMore: hasMore,
                    onLoadMore: onLoadMore,
                    onDeleteSelection: onDeleteSelection,
                  )
                : _SelectionsMobileList(
                    selections: filtered,
                    hasMore: hasMore,
                    onLoadMore: onLoadMore,
                    onDeleteSelection: onDeleteSelection,
                  ),
          ),
        ),
      ],
    );
  }
}

class _SelectionsToolbar extends StatelessWidget {
  const _SelectionsToolbar({
    required this.controller,
    required this.statusFilter,
    required this.publicFilter,
    required this.onStatusChanged,
    required this.onPublicChanged,
    required this.onSearchChanged,
  });

  final TextEditingController controller;
  final SelectionStatus? statusFilter;
  final bool? publicFilter;
  final ValueChanged<SelectionStatus?> onStatusChanged;
  final ValueChanged<bool?> onPublicChanged;
  final VoidCallback onSearchChanged;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';

    return _ToolbarFrame(
      controller: controller,
      hintText: ru ? 'Подборка, клиент или место' : 'Search selections',
      onSearchChanged: onSearchChanged,
      filters: [
        AdminMenuFilter<SelectionStatus?>(
          label: ru ? 'Статус' : 'Status',
          valueLabel: statusFilter == null
              ? (ru ? 'Все статусы' : 'All statuses')
              : _selectionStatusText(statusFilter!, ru),
          options: [
            AdminMenuOption<SelectionStatus?>(
              value: null,
              label: ru ? 'Все статусы' : 'All statuses',
            ),
            for (final status in SelectionStatus.values)
              AdminMenuOption(
                value: status,
                label: _selectionStatusText(status, ru),
              ),
          ],
          onSelected: onStatusChanged,
        ),
        AdminMenuFilter<bool?>(
          label: ru ? 'Доступ' : 'Access',
          valueLabel: publicFilter == null
              ? (ru ? 'Любой доступ' : 'Any visibility')
              : publicFilter!
              ? (ru ? 'Публичные' : 'Public')
              : (ru ? 'Закрытые' : 'Private'),
          options: [
            AdminMenuOption<bool?>(
              value: null,
              label: ru ? 'Любой доступ' : 'Any visibility',
            ),
            AdminMenuOption(value: true, label: ru ? 'Публичные' : 'Public'),
            AdminMenuOption(value: false, label: ru ? 'Закрытые' : 'Private'),
          ],
          onSelected: onPublicChanged,
        ),
      ],
    );
  }
}

class _SelectionsTable extends StatelessWidget {
  const _SelectionsTable({
    required this.selections,
    required this.hasMore,
    required this.onLoadMore,
    required this.onDeleteSelection,
  });

  final List<_AdminSelectionRow> selections;
  final bool hasMore;
  final VoidCallback onLoadMore;
  final ValueChanged<_AdminSelectionRow> onDeleteSelection;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return DecoratedBox(
      decoration: adminV2 ? context.studio.card : adminCardDecoration(),
      child: LayoutBuilder(
        builder: (context, constraints) => Scrollbar(
          thumbVisibility: true,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: adminTableWidth(constraints, minWidth: 1080),
              child: ListView.separated(
                // ignore: deprecated_member_use
                cacheExtent: _kSelectionsListCacheExtent,
                padding: const EdgeInsets.all(10),
                itemCount: selections.length + 1 + (hasMore ? 1 : 0),
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: context.studio.line),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _HeaderRow(
                      cells: [
                        (ru ? 'Подборка' : 'Selection', double.infinity),
                        (ru ? 'Статус' : 'Status', 170.0),
                        (ru ? 'Владелец' : 'Owner', 180.0),
                        (ru ? 'Клиент/бренд' : 'Client/brand', 180.0),
                        (ru ? 'Анкеты' : 'Profiles', 90.0),
                        (ru ? 'Доступ' : 'Access', 90.0),
                        ('', 72.0),
                      ],
                    );
                  }
                  if (hasMore && index == selections.length + 1) {
                    return AdminLoadMoreFooter(
                      label: ru ? 'Загрузить еще' : 'Load more',
                      onPressed: onLoadMore,
                    );
                  }
                  return _SelectionTableRow(
                    selection: selections[index - 1],
                    onDeleteSelection: onDeleteSelection,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectionTableRow extends StatelessWidget {
  const _SelectionTableRow({
    required this.selection,
    required this.onDeleteSelection,
  });

  final _AdminSelectionRow selection;
  final ValueChanged<_AdminSelectionRow> onDeleteSelection;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: _TextCell(
              width: double.infinity,
              text: selection.title,
              subtitle: selection.id,
            ),
          ),
          SizedBox(
            width: 170,
            child: _SelectionStatusBadge(status: selection.status),
          ),
          _TextCell(width: 180, text: selection.ownerLabel),
          _TextCell(width: 180, text: selection.clientLabel),
          _TextCell(width: 90, text: '${selection.itemCount}'),
          _TextCell(
            width: 90,
            text: Localizations.localeOf(context).languageCode == 'ru'
                ? (selection.isPublic ? 'Открытый' : 'Закрытый')
                : (selection.isPublic ? 'Public' : 'Private'),
          ),
          SizedBox(
            width: 72,
            child: _SelectionActionsMenu(
              selection: selection,
              onDeleteSelection: onDeleteSelection,
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectionsMobileList extends StatelessWidget {
  const _SelectionsMobileList({
    required this.selections,
    required this.hasMore,
    required this.onLoadMore,
    required this.onDeleteSelection,
  });

  final List<_AdminSelectionRow> selections;
  final bool hasMore;
  final VoidCallback onLoadMore;
  final ValueChanged<_AdminSelectionRow> onDeleteSelection;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 18),
      itemCount: selections.length + (hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index >= selections.length) {
          final ru = Localizations.localeOf(context).languageCode == 'ru';
          return AdminLoadMoreFooter(
            label: ru ? 'Загрузить еще' : 'Load more',
            onPressed: onLoadMore,
          );
        }
        return _SelectionMobileCard(
          selection: selections[index],
          onDeleteSelection: onDeleteSelection,
        );
      },
    );
  }
}

class _SelectionMobileCard extends StatelessWidget {
  const _SelectionMobileCard({
    required this.selection,
    required this.onDeleteSelection,
  });

  final _AdminSelectionRow selection;
  final ValueChanged<_AdminSelectionRow> onDeleteSelection;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    void open() => context.go(
      '${Routes.adminSelectionProject}/${selection.id}?from=admin_selections_table',
    );
    final action = _SelectionActionsMenu(
      selection: selection,
      onDeleteSelection: onDeleteSelection,
    );
    if (adminV2) {
      final c = context.studio;
      return AdminDataCard(
        key: ValueKey(selection.id),
        id: selection.id,
        title: selection.title,
        badge: AdminDataBadge(
          _selectionStatusText(selection.status, ru),
          switch (selection.status) {
            SelectionStatus.draft => Icons.edit_outlined,
            SelectionStatus.sentToClient => Icons.send_outlined,
            SelectionStatus.clientViewed => Icons.visibility_outlined,
            SelectionStatus.selected => Icons.check_circle_outline_rounded,
            SelectionStatus.rejected => Icons.cancel_outlined,
          },
          switch (selection.status) {
            SelectionStatus.selected => c.success,
            SelectionStatus.draft => c.muted,
            _ => c.accent,
          },
        ),
        summary: [
          selection.clientLabel,
          selection.location,
          adminDateLabel(context, selection.projectDates),
          selection.isPublic
              ? (ru ? 'Публичная' : 'Public')
              : (ru ? 'Закрытая' : 'Private'),
        ],
        footer: [
          selection.ownerLabel,
          '${ru ? 'Анкеты' : 'Profiles'}: ${selection.itemCount}',
        ],
        onOpen: open,
        action: action,
      );
    }
    final meta = [
      selection.ownerLabel,
      selection.clientLabel,
      selection.location,
      selection.projectDates,
      '${ru ? 'Анкеты' : 'Profiles'}: ${selection.itemCount}',
      selection.isPublic ? (ru ? 'Публичная' : 'Public') : '',
    ].where((part) => part.trim().isNotEmpty).join(' • ');
    return AdminMobileCard(
      title: selection.title,
      subtitle: selection.id,
      badge: _SelectionStatusBadge(status: selection.status),
      meta: meta,
      onOpen: open,
      action: action,
    );
  }
}

class _SelectionActionsMenu extends StatelessWidget {
  const _SelectionActionsMenu({
    required this.selection,
    required this.onDeleteSelection,
  });

  final _AdminSelectionRow selection;
  final ValueChanged<_AdminSelectionRow> onDeleteSelection;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return AdminPopupMenuButton<String>(
      tooltip: ru ? 'Действия' : 'Actions',
      onSelected: (value) {
        switch (value) {
          case 'open':
            context.go(
              '${Routes.adminSelectionProject}/${selection.id}?from=admin_selections_table',
            );
            return;
          case 'delete':
            onDeleteSelection(selection);
            return;
        }
      },
      options: [
        AdminMenuOption(
          value: 'open',
          label: ru ? 'Открыть' : 'Open',
          icon: Icons.open_in_new_rounded,
        ),
        AdminMenuOption(
          value: 'delete',
          label: ru ? 'Удалить' : 'Delete',
          icon: Icons.delete_outline_rounded,
          destructive: true,
        ),
      ],
      child: const AdminDataActionsIcon(),
    );
  }
}

class _AdminSelectionRow {
  const _AdminSelectionRow({
    required this.id,
    required this.title,
    required this.status,
    required this.isPublic,
    required this.clientName,
    required this.brandName,
    required this.location,
    required this.projectDates,
    required this.ownerLabel,
    required this.itemCount,
    required this.createdAt,
  });

  factory _AdminSelectionRow.fromMap(
    Map<String, dynamic> map, {
    required String ownerLabel,
    required int itemCount,
    String clientName = '',
  }) {
    // A server that has not moved the client yet still has it in the row.
    final rowClient = (map['client_name'] ?? '').toString().trim();
    return _AdminSelectionRow(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? '').toString().trim(),
      status: selectionStatusFromString(map['status']),
      isPublic: _boolFromMap(map['is_public']),
      clientName: clientName.isNotEmpty ? clientName : rowClient,
      brandName: (map['brand_name'] ?? '').toString().trim(),
      location: (map['location'] ?? '').toString().trim(),
      projectDates: (map['project_dates'] ?? '').toString().trim(),
      ownerLabel: ownerLabel,
      itemCount: itemCount,
      createdAt: DateTime.tryParse((map['created_at'] ?? '').toString()),
    );
  }

  final String id;
  final String title;
  final SelectionStatus status;
  final bool isPublic;
  final String clientName;
  final String brandName;
  final String location;
  final String projectDates;
  final String ownerLabel;
  final int itemCount;
  final DateTime? createdAt;

  String get clientLabel =>
      [clientName, brandName].where((part) => part.isNotEmpty).join(' • ');

  String get searchable =>
      '$id $title $clientName $brandName $location $projectDates $ownerLabel ${status.name}'
          .toLowerCase();
}

class _SelectionStatusBadge extends StatelessWidget {
  const _SelectionStatusBadge({required this.status});

  final SelectionStatus status;

  @override
  Widget build(BuildContext context) {
    final color = selectionStatusColor(status);
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return _SoftBadge(
      label: _selectionStatusText(status, ru),
      color: color,
      filled: status == SelectionStatus.sentToClient,
    );
  }
}

String _selectionStatusText(SelectionStatus status, bool ru) =>
    switch (status) {
      SelectionStatus.draft => ru ? 'Черновик' : 'Draft',
      SelectionStatus.sentToClient => ru ? 'Отправлена' : 'Sent',
      SelectionStatus.clientViewed => ru ? 'Просмотрена' : 'Viewed',
      SelectionStatus.selected => ru ? 'Выбрана' : 'Selected',
      SelectionStatus.rejected => ru ? 'Отклонена' : 'Rejected',
    };

class _ToolbarFrame extends StatelessWidget {
  const _ToolbarFrame({
    required this.controller,
    required this.hintText,
    required this.onSearchChanged,
    required this.filters,
  });

  final TextEditingController controller;
  final String hintText;
  final VoidCallback onSearchChanged;
  final List<Widget> filters;

  @override
  Widget build(BuildContext context) {
    return AdminMobileToolbar(
      controller: controller,
      hintText: hintText,
      onSearchChanged: onSearchChanged,
      filters: filters,
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.cells});

  final List<(String, double)> cells;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          for (final cell in cells)
            if (cell.$2 == double.infinity)
              Expanded(
                child: Text(
                  cell.$1,
                  style: AppText.caption.copyWith(
                    color: context.studio.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else
              SizedBox(
                width: cell.$2,
                child: Text(
                  cell.$1,
                  style: AppText.caption.copyWith(
                    color: context.studio.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _TextCell extends StatelessWidget {
  const _TextCell({required this.width, required this.text, this.subtitle});

  final double width;
  final String text;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.only(right: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text.trim().isEmpty ? '—' : text.trim(),
            style: AppText.small.copyWith(
              color: context.studio.ink,
              fontSize: 13,
            ),
          ),
          if ((subtitle ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: context.studio.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _SoftBadge extends StatelessWidget {
  const _SoftBadge({
    required this.label,
    required this.color,
    this.filled = false,
  });

  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    if (adminV2) return AdminStatusV2(text: label, color: color);
    return Align(
      alignment: Alignment.centerLeft,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: filled ? color : color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: adminCommandStyle(
              size: 10,
              letterSpacing: 0.4,
              color: filled ? Colors.white : color,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    if (adminV2) {
      return Align(
        alignment: Alignment.topCenter,
        child: AdminEmptyV2(text: text),
      );
    }
    return DecoratedBox(
      decoration: adminCardDecoration().copyWith(
        border: Border.all(color: kBorderColor),
      ),
      child: Center(
        child: Text(
          text,
          style: adminCommandStyle(
            size: 13,
            letterSpacing: 0.7,
            color: kTextMuted,
          ),
        ),
      ),
    );
  }
}

bool _boolFromMap(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = value?.toString().toLowerCase().trim() ?? '';
  return text == 'true' || text == '1' || text == 'yes';
}

String _adminSelectionsActionError(Object error, bool ru) {
  if (error is PostgrestException) {
    final details = [
      error.message,
      if ((error.details ?? '').toString().trim().isNotEmpty) error.details,
      if ((error.hint ?? '').toString().trim().isNotEmpty) error.hint,
      if ((error.code ?? '').toString().trim().isNotEmpty)
        'code: ${error.code}',
    ].map((e) => e.toString().trim()).where((e) => e.isNotEmpty).join('\n');
    if (details.toLowerCase().contains('admin_delete_selection')) {
      return ru
          ? 'Не удалось удалить подборку.\nПримените SQL: supabase/sql/admin_backoffice_actions.sql'
          : 'Could not delete selection.\nApply SQL: supabase/sql/admin_backoffice_actions.sql';
    }
    return ru ? 'Не удалось удалить: $details' : 'Could not delete: $details';
  }
  return ru ? 'Не удалось удалить: $error' : 'Could not delete: $error';
}
