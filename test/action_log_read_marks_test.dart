import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/core/profile_action_log_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The action journal is readable by admins only. The recipient of a chat
/// message used to mark its journal entries as read with a direct update,
/// which matches no rows for an ordinary account. The server function does it
/// now; the direct update stays for a server that has no such function.
/// The only transport is a MockClient; nothing leaves the test process.
void main() {
  http.Response answer(http.Request request, String body, int status) =>
      http.Response.bytes(
        utf8.encode(body),
        status,
        request: request,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  SupabaseClient client(
    List<http.Request> seen,
    http.Response Function(http.Request request) respond,
  ) {
    final sb = SupabaseClient(
      'https://example.invalid',
      'test',
      httpClient: MockClient((request) async {
        seen.add(request);
        return respond(request);
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(sb.dispose);
    return sb;
  }

  String name(http.Request request) =>
      '${request.method} ${request.url.pathSegments.last}';

  test('read marks go through the server function, with the chat id', () async {
    final seen = <http.Request>[];
    final sb = client(seen, (request) => answer(request, '1', 200));

    await ProfileActionLogService(
      sb,
    ).markChatMessagesRead(chatId: ' chat-1 ', readerUserId: 'reader');

    expect(seen.map(name), ['POST mark_chat_action_logs_read']);
    expect(jsonDecode(seen.single.body), {'p_chat_id': 'chat-1'});
  });

  test('a server without the function gets the direct update', () async {
    final seen = <http.Request>[];
    final sb = client(
      seen,
      (request) => request.method == 'POST'
          ? answer(
              request,
              '{"code":"PGRST202","message":"Could not find the function '
                  'public.mark_chat_action_logs_read(p_chat_id) in the schema cache"}',
              404,
            )
          : answer(request, '[]', 200),
    );

    await ProfileActionLogService(
      sb,
    ).markChatMessagesRead(chatId: 'chat-1', readerUserId: 'reader');

    expect(seen.map(name), [
      'POST mark_chat_action_logs_read',
      'PATCH profile_action_logs',
    ]);
    final query = seen.last.url.queryParameters;
    expect(query['related_table'], 'eq.selection_chat_messages');
    expect(query['related_text'], 'eq.chat-1');
    expect(query['actor_user_id'], 'neq.reader');
    expect(jsonDecode(seen.last.body)['status'], 'read');
  });

  test('another refusal of the function is not followed by a direct update', () async {
    final seen = <http.Request>[];
    final sb = client(
      seen,
      (request) =>
          answer(request, '{"code":"57014","message":"timeout"}', 500),
    );

    await ProfileActionLogService(
      sb,
    ).markChatMessagesRead(chatId: 'chat-1', readerUserId: 'reader');

    expect(seen.map(name), ['POST mark_chat_action_logs_read']);
  });

  test('an empty chat id sends nothing', () async {
    final seen = <http.Request>[];
    final sb = client(seen, (request) => answer(request, '1', 200));

    await ProfileActionLogService(
      sb,
    ).markChatMessagesRead(chatId: '  ', readerUserId: 'reader');

    expect(seen, isEmpty);
  });
}
