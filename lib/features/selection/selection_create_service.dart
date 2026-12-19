import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/auth_providers.dart';
import '../../core/supabase_compat.dart';
import '../../core/supabase_provider.dart';
import '../catalog/create_selection_dialog.dart';

/// What happened to the project details of a selection that was created.
enum SelectionDetailsOutcome {
  /// Everything the agent typed is stored.
  saved,

  /// The selection exists, but the server does not have
  /// `selection_project_details.sql` yet, so there was nowhere safe to put
  /// the project details. The agent has to be told.
  serverNotUpdated,
}

class SelectionCreateResult {
  const SelectionCreateResult({
    required this.selectionId,
    required this.details,
  });

  final String selectionId;
  final SelectionDetailsOutcome details;
}

/// Client and budget of a selection. Only its owner and admins can read them.
class SelectionPrivateDetails {
  const SelectionPrivateDetails({this.clientName = '', this.budget = ''});

  final String clientName;
  final String budget;
}

/// Personal email and phone of a selection's manager, as far as the server
/// agreed to share them with the current viewer.
class SelectionManagerContact {
  const SelectionManagerContact({this.email = '', this.phone = ''});

  final String email;
  final String phone;

  bool get isEmpty => email.isEmpty && phone.isEmpty;
}

/// A fresh id for one "create selection" request. A retry of the same request
/// must reuse its id: the server then answers with the selection it already
/// made instead of making a second one.
String newSelectionRequestId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int from, int to) => bytes
      .sublist(from, to)
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

/// Shown when a selection was created on a server that cannot store the
/// project details yet. Losing them silently is not acceptable.
String selectionDetailsNotSavedText({required bool ru, required String title}) {
  return ru
      ? 'Подборка «$title» создана, но реквизиты проекта не сохранены: '
            'сервер ещё не обновлён. Напишите в поддержку.'
      : 'Selection “$title” was created, but the project details were not '
            'saved: the server is not updated yet. Please contact support.';
}

/// Whether the server says that [name] is not there. The text is checked as
/// well as the code: for a single-row read the data client reports an error
/// with the HTTP status as its code and the whole server answer as its
/// message, so the server's own code is only found inside the text.
bool _isAbsent(PostgrestException e, String name) {
  final message = SupabaseCompat.message(e);
  return message.contains(name) &&
      (message.contains('could not find') ||
          message.contains('does not exist') ||
          message.contains('schema cache'));
}

/// True only when the server has no `create_selection_project` yet. A refusal
/// (no role, plan limit, empty title) or a failure is never read as "missing".
bool isMissingSelectionProjectFunction(PostgrestException e) {
  if (SupabaseCompat.isAccessDenied(e)) return false;
  final code = (e.code ?? '').toUpperCase();
  if (code == 'PGRST202' || code == '42883') return true;
  return _isAbsent(e, 'create_selection_project');
}

/// True only when the server has no `selection_private_details` table yet.
bool isMissingSelectionPrivateDetails(PostgrestException e) {
  if (SupabaseCompat.isAccessDenied(e)) return false;
  final code = (e.code ?? '').toUpperCase();
  if (code == 'PGRST205' || code == '42P01') return true;
  return _isAbsent(e, 'selection_private_details');
}

/// True only when the server has no `get_selection_manager_contact` yet.
bool isMissingSelectionManagerContactFunction(PostgrestException e) {
  if (SupabaseCompat.isAccessDenied(e)) return false;
  final code = (e.code ?? '').toUpperCase();
  if (code == 'PGRST202' || code == '42883') return true;
  return _isAbsent(e, 'get_selection_manager_contact');
}

/// The one way the app creates a selection, from the catalogue and from a
/// profile alike.
class SelectionCreateService {
  const SelectionCreateService(this._sb);

  final SupabaseClient _sb;

