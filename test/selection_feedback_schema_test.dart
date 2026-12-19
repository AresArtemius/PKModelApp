import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/supabase_compat.dart';
import 'package:modelapp/features/admin/selection_client_feedback.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// ADM-33: client answers that could not be read must not look like
/// "the client has not answered".
void main() {
  test('objects that are not installed yet count as an older schema', () {
    for (final error in const [
      PostgrestException(
        message:
            "Could not find the table 'public.selection_client_feedback' "
            'in the schema cache',
        code: 'PGRST205',
      ),
      PostgrestException(
        message:
            'Could not find the function '
            'public.get_selection_client_feedback(p_access_token, '
            'p_client_key, p_selection_id) in the schema cache',
        code: 'PGRST202',
      ),
      PostgrestException(
        message: 'relation "public.selection_client_feedback" does not exist',
        code: '42P01',
      ),
      PostgrestException(
        message: 'relation "public.selection_client_feedback" does not exist',
      ),
    ]) {
      expect(
        isMissingSelectionFeedbackSchema(error),
        isTrue,
        reason: error.message,
      );
    }
  });

  test('a refusal or a failure stays an error', () {
    for (final error in const [
      PostgrestException(
        message: 'permission denied for table selection_client_feedback',
        code: '42501',
      ),
      PostgrestException(
        message: 'permission denied for function get_selection_client_feedback',
        code: '42501',
      ),
      PostgrestException(
        message: 'permission denied for table selection_client_feedback',
      ),
      PostgrestException(
        message: 'canceling statement due to statement timeout',
        code: '57014',
      ),
      PostgrestException(message: 'JWT expired', code: 'PGRST301'),
      PostgrestException(message: 'offline', code: 'TEST'),
    ]) {
      expect(
        isMissingSelectionFeedbackSchema(error),
        isFalse,
        reason: error.message,
      );
    }
  });

  test('access denial is recognised by code or by text', () {
    expect(
      SupabaseCompat.isAccessDenied(
        const PostgrestException(message: 'whatever', code: '42501'),
      ),
      isTrue,
    );
    expect(
      SupabaseCompat.isAccessDenied(
        const PostgrestException(
          message: 'permission denied for table casting_agent_folders',
        ),
      ),
      isTrue,
    );
    expect(
      SupabaseCompat.isAccessDenied(
        const PostgrestException(
          message: "Could not find the table 'casting_agent_folders'",
          code: 'PGRST205',
        ),
      ),
      isFalse,
    );
  });
}
