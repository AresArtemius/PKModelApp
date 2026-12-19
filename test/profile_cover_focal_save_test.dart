import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/supabase_provider.dart';
import 'package:modelapp/features/profile/my_profile_controller.dart';
import 'package:modelapp/features/profile/profile_model.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// EDT-07: the editor finds where the cover should be framed, but the save
/// that also moves media never sent that point, so a new cover kept the
/// framing of the previous one. The only transport is a MockClient; nothing
/// leaves the test process.
void main() {
  /// Saves [profile] the way the editor does and returns the row that was
  /// sent to the server.
  Future<Map<String, dynamic>> sentBySave(MyProfileState profile) async {
    final writes = <Map<String, dynamic>>[];
    final sb = SupabaseClient(
      'https://example.invalid',
      'test',
      httpClient: MockClient((request) async {
        Object body = const <Object>[];
        if (request.method != 'GET') {
          final sent = Map<String, dynamic>.from(
            jsonDecode(request.body) as Map,
          );
          writes.add(sent);
          body = {'id': 'p1', ...sent};
        }
        // The data client reads the request back from the response.
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(sb.dispose);
    final container = ProviderContainer(
      overrides: [
        supabaseProvider.overrideWithValue(sb),
        // An empty id keeps the controller off the live channel, which
        // would otherwise try to open a real connection.
        currentUserIdProvider.overrideWithValue(''),
        isAdminProvider.overrideWith((ref) async => true),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(myProfileProvider.notifier)
        .saveProfileWithPendingMedia(
          profile: profile,
          newPhotoUrls: const <String>[],
          newVideoUrls: const <String>[],
          newVideoPreviewUrls: const <String>[],
        );
    return writes.single;
  }

  MyProfileState profile({
    String id = 'p1',
    String status = 'approved',
    String cover = 'a.jpg',
    String pendingCover = '',
  }) => MyProfileState.fromMap({
    'id': id,
    'user_id': '',
    'full_name': 'Fixture Model',
    'profile_type': 'model',
    'status': status,
    'photo_urls': ['a.jpg', 'b.jpg'],
    'cover_photo_url': cover,
    'cover_photo_focal_x': 0.4,
    'cover_photo_focal_y': -0.2,
    'pending_photo_urls': [if (pendingCover.isNotEmpty) pendingCover],
    'pending_cover_photo_url': pendingCover,
    'pending_cover_photo_focal_x': -0.6,
    'pending_cover_photo_focal_y': 0.3,
  });

  test('a cover picked among published photos keeps its point', () async {
    final sent = await sentBySave(profile(cover: 'b.jpg'));

    expect(sent['cover_photo_url'], 'b.jpg');
    expect(sent['cover_photo_focal_x'], 0.4);
    expect(sent['cover_photo_focal_y'], -0.2);
    expect(sent['pending_cover_photo_url'], '');
  });

  test('publishing the pending cover brings its point along', () async {
    final sent = await sentBySave(profile(pendingCover: 'n.jpg'));

    expect(sent['photo_urls'], ['a.jpg', 'b.jpg', 'n.jpg']);
    expect(sent['cover_photo_url'], 'n.jpg');
    expect(sent['cover_photo_focal_x'], -0.6);
    expect(sent['cover_photo_focal_y'], 0.3);
    expect(sent['pending_cover_photo_url'], '');
    // Nothing is pending any more: the pending point is back at its default.
    expect(sent['pending_cover_photo_focal_x'], 0);
    expect(sent['pending_cover_photo_focal_y'], -0.72);
  });

  test('a profile under review keeps the two points apart', () async {
    final sent = await sentBySave(
      profile(status: 'pending', pendingCover: 'n.jpg'),
    );

    expect(sent['photo_urls'], ['a.jpg', 'b.jpg']);
    expect(sent['cover_photo_url'], 'a.jpg');
    expect(sent['cover_photo_focal_x'], 0.4);
    expect(sent['cover_photo_focal_y'], -0.2);
    expect(sent['pending_cover_photo_url'], 'n.jpg');
    expect(sent['pending_cover_photo_focal_x'], -0.6);
    expect(sent['pending_cover_photo_focal_y'], 0.3);
  });

  test('a new profile keeps the point of a photo still uploading', () async {
    final sent = await sentBySave(profile(id: '', status: 'pending'));

    expect(sent['cover_photo_url'], 'a.jpg');
    expect(sent['cover_photo_focal_x'], 0.4);
    expect(sent['cover_photo_focal_y'], -0.2);
    // The picked photo has no address yet; its point waits for it.
    expect(sent['pending_cover_photo_url'], '');
    expect(sent['pending_cover_photo_focal_x'], -0.6);
    expect(sent['pending_cover_photo_focal_y'], 0.3);
  });

  test('points outside the picture are brought back to its edge', () {
    final payload = coverFocalPayloadFor(
      MyProfileState.fromMap({
        'id': 'p1',
        'cover_photo_focal_x': 7,
        'cover_photo_focal_y': -3,
        'pending_cover_photo_focal_x': -9,
        'pending_cover_photo_focal_y': 4,
      }),
      publishImmediately: false,
    );

    expect(payload, {
      'cover_photo_focal_x': 1.0,
      'cover_photo_focal_y': -1.0,
      'pending_cover_photo_focal_x': -1.0,
      'pending_cover_photo_focal_y': 1.0,
    });
  });
}