  /// Creates the selection with its profiles and project details in one
  /// server transaction. Role and plan limits are checked by the server.
  ///
  /// On a server that is not updated yet the selection is created the old
  /// way, with the same checks, and the result says that the project details
  /// were not stored. Nothing is ever written to the tables directly.
  Future<SelectionCreateResult> create({
    required SelectionDraft draft,
    required List<String> profileIds,
    required String requestId,
  }) async {
    try {
      final id = await _sb.rpc(
        'create_selection_project',
        params: {
          'p_title': draft.title,
          'p_profile_ids': profileIds,
          'p_request_video_intro': draft.requestVideoIntro,
          'p_video_intro_requirements': draft.videoIntroRequirements,
          'p_brand_name': draft.brandName,
          'p_location': draft.location,
          'p_project_dates': draft.projectDates,
          'p_project_roles': draft.projectRoles,
          'p_client_name': draft.clientName,
          'p_budget': draft.budget,
          'p_request_id': requestId,
        },
      );
      return SelectionCreateResult(
        selectionId: (id ?? '').toString(),
        details: SelectionDetailsOutcome.saved,
      );
    } on PostgrestException catch (e) {
      if (!isMissingSelectionProjectFunction(e)) rethrow;
    }

    final id = await _sb.rpc(
      'create_selection_with_items',
      params: {
        'p_title': draft.title,
        'p_profile_ids': profileIds,
        'p_request_video_intro': draft.requestVideoIntro,
        'p_video_intro_requirements': draft.videoIntroRequirements,
      },
    );
    return SelectionCreateResult(
      selectionId: (id ?? '').toString(),
      details: draft.hasProjectDetails
          ? SelectionDetailsOutcome.serverNotUpdated
          : SelectionDetailsOutcome.saved,
    );
  }

  /// Client and budget for the agent's own view of a selection. Never call
  /// this for the page a client opens by link.
  Future<SelectionPrivateDetails> fetchPrivateDetails(
    String selectionId,
  ) async {
    if (selectionId.isEmpty) return const SelectionPrivateDetails();

    String text(Object? value) => (value ?? '').toString().trim();

    try {
      final row = await _sb
          .from('selection_private_details')
          .select('client_name,budget')
          .eq('selection_id', selectionId)
          .maybeSingle();
      return SelectionPrivateDetails(
        clientName: text(row?['client_name']),
        budget: text(row?['budget']),
      );
    } on PostgrestException catch (e) {
      if (!isMissingSelectionPrivateDetails(e)) rethrow;
    }

    // Server without selection_project_details.sql: the two values are still
    // kept in the selection row.
    try {
      final row = await _sb
          .from('selections')
          .select('client_name,budget')
          .eq('id', selectionId)
          .maybeSingle();
      return SelectionPrivateDetails(
        clientName: text(row?['client_name']),
        budget: text(row?['budget']),
      );
    } on PostgrestException catch (e) {
      if (SupabaseCompat.isAccessDenied(e)) rethrow;
      if (!SupabaseCompat.isMissingAnyColumn(e, const [
        'client_name',
        'budget',
      ])) {
        rethrow;
      }
      return const SelectionPrivateDetails();
    }
  }

  /// The manager's personal email and phone for the page of a selection.
  /// The server answers only a signed-in viewer whom the manager follows and
  /// who follows the manager; for everyone else, and on a server that does
  /// not have the function yet, there is nothing to show.
  Future<SelectionManagerContact> fetchManagerContact(
    String selectionId,
  ) async {
    if (selectionId.isEmpty) return const SelectionManagerContact();

    String text(Object? value) => (value ?? '').toString().trim();

    try {
      final rows = await _sb.rpc(
        'get_selection_manager_contact',
        params: {'p_selection_id': selectionId},
      );
      if (rows is! List || rows.isEmpty) {
        return const SelectionManagerContact();
      }
      final row = Map<String, dynamic>.from(rows.first as Map);
      return SelectionManagerContact(
        email: text(row['email']),
        phone: text(row['phone']),
      );
    } on PostgrestException catch (e) {
      if (isMissingSelectionManagerContactFunction(e)) {
        return const SelectionManagerContact();
      }
      rethrow;
    }
  }
}

final selectionCreateServiceProvider = Provider<SelectionCreateService>((ref) {
  return SelectionCreateService(ref.read(supabaseProvider));
});

final selectionPrivateDetailsProvider = FutureProvider.autoDispose
    .family<SelectionPrivateDetails, String>((ref, selectionId) {
      return ref
          .watch(selectionCreateServiceProvider)
          .fetchPrivateDetails(selectionId);
    });

/// Whether somebody is signed in on the page of a selection. A guest is
/// never even asked about the manager's personal contacts.
final selectionViewerSignedInProvider = Provider<bool>((ref) {
  return ref.watch(currentUserIdProvider) != null;
});

final selectionManagerContactProvider = FutureProvider.autoDispose
    .family<SelectionManagerContact, String>((ref, selectionId) {
      return ref
          .watch(selectionCreateServiceProvider)
          .fetchManagerContact(selectionId);
    });
