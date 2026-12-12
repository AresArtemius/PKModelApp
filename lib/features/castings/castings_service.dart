import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase_compat.dart';
import 'casting_project_stage.dart';
import 'casting_reference_media.dart';
import 'casting_response_status.dart';
import 'casting_model.dart';
import 'casting_requirements.dart';
import '../profile/profile_model.dart';

class CastingsException implements Exception {
  CastingsException(this.message, {this.original});
  final String message;
  final Object? original;

  @override
  String toString() => message;
}

typedef CastingStatuses = Map<String, Map<String, CastingResponseStatus>>;

class ResponseUnavailable implements Exception {
  const ResponseUnavailable({
    this.closed = false,
    this.requirementsChanged = false,
  });
  final bool closed;
  final bool requirementsChanged;
}

class CastingsService {
  const CastingsService(this._sb);
  final SupabaseClient _sb;

  static const int castingsPageLimit = 80;

  Future<List<CastingModel>> fetchCastings({String? castingId}) async {
    final optional = {
      'project_stage',
      'reference_media',
      'extra_info',
      'casting_requirements',
      'requirements_version',
    };
    while (true) {
      try {
        var query = _sb
            .from('castings')
            .select(
              [
                'id,title,description,rights,fee,dates,created_at',
                ...optional,
              ].join(','),
            );
        if (castingId != null) query = query.eq('id', castingId);
        final rows = await query
            .order('created_at', ascending: false)
            .limit(castingsPageLimit);
        return rows.map(CastingModel.fromMap).toList(growable: false);
      } on PostgrestException catch (e) {
        // A missing media field must not silently erase the real stage.
        final missing = optional
            .where((column) => SupabaseCompat.isMissingColumn(e, column))
            .firstOrNull;
        if (missing != null) {
          optional.remove(missing);
          continue;
        }
        throw CastingsException('Failed to fetch castings', original: e);
      } catch (e) {
        throw CastingsException('Failed to fetch castings', original: e);
      }
    }
  }

  Future<void> updateRequirements(
    CastingModel casting,
    List<CastingRole> roles,
  ) async {
    await _sb.rpc(
      'set_casting_requirements',
      params: {
        'p_casting_id': casting.id,
        'p_version': casting.requirementsVersion,
        'p_roles': roles.map((r) => r.toJson()).toList(),
      },
    );
  }

  Future<int> respondMany({
    required String castingId,
    required List<String> profileIds,
    required String userId,
    Map<String, String> roles = const {},
    String? requirementsVersion,
  }) async {
    final ids = profileIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (ids.isEmpty) return 0;
    try {
      final profiles = await _sb
          .from('profiles')
          .select(
            roles.isEmpty
                ? 'id'
                : 'id,height,bust,waist,hips,shoe_size,birth_date',
          )
          .eq('user_id', userId)
          .inFilter('id', ids.toList());
      if (!ids.every(profiles.map((row) => row['id']).toSet().contains)) {
        throw const ResponseUnavailable();
      }
      final current = await fetchCastings(castingId: castingId);
      if (current.singleOrNull?.acceptsResponses != true) {
        throw const ResponseUnavailable(closed: true);
      }
      final casting = current.single;
      if (casting.invalidRequirements ||
          casting.awaitingReview ||
          requirementsVersion != casting.requirementsVersion ||
          (casting.roles.isEmpty && roles.isNotEmpty)) {
        throw const ResponseUnavailable(requirementsChanged: true);
      }
      if (casting.roles.isNotEmpty) {
        for (final row in profiles) {
          final role = casting.roles
              .where((r) => r.name == roles[row['id']])
              .firstOrNull;
          if (role == null ||
              !role.match(MyProfileState.fromMap(row)).eligible) {
            throw const ResponseUnavailable(requirementsChanged: true);
          }
        }
      }
      if (_sb.auth.currentUser?.id != userId) {
        throw const ResponseUnavailable();
      }
      final inserted = await _sb
          .from('casting_responses')
          .upsert(
            [
              for (final id in ids)
                {
                  'casting_id': castingId,
                  'profile_id': id,
                  'user_id': userId,
                  if (requirementsVersion != null)
                    'requirements_version': requirementsVersion,
                  if (roles.isNotEmpty) 'casting_role': roles[id],
                },
            ],
            onConflict: 'casting_id,profile_id',
            ignoreDuplicates: true,
          )
          .select('profile_id');
      return inserted.length;
    } on ResponseUnavailable {
      rethrow;
    } on PostgrestException catch (e) {
      if (e.message == 'casting_intake_closed') {
        throw const ResponseUnavailable(closed: true);
      }
      if (e.message == 'casting_profile_unavailable') {
        throw const ResponseUnavailable();
      }
      if (e.message == 'casting_requirements_changed' ||
          e.message == 'casting_requirements_not_met') {
        throw const ResponseUnavailable(requirementsChanged: true);
      }
      throw CastingsException('Failed to respond', original: e);
    } catch (e) {
      throw CastingsException('Failed to respond', original: e);
    }
  }

