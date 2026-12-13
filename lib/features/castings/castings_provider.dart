import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/auth_providers.dart';
import '../../core/supabase_provider.dart';

import '../notifications/app_notifications.dart';
import '../profile/my_profile_controller.dart';
import 'casting_participation.dart';
import 'casting_model.dart';
import 'castings_service.dart';

final castingsServiceProvider = Provider<CastingsService>((ref) {
  final sb = ref.watch(supabaseProvider);
  return CastingsService(sb);
});

final castingsProvider = FutureProvider.autoDispose<List<CastingModel>>((
  ref,
) async {
  ref.watch(currentUserIdProvider);
  final service = ref.watch(castingsServiceProvider);
  return service.fetchCastings();
});

// A pending request belongs to one account, even after the user signs out.
// Switching back while it is in flight must still prevent a second submit.
final respondingCastingsProvider = StateProvider.family<Set<String>, String?>(
  (ref, userId) => <String>{},
);

// One list request for the page. A deep link can point past the first 80.
final castingPageItemsProvider = FutureProvider.autoDispose
    .family<List<CastingModel>, String?>((ref, target) async {
      final service = ref.watch(castingsServiceProvider);
      final list = await ref.watch(castingsProvider.future);
      if (target == null || list.any((item) => item.id == target)) return list;
      if (list.length < CastingsService.castingsPageLimit ||
          !RegExp(
            r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
          ).hasMatch(target)) {
        return list;
      }
      return [...await service.fetchCastings(castingId: target), ...list];
    });

final myCastingResponseStatusesProvider = FutureProvider.autoDispose
    .family<CastingStatuses, String?>((ref, target) async {
      final userId = ref.watch(currentUserIdProvider);
      if (userId == null) return const {};
      final service = ref.watch(castingsServiceProvider);
      final items = await ref.watch(castingPageItemsProvider(target).future);
      return service.fetchMyCastingStatuses(
        userId: userId,
        castingIds: items.map((item) => item.id).toList(),
      );
    });

final castingProfilesProvider = Provider.autoDispose(
  (ref) => ref.watch(myProfileProvider),
);

final participationProvider = Provider.autoDispose
    .family<AsyncValue<Map<String, CastingParticipation>>, String?>((
      ref,
      target,
    ) {
      final userId = ref.watch(currentUserIdProvider);
      if (userId == null) return const AsyncData({});
      final profiles = ref.watch(castingProfilesProvider);
      final statuses = ref.watch(myCastingResponseStatusesProvider(target));
      if (profiles.hasError) {
        return AsyncError(profiles.error!, profiles.stackTrace!);
      }
      if (statuses.hasError) {
        return AsyncError(statuses.error!, statuses.stackTrace!);
      }
      if (profiles.isLoading || statuses.isLoading) return const AsyncLoading();
      final list =
          ref.watch(castingPageItemsProvider(target)).valueOrNull ??
          const <CastingModel>[];
      return AsyncData({
        for (final item in list)
          item.id: CastingParticipation.forUser(
            userId,
            profiles.requireValue,
            statuses.requireValue[item.id] ?? const {},
            casting: item,
          ),
      });
    });

/// Open castings the account has not answered yet.
int unansweredCastings(List<CastingModel> castings, CastingStatuses statuses) =>
    castings
        .where(
          (casting) =>
              casting.acceptsResponses &&
              !casting.awaitingReview &&
              !casting.invalidRequirements &&
              (statuses[casting.id]?.isEmpty ?? true),
        )
        .length;

// The tab keeps pointing at open castings without a response, and adds unread
// invitations and callbacks. Those always have a response, so nothing is
// counted twice.
final actionableCastingsCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final castings = await ref.watch(castingsProvider.future);
  final statuses = await ref.watch(
    myCastingResponseStatusesProvider(null).future,
  );
  final notices = await ref.watch(unreadNotificationCountsProvider.future);
  return unansweredCastings(castings, statuses) + notices.castings;
});
