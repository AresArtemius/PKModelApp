import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/core/supabase_provider.dart';
import 'package:modelapp/features/admin/casting_agent_applications_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// ADM-23: an applicant whose account did not load used to look like an
/// applicant with an empty account, so a decision could be taken blind.
/// The only transport is a MockClient; nothing leaves the test process.
void main() {
  const applications = [
    {
      'id': 'a1',
      'user_id': 'u1',
      'status': 'pending',
      'comment': 'brand',
      'requested_account_type': 'brand',
      'created_at': '2026-12-15T08:18:00Z',
    },
  ];

  Future<List<CastingAgentApplication>> load(
    List<String> seen,
    (int, Object) Function(String table) answer,
  ) async {
    final sb = SupabaseClient(
      'https://example.invalid',
      'test',
      httpClient: MockClient((request) async {
        final table = request.url.pathSegments.last;
        seen.add(table);
        final (status, body) = answer(table);
        // The data client reads the request back from the response.
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          status,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(sb.dispose);
    final container = ProviderContainer(
      overrides: [supabaseProvider.overrideWithValue(sb)],
    );
    addTearDown(container.dispose);
    // Keep the auto-disposed provider alive until the read completes.
    final keepAlive = container.listen(
      castingAgentApplicationsProvider,
      (_, _) {},
    );
    addTearDown(keepAlive.close);
    return container.read(castingAgentApplicationsProvider.future);
  }

  test('the applicant account is shown when it loads', () async {
    final seen = <String>[];
    final items = await load(
      seen,
      (table) => table == 'user_profiles'
          ? (
              200,
              [
                {
                  'user_id': 'u1',
                  'full_name': 'Fixture Applicant',
                  'company_name': 'Fixture Studio',
                  'email': 'applicant@example.invalid',
                },
              ],
            )
          : (200, applications),
    );
    expect(seen, ['casting_agent_applications', 'user_profiles']);
    expect(items.single.owner.displayName, 'Fixture Applicant');
    expect(items.single.owner.companyName, 'Fixture Studio');
  });

  test('a failed account read is an error, not an empty account', () async {
    final seen = <String>[];
    await expectLater(
      load(
        seen,
        (table) => table == 'user_profiles'
            ? (503, {'message': 'offline', 'code': 'TEST'})
            : (200, applications),
      ),
      throwsA(isA<PostgrestException>()),
    );
    expect(seen, ['casting_agent_applications', 'user_profiles']);
  });

  test('a refused account read is an error too', () async {
    await expectLater(
      load(
        <String>[],
        (table) => table == 'user_profiles'
            ? (
                403,
                {
                  'code': '42501',
                  'message': 'permission denied for table user_profiles',
                },
              )
            : (200, applications),
      ),
      throwsA(isA<PostgrestException>()),
    );
  });

  test('an older schema without the account columns still lists', () async {
    final items = await load(
      <String>[],
      (table) => table == 'user_profiles'
          ? (
              400,
              {
                'code': '42703',
                'message': 'column user_profiles.position does not exist',
              },
            )
          : (200, applications),
    );
    expect(items.single.userId, 'u1');
    expect(items.single.owner.displayName, isEmpty);
  });

  test('an applicant without an account row keeps an empty account', () async {
    final items = await load(
      <String>[],
      (table) => table == 'user_profiles'
          ? (200, const <Object>[])
          : (200, applications),
    );
    expect(items.single.owner.displayName, isEmpty);
  });
}
