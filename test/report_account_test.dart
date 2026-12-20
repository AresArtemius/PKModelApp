import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/features/safety/safety_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ACC-10: what the app sends for a report on an account and how it reads the
// server's answer. A server that has no such function yet is told apart from
// a server that refuses.
void main() {
  Future<(SafetyService, List<http.Request>)> service(
    http.Response Function(http.Request req) answer, {
    bool signedIn = true,
  }) async {
    final sent = <http.Request>[];
    final client = SupabaseClient(
      'https://example.invalid',
      'fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((req) async {
        sent.add(req);
        return answer(req);
      }),
    );
    addTearDown(client.dispose);
    if (signedIn) {
      await client.auth.recoverSession(
        jsonEncode({
          'access_token': 'fixture',
          'token_type': 'bearer',
          'user': {
            'id': 'reporter',
            'aud': 'authenticated',
            'created_at': '2026-01-01T00:00:00Z',
          },
        }),
      );
    }
    return (SafetyService(client), sent);
  }

  http.Response refusal(http.Request req, int status, String code, String m) =>
      http.Response.bytes(
        utf8.encode(jsonEncode({'code': code, 'message': m})),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: req,
      );

  test('The report names the account, the reason and the note', () async {
    final (safety, sent) = await service(
      (req) => http.Response('', 204, request: req),
    );
    final filed = await safety.reportAccount(
      userId: ' owner ',
      reason: ' spam ',
      comment: '  sends ads  ',
    );
    expect(filed, isTrue);
    expect(sent.single.url.pathSegments.last, 'report_account');
    expect(jsonDecode(sent.single.body), {
      'p_user_id': 'owner',
      'p_reason': 'spam',
      'p_note': 'sends ads',
    });
  });

  test('A server without the function is not a refusal', () async {
    final (safety, _) = await service(
      (req) => refusal(
        req,
        404,
        'PGRST202',
        'Could not find the function public.report_account(p_note, p_reason, '
            'p_user_id) in the schema cache',
      ),
    );
    expect(await safety.reportAccount(userId: 'owner', reason: 'spam'), isNull);
  });

  for (final (name, status, code, message) in [
    (
      'the account cannot be reported',
      400,
      '22023',
      'cannot report this account',
    ),
    (
      'the caller has no right',
      403,
      '42501',
      'permission denied for function report_account',
    ),
    ('the server failed', 500, 'XX000', 'internal error'),
  ]) {
    test('A refusal stays a refusal – $name', () async {
      final (safety, _) = await service(
        (req) => refusal(req, status, code, message),
      );
      await expectLater(
        safety.reportAccount(userId: 'owner', reason: 'spam'),
        throwsA(isA<PostgrestException>()),
      );
    });
  }

  test('Nothing is sent without an account, a target or a reason', () async {
    final (guest, asGuest) = await service(
      (req) => http.Response('', 204, request: req),
      signedIn: false,
    );
    expect(await guest.reportAccount(userId: 'owner', reason: 'spam'), isFalse);
    expect(asGuest, isEmpty);

    final (safety, sent) = await service(
      (req) => http.Response('', 204, request: req),
    );
    expect(await safety.reportAccount(userId: ' ', reason: 'spam'), isFalse);
    expect(await safety.reportAccount(userId: 'owner', reason: ' '), isFalse);
    expect(sent, isEmpty);
  });
}
