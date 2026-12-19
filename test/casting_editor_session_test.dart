import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/features/admin/casting_draft.dart';
import 'package:modelapp/features/castings/casting_reference_media.dart';
import 'package:modelapp/features/castings/casting_requirements.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// CAST-EDIT-01: files go to storage first and the casting row is written
/// after them. A save that fails half-way must not store the same file again
/// on the next attempt. The only transport is a MockClient; nothing leaves
/// the test process.
void main() {
  PendingCastingReferenceMedia file(String name) =>
      PendingCastingReferenceMedia(
        kind: CastingReferenceMediaKind.image,
        name: name,
        bytes: Uint8List.fromList(const [1, 2, 3]),
        contentType: 'image/jpeg',
        extension: 'jpg',
      );

  CastingDraft draftWith(List<PendingCastingReferenceMedia> files) =>
      CastingDraft()
        ..title = 'Fixture casting'
        ..description = 'Fixture brief'
        ..confirm(const <CastingRole>[])
        ..pending.addAll(files);

  /// A server that refuses the first [refused] writes of a casting row and
  /// records the rows it accepts.
  (SupabaseClient, List<Map<String, dynamic>>) server({int refused = 0}) {
    final rows = <Map<String, dynamic>>[];
    var left = refused;
    final sb = SupabaseClient(
      'https://example.invalid',
      'test',
      httpClient: MockClient((request) async {
        if (request.url.pathSegments.last != 'castings') {
          return http.Response('[]', 200, request: request);
        }
        if (left > 0) {
          left--;
          return http.Response(
            jsonEncode({'message': 'unavailable', 'code': '503'}),
            503,
            request: request,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        final body = jsonDecode(request.body);
        rows.add(
          Map<String, dynamic>.from((body is List ? body.first : body) as Map),
        );
        return http.Response('', 201, request: request);
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(sb.dispose);
    return (sb, rows);
  }

  CastingReferenceMedia stored(PendingCastingReferenceMedia item) =>
      CastingReferenceMedia(
        kind: item.kind,
        url: 'https://example.invalid/${item.name}',
        name: item.name,
      );

  List<String> names(Map<String, dynamic> row) => [
    for (final media in row['reference_media'] as List)
      (media as Map)['name'] as String,
  ];

  test('a batch that breaks in the middle is not stored twice', () async {
    final (sb, rows) = server();
    final sent = <String>[];
    var breakOnSecond = true;
    final session = CastingEditorSession(
      sb,
      upload: (item) async {
        if (item.name == 'b.jpg' && breakOnSecond) {
          breakOnSecond = false;
          throw StateError('offline');
        }
        sent.add(item.name);
        return stored(item);
      },
    );
    final draft = draftWith([file('a.jpg'), file('b.jpg'), file('c.jpg')]);

    await expectLater(session.save(draft), throwsStateError);
    expect(sent, ['a.jpg']);
    expect(rows, isEmpty, reason: 'nothing is written without all files');

    await session.save(draft);
    expect(
      sent,
      ['a.jpg', 'b.jpg', 'c.jpg'],
      reason: 'the file stored before the break is not sent again',
    );
    expect(rows, hasLength(1));
    expect(names(rows.single), ['a.jpg', 'b.jpg', 'c.jpg']);
  });

  test('a refused write keeps the stored files for the next attempt', () async {
    final (sb, rows) = server(refused: 1);
    final sent = <String>[];
    final session = CastingEditorSession(
      sb,
      upload: (item) async {
        sent.add(item.name);
        return stored(item);
      },
    );
    final draft = draftWith([file('a.jpg'), file('b.jpg')]);

    await expectLater(
      session.save(draft),
      throwsA(isA<PostgrestException>()),
    );
    expect(sent, ['a.jpg', 'b.jpg']);
    expect(rows, isEmpty);

    await session.save(draft);
    expect(sent, ['a.jpg', 'b.jpg'], reason: 'no file is stored a second time');
    expect(rows, hasLength(1));
    expect(names(rows.single), ['a.jpg', 'b.jpg']);
  });

  test('a file added after a failed attempt is the only one sent', () async {
    final (sb, rows) = server(refused: 1);
    final sent = <String>[];
    final session = CastingEditorSession(
      sb,
      upload: (item) async {
        sent.add(item.name);
        return stored(item);
      },
    );
    final draft = draftWith([file('a.jpg')]);

    await expectLater(
      session.save(draft),
      throwsA(isA<PostgrestException>()),
    );
    draft.pending.add(file('b.jpg'));
    await session.save(draft);

    expect(sent, ['a.jpg', 'b.jpg']);
    expect(names(rows.single), ['a.jpg', 'b.jpg']);
  });
}
