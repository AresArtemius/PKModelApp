import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/features/chat/chat_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// PRIV-02: a file sent in a chat goes to the private bucket or nowhere.
/// The only transport is a MockClient; nothing leaves the test process.
void main() {
  final bytes = Uint8List.fromList([1, 2, 3]);
  const path = 'fixture-user/chats/fixture-chat/1.jpg';

  SupabaseClient client(List<String> seen, http.Response Function() answer) {
    final sb = SupabaseClient(
      'https://example.invalid',
      'test',
      httpClient: MockClient((request) async {
        seen.add(request.url.path);
        return answer();
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(sb.dispose);
    return sb;
  }

  test('an upload returns a private storage address, not a link', () async {
    final seen = <String>[];
    final sb = client(
      seen,
      () => http.Response(
        jsonEncode({'Key': 'chat-media/$path'}),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    final address = await uploadChatMedia(
      sb,
      path: path,
      bytes: bytes,
      contentType: 'image/jpeg',
    );
    expect(address, 'storage://chat-media/$path');
    expect(seen, hasLength(1));
    expect(seen.single, contains('/object/chat-media/'));
  });

  test('without the private bucket the upload fails and nothing is sent '
      'to the public one', () async {
    final seen = <String>[];
    final sb = client(
      seen,
      () => http.Response(
        jsonEncode({
          'statusCode': '404',
          'error': 'Bucket not found',
          'message': 'Bucket not found',
        }),
        404,
        headers: {'content-type': 'application/json'},
      ),
    );
    await expectLater(
      uploadChatMedia(
        sb,
        path: path,
        bytes: bytes,
        contentType: 'image/jpeg',
      ),
      throwsA(isA<StorageException>()),
    );
    expect(seen, hasLength(1));
    expect(seen.where((p) => p.contains('profile-media')), isEmpty);
  });
}
