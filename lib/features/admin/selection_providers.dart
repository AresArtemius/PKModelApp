import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase_provider.dart';

const selectionDeskLimit = 80;

final adminSelectionListProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final sb = ref.read(supabaseProvider);
      const limit = selectionDeskLimit;

      final castingsRows = await sb
          .from('castings')
          .select('id,title,created_at')
          .order('created_at', ascending: false)
          .limit(limit);

      Future<List<dynamic>> loadSelections({
        required bool includeStatus,
      }) async {
        return await sb
            .from('selections')
            .select(
              includeStatus
                  ? 'id,title,created_at,status'
                  : 'id,title,created_at',
            )
            .order('created_at', ascending: false)
            .limit(limit);
      }

      List<dynamic> selectionsRows;
      try {
        selectionsRows = await loadSelections(includeStatus: true);
      } catch (_) {
        selectionsRows = await loadSelections(includeStatus: false);
      }

      final castings = (castingsRows as List)
          .map(
            (e) => {...Map<String, dynamic>.from(e as Map), '_kind': 'casting'},
          )
          .toList(growable: false);

      final selections = selectionsRows
          .map(
            (e) => {
              ...Map<String, dynamic>.from(e as Map),
              '_kind': 'selection',
            },
          )
          .toList(growable: false);

      final all = <Map<String, dynamic>>[...castings, ...selections];

      DateTime parseCreatedAt(Map<String, dynamic> row) {
        final raw = row['created_at'];
        if (raw is String) {
          return DateTime.tryParse(raw) ??
              DateTime.fromMillisecondsSinceEpoch(0);
        }
        return DateTime.fromMillisecondsSinceEpoch(0);
      }

      all.sort((a, b) => parseCreatedAt(b).compareTo(parseCreatedAt(a)));
      // The limit applies per type. A busy casting week must not hide selections.
      return all;
    });

final adminSelectionCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final items = await ref.watch(adminSelectionListProvider.future);
  return items.length;
});

// Only the desk needs the two batch counts, not the sidebar. A missing
// aggregate is unknown, not zero; failures for one kind are independent.
final selectionDeskCountsProvider = FutureProvider.autoDispose
    .family<Map<String, int>, String>((ref, kind) async {
      final sb = ref.watch(supabaseProvider);
      final rows = await ref.watch(adminSelectionListProvider.future);
      final ids = rows
          .where((r) => r['_kind'] == kind)
          .map((r) => r['id'].toString())
          .toList();
      if (ids.isEmpty) return {};
      final casting = kind == 'casting';
      final data = await sb.rpc(
        casting
            ? 'admin_casting_response_counts'
            : 'admin_selection_item_counts',
        params: {'p_${kind}_ids': ids},
      );
      final countKey = casting ? 'response_count' : 'item_count';
      return {
        for (final row in data as List)
          if (row[countKey] is num)
            row['${kind}_id'].toString(): (row[countKey] as num).toInt(),
      };
    });