  Future<CastingStatuses> fetchMyCastingStatuses({
    required String userId,
    required List<String> castingIds,
  }) async {
    if (castingIds.isEmpty || userId.isEmpty) return const {};
    const pageSize = 500;
    final result = <String, Map<String, CastingResponseStatus>>{};
    var withStatus = true;
    var start = 0;
    while (true) {
      try {
        final rows = await _sb
            .from('casting_responses')
            .select(
              withStatus
                  ? 'casting_id,profile_id,status'
                  : 'casting_id,profile_id',
            )
            .eq('user_id', userId)
            .inFilter('casting_id', castingIds)
            .order('casting_id')
            .order('profile_id')
            .range(start, start + pageSize - 1);
        for (final row in rows) {
          final castingId = row['casting_id']?.toString().trim() ?? '';
          final profileId = row['profile_id']?.toString().trim() ?? '';
          if (castingId.isEmpty || profileId.isEmpty) continue;
          (result[castingId] ??= {})[profileId] =
              castingResponseStatusFromString(row['status']?.toString());
        }
        if (rows.length < pageSize) return result;
        start += rows.length;
      } on PostgrestException catch (e) {
        if (withStatus && SupabaseCompat.isMissingColumn(e, 'status')) {
          withStatus = false;
          continue;
        }
        throw CastingsException(
          'Failed to fetch response statuses',
          original: e,
        );
      }
    }
  }

  Future<void> deleteCasting(String castingId) async {
    final id = castingId.trim();
    if (id.isEmpty) return;

    try {
      await _sb.rpc('admin_delete_casting', params: {'p_casting_id': id});
    } on PostgrestException catch (e) {
      final canUseDirectFallback =
          SupabaseCompat.isMissingRpc(e, 'admin_delete_casting') ||
          SupabaseCompat.isMissingColumn(e, 'created_by');
      if (!canUseDirectFallback) {
        throw CastingsException('Failed to delete casting', original: e);
      }
      try {
        await _deleteCastingDirectly(id);
      } on PostgrestException catch (second) {
        throw CastingsException('Failed to delete casting', original: second);
      }
    } catch (e) {
      throw CastingsException('Failed to delete casting', original: e);
    }
  }

  Future<void> setProjectStage({
    required String castingId,
    required CastingProjectStage stage,
  }) async {
    final id = castingId.trim();
    if (id.isEmpty) return;

    try {
      await _sb.rpc(
        'set_casting_project_stage',
        params: {
          'p_casting_id': id,
          'p_project_stage': castingProjectStageToString(stage),
        },
      );
    } on PostgrestException catch (e) {
      if (!SupabaseCompat.isMissingRpc(e, 'set_casting_project_stage')) {
        throw CastingsException('Failed to update casting stage', original: e);
      }
      try {
        await _sb
            .from('castings')
            .update({'project_stage': castingProjectStageToString(stage)})
            .eq('id', id);
      } on PostgrestException catch (second) {
        throw CastingsException(
          'Failed to update casting stage',
          original: second,
        );
      }
    } catch (e) {
      throw CastingsException('Failed to update casting stage', original: e);
    }
  }

  Future<void> setReferenceMedia({
    required String castingId,
    required List<CastingReferenceMedia> referenceMedia,
  }) async {
    final id = castingId.trim();
    if (id.isEmpty) return;
    final payload = referenceMedia.map((item) => item.toJson()).toList();

    try {
      await _sb.rpc(
        'set_casting_reference_media',
        params: {'p_casting_id': id, 'p_reference_media': payload},
      );
    } on PostgrestException catch (e) {
      if (!SupabaseCompat.isMissingRpc(e, 'set_casting_reference_media')) {
        throw CastingsException(
          'Failed to update casting references',
          original: e,
        );
      }
      try {
        await _sb
            .from('castings')
            .update({'reference_media': payload})
            .eq('id', id);
      } on PostgrestException catch (second) {
        throw CastingsException(
          'Failed to update casting references',
          original: second,
        );
      }
    } catch (e) {
      throw CastingsException(
        'Failed to update casting references',
        original: e,
      );
    }
  }

  Future<void> _deleteCastingDirectly(String castingId) async {
    try {
      final chatRows = await _sb
          .from('casting_chats')
          .select('id')
          .eq('casting_id', castingId);
      final chatIds = (chatRows as List)
          .map((row) => ((row as Map)['id'] ?? '').toString().trim())
          .where((id) => id.isNotEmpty);
      for (final chatId in chatIds) {
        await _sb.from('casting_chat_messages').delete().eq('chat_id', chatId);
      }
    } on PostgrestException catch (e) {
      if (!SupabaseCompat.isMissingRelation(e, const [
        'casting_chats',
        'casting_chat_messages',
      ])) {
        rethrow;
      }
    }

    try {
      await _sb.from('casting_responses').delete().eq('casting_id', castingId);
    } on PostgrestException catch (e) {
      if (!SupabaseCompat.isMissingRelation(e, const ['casting_responses'])) {
        rethrow;
      }
    }

    try {
      await _sb.from('casting_chats').delete().eq('casting_id', castingId);
    } on PostgrestException catch (e) {
      if (!SupabaseCompat.isMissingRelation(e, const ['casting_chats'])) {
        rethrow;
      }
    }

    await _sb.from('castings').delete().eq('id', castingId);
  }
}
