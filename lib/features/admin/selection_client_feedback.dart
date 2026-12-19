import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase_compat.dart';
import '../../core/supabase_provider.dart';

const String _clientKeyPrefsKey = 'public_selection_client_key_v1';

enum SelectionClientVote {
  selected('selected'),
  reserve('reserve'),
  rejected('rejected');

  const SelectionClientVote(this.storageValue);

  final String storageValue;
}

SelectionClientVote? selectionClientVoteFromString(Object? value) {
  return switch (value?.toString().trim().toLowerCase()) {
    'selected' || 'chosen' || 'liked' || 'like' => SelectionClientVote.selected,
    'reserve' || 'reserved' => SelectionClientVote.reserve,
    'rejected' || 'reject' => SelectionClientVote.rejected,
    _ => null,
  };
}

class SelectionClientFeedback {
  const SelectionClientFeedback({
    required this.profileId,
    required this.clientKey,
    required this.comment,
    this.vote,
  });

  factory SelectionClientFeedback.fromMap(Map<String, dynamic> map) {
    return SelectionClientFeedback(
      profileId: (map['profile_id'] ?? '').toString(),
      clientKey: (map['client_key'] ?? '').toString(),
      vote: selectionClientVoteFromString(map['vote']),
      comment: (map['comment'] ?? '').toString().trim(),
    );
  }

  final String profileId;
  final String clientKey;
  final SelectionClientVote? vote;
  final String comment;
}

class SelectionClientFeedbackRequest {
  const SelectionClientFeedbackRequest({
    required this.selectionId,
    required this.clientKey,
    required this.accessToken,
  });

  final String selectionId;
  final String clientKey;
  final String accessToken;

  @override
  bool operator ==(Object other) {
    return other is SelectionClientFeedbackRequest &&
        selectionId == other.selectionId &&
        clientKey == other.clientKey &&
        accessToken == other.accessToken;
  }

  @override
  int get hashCode => Object.hash(selectionId, clientKey, accessToken);
}

class SelectionClientFeedbackService {
  const SelectionClientFeedbackService(this._sb);

  final SupabaseClient _sb;

  Future<Map<String, SelectionClientFeedback>> fetchClientFeedback({
    required String selectionId,
    required String clientKey,
    required String accessToken,
  }) async {
    if (selectionId.isEmpty || clientKey.isEmpty || accessToken.isEmpty) {
      return const {};
    }

    try {
      final rows = await _sb.rpc(
        'get_selection_client_feedback',
        params: {
          'p_selection_id': selectionId,
          'p_client_key': clientKey,
          'p_access_token': accessToken,
        },
      );
      return _feedbackMapFromRows(rows);
    } on PostgrestException catch (e) {
      if (_isMissingFeedbackSchema(e)) return const {};
      rethrow;
    }
  }

  Future<List<SelectionClientFeedback>> fetchAgentFeedback(
    String selectionId,
  ) async {
    if (selectionId.isEmpty) return const [];

    try {
      final rows = await _sb
          .from('selection_client_feedback')
          .select('profile_id,client_key,vote,comment,updated_at')
          .eq('selection_id', selectionId)
          .order('updated_at', ascending: false);

      return (rows as List)
          .map(
            (row) => SelectionClientFeedback.fromMap(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList(growable: false);
    } on PostgrestException catch (e) {
      if (_isMissingFeedbackSchema(e)) return const [];
      rethrow;
    }
  }

  Future<void> saveFeedback({
    required String selectionId,
    required String profileId,
    required String clientKey,
    required String accessToken,
    SelectionClientVote? vote,
    String comment = '',
  }) async {
    if (selectionId.isEmpty ||
        profileId.isEmpty ||
        clientKey.isEmpty ||
        accessToken.isEmpty) {
      throw StateError('Missing selection feedback context');
    }

    // A missing RPC is a failed write, not a successful no-op. Let the
    // caller keep the draft and show the retryable error.
    await _sb.rpc(
      'save_selection_client_feedback',
      params: {
        'p_selection_id': selectionId,
        'p_profile_id': profileId,
        'p_client_key': clientKey,
        'p_access_token': accessToken,
        'p_vote': vote?.storageValue,
        'p_comment': comment.trim(),
      },
    );
  }

  Map<String, SelectionClientFeedback> _feedbackMapFromRows(Object? rows) {
    if (rows is! List) return const {};

    final result = <String, SelectionClientFeedback>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final feedback = SelectionClientFeedback.fromMap(
        Map<String, dynamic>.from(row),
      );
      if (feedback.profileId.isNotEmpty) {
        result[feedback.profileId] = feedback;
      }
    }
    return result;
  }

  bool _isMissingFeedbackSchema(PostgrestException e) =>
      isMissingSelectionFeedbackSchema(e);
}

/// True only when the server does not have client feedback installed yet.
/// A denied or failed read stays an error: otherwise the agent would see
/// "no feedback" for answers that exist.
bool isMissingSelectionFeedbackSchema(PostgrestException e) {
  if (SupabaseCompat.isAccessDenied(e)) return false;
  const missingCodes = {'PGRST202', 'PGRST205', '42P01', '42883'};
  final code = (e.code ?? '').toUpperCase();
  if (missingCodes.contains(code)) return true;
  final msg = SupabaseCompat.message(e);
  final aboutFeedback = msg.contains('selection_client_feedback');
  final absent =
      msg.contains('schema cache') ||
      msg.contains('does not exist') ||
      msg.contains('could not find');
  return aboutFeedback && absent;
}

final selectionClientFeedbackServiceProvider =
    Provider<SelectionClientFeedbackService>((ref) {
      return SelectionClientFeedbackService(ref.read(supabaseProvider));
    });

final selectionClientKeyProvider = FutureProvider.autoDispose<String>((
  ref,
) async {
  final prefs = await SharedPreferences.getInstance();
  final existing = prefs.getString(_clientKeyPrefsKey);
  if (existing != null && existing.trim().isNotEmpty) {
    return existing.trim();
  }

  final random = Random.secure().nextInt(1 << 32);
  final key =
      'client_${DateTime.now().microsecondsSinceEpoch}_${random.toRadixString(16)}';
  await prefs.setString(_clientKeyPrefsKey, key);
  return key;
});

final selectionClientFeedbackProvider = FutureProvider.autoDispose
    .family<
      Map<String, SelectionClientFeedback>,
      SelectionClientFeedbackRequest
    >((ref, request) {
      return ref
          .watch(selectionClientFeedbackServiceProvider)
          .fetchClientFeedback(
            selectionId: request.selectionId,
            clientKey: request.clientKey,
            accessToken: request.accessToken,
          );
    });

final selectionAgentFeedbackProvider = FutureProvider.autoDispose
    .family<List<SelectionClientFeedback>, String>((ref, selectionId) {
      return ref
          .watch(selectionClientFeedbackServiceProvider)
          .fetchAgentFeedback(selectionId);
    });
