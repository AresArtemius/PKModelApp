import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/admin_dashboard_counts_provider.dart';
import '../../core/router.dart';
import '../../core/supabase_provider.dart';
import '../../ui/brand/ui_constants.dart';
import 'admin_request_queue.dart';
import 'admin_shell_v2.dart';
import 'admin_style.dart';

class ProfileSlotRequest {
  const ProfileSlotRequest({
    required this.id,
    required this.userId,
    required this.createdAt,
    required this.owner,
  });
  final String id;
  final String userId;
  final DateTime? createdAt;
  final String owner;
}

final profileSlotRequestsProvider =
    FutureProvider.autoDispose<List<ProfileSlotRequest>>((ref) async {
      final sb = ref.read(supabaseProvider);
      final raw = await sb
          .from('profile_slot_requests')
          .select('id,user_id,created_at')
          .eq('status', 'pending')
          .order('created_at', ascending: false);
      final rows = (raw as List).cast<Map>();
      final ids = rows.map((e) => e['user_id'].toString()).toSet().toList();
      final owners = <String, String>{};
      if (ids.isNotEmpty) {
        final ownerRows = await sb
            .from('user_profiles')
            .select('user_id,full_name,email,phone')
            .inFilter('user_id', ids);
        for (final value in ownerRows as List) {
          final row = Map<String, dynamic>.from(value as Map);
          final label = ['full_name', 'email', 'phone']
              .map((key) => (row[key] ?? '').toString().trim())
              .firstWhere((value) => value.isNotEmpty, orElse: () => '');
          owners[(row['user_id'] ?? '').toString()] = label;
        }
      }
      return rows
          .map((value) {
            final row = Map<String, dynamic>.from(value);
            final userId = row['user_id'].toString();
            return ProfileSlotRequest(
              id: row['id'].toString(),
              userId: userId,
              createdAt: DateTime.tryParse(
                (row['created_at'] ?? '').toString(),
              ),
              owner: owners[userId] ?? userId,
            );
          })
          .toList(growable: false);
    });

class ProfileSlotRequestsPage extends ConsumerWidget {
  const ProfileSlotRequestsPage({super.key});

  Future<bool> _decide(
    BuildContext context,
    WidgetRef ref,
    ProfileSlotRequest request,
    bool approved,
  ) async {
    try {
      await ref
          .read(supabaseProvider)
          .rpc(
            'admin_decide_profile_slot_request',
            params: {
              'p_request_id': request.id,
              'p_approved': approved,
              'p_slots': 1,
              'p_comment': '',
            },
          );
      if (!context.mounted) return false;
      ref.invalidate(profileSlotRequestsProvider);
      ref.invalidate(adminDashboardCountsProvider);
      return true;
    } catch (error) {
      if (!context.mounted) return false;
      final ru = Localizations.localeOf(context).languageCode == 'ru';
      final decided = requestAlreadyDecided(error);
      if (decided) {
        // Someone else's decision stands; show the queue as it is now.
        ref.invalidate(profileSlotRequestsProvider);
        ref.invalidate(adminDashboardCountsProvider);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            decided
                ? requestAlreadyDecidedText(ru: ru)
                : (ru
                      ? 'Не удалось обработать запрос.'
                      : 'Could not process request.'),
          ),
        ),
      );
      return false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final requests = ref.watch(profileSlotRequestsProvider);
    if (adminV2) {
      return AdminRequestQueue(
        kind: RequestKind.slot,
        retry: () => ref.invalidate(profileSlotRequestsProvider),
        requests: requests.whenData(
          (items) => [
            for (final item in items)
              RequestSummary(
                id: item.id,
                userId: item.userId,
                date: item.createdAt,
                name: item.owner.trim().isEmpty ? item.userId : item.owner,
                value: ru ? '+1 анкета' : '+1 profile',
                subtitle: ru ? 'На рассмотрении' : 'Pending',
                fields: [
                  (
                    ru ? 'Изменение лимита' : 'New allowance',
                    ru
                        ? 'Можно будет создать ещё одну анкету'
                        : 'One more profile can be created',
                  ),
                ],
                decide: (approved) => _decide(context, ref, item, approved),
              ),
          ],
        ),
      );
    }
    return AdminPageScaffold(
      title: ru ? 'Дополнительные анкеты' : 'Extra profiles',
      subtitle: ru
          ? 'Запросы на увеличение лимита анкет'
          : 'Profile limit requests',
      onBack: () => context.go(Routes.admin),
      brandBackground: true,
      scrollable: true,
      headerGap: kGap14,
      children: [
        requests.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Text(
            ru ? 'Не удалось загрузить запросы.' : 'Could not load requests.',
            textAlign: TextAlign.center,
          ),
          data: (items) => items.isEmpty
              ? Text(
                  ru ? 'НОВЫХ ЗАПРОСОВ НЕТ' : 'NO NEW REQUESTS',
                  textAlign: TextAlign.center,
                )
              : Column(
                  children: [
                    for (final item in items)
                      Card(
                        child: ListTile(
                          title: Text(item.owner),
                          subtitle: Text(
                            ru
                                ? 'Запрос ещё на 1 анкету'
                                : 'Request for 1 more profile',
                          ),
                          trailing: Wrap(
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: () =>
                                    _decide(context, ref, item, false),
                                child: Text(ru ? 'ОТКЛОНИТЬ' : 'REJECT'),
                              ),
                              FilledButton(
                                onPressed: () =>
                                    _decide(context, ref, item, true),
                                child: Text(ru ? 'РАЗРЕШИТЬ' : 'APPROVE'),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
