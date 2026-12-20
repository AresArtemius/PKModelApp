import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/core/account_profile_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Sign-up data is the user's own input. The account sync used to copy a
/// client or staff role from it into the role table when no role row existed.
/// The only transport is a MockClient; nothing leaves the test process.
void main() {
  for (final metadata in [
    {'account_type': 'agency'},
    {'role': 'casting_agent'},
    {'requested_account_type': 'brand_client'},
    {'role': 'admin'},
  ]) {
    test('the account sync writes no role for sign-up data $metadata', () async {
      final seen = <String>[];
      final sb = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((request) async {
          seen.add('${request.method} ${request.url.pathSegments.last}');
          // The data client reads the request back from the response.
          return http.Response.bytes(
            utf8.encode('[]'),
            request.method == 'GET' ? 200 : 201,
            request: request,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(sb.dispose);

      await AccountProfileService(sb).syncUser(
        User(
          id: '00000000-0000-4000-8000-000000000001',
          appMetadata: const {'provider': 'email'},
          userMetadata: metadata,
          aud: 'authenticated',
          email: 'someone@example.invalid',
          createdAt: '2026-12-01T00:00:00Z',
        ),
      );

      expect(seen, ['POST user_profiles']);
    });
  }
}
