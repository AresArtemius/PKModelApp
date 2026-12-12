import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase_provider.dart';

class ProjectDisclosure {
  const ProjectDisclosure(this.id, this.title, {this.allowed = false});
  final String id;
  final String title;
  final bool allowed;

  factory ProjectDisclosure.fromMap(Map row) => ProjectDisclosure(
    row['id'] as String,
    row['title'] as String,
    allowed: row['allowed'] == true,
  );
}

class PublicationProfile {
  const PublicationProfile(
    this.id,
    this.name,
    this.minor,
    this.photos,
    this.bookings,
  );
  final String id;
  final String name;
  final bool? minor;
  final List<String> photos;
  final List<ProjectDisclosure> bookings;

  factory PublicationProfile.fromMap(Map row) => PublicationProfile(
    row['id'] as String,
    row['name'] as String? ?? '',
    row['minor'] as bool?,
    List<String>.from(row['photos'] as List),
    (row['bookings'] as List).map((b) => ProjectDisclosure.fromMap(b)).toList(),
  );
}

class PublicationOptions {
  const PublicationOptions(this.profiles, this.projects);
  final List<PublicationProfile> profiles;
  final List<ProjectDisclosure> projects;
}

final publicationServiceProvider = Provider(
  (ref) => PublicationService(ref.watch(supabaseProvider)),
);

final publicationOptionsProvider = FutureProvider.autoDispose
    .family<PublicationOptions, String>(
      (ref, account) => ref.watch(publicationServiceProvider).load(account),
    );

class PublicationService {
  const PublicationService(this._sb);
  final SupabaseClient _sb;

  void _check(String account) {
    if (_sb.auth.currentUser?.id != account) {
      throw StateError('Account changed');
    }
  }

  Future<PublicationOptions> load(String account) async {
    _check(account);
    final data = await _sb.rpc('feed_my_publications') as Map;
    _check(account);
    if (data['account'] != account) throw StateError('Account changed');
    return PublicationOptions(
      (data['profiles'] as List)
          .map((p) => PublicationProfile.fromMap(p))
          .toList(),
      (data['projects'] as List)
          .map((c) => ProjectDisclosure.fromMap(c))
          .toList(),
    );
  }

  Future<void> allow(
    String account,
    ProjectDisclosure project,
    bool enabled,
  ) async {
    _check(account);
    await _sb.rpc(
      'feed_set_disclosure',
      params: {
        'p_casting': project.id,
        'p_title': project.title,
        'p_allowed': enabled,
      },
    );
  }

  Future<void> publish(
    String account,
    PublicationProfile profile, {
    String? photo,
    ProjectDisclosure? booking,
    required bool representative,
    required bool english,
  }) async {
    _check(account);
    if (profile.minor == null ||
        (profile.minor! && !representative) ||
        (photo == null) == (booking == null)) {
      throw StateError('Review required');
    }
    await _sb.rpc(
      'feed_publish_reviewed',
      params: {
        'p_profile': profile.id,
        'p_name': profile.name,
        'p_minor': profile.minor,
        'p_confirmed': true,
        'p_representative': representative,
        'p_english': english,
        'p_photo': photo,
        'p_casting': booking?.id,
        'p_title': booking?.title,
      },
    );
  }
}
