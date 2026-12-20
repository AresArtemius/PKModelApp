import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/router.dart';
import '../../core/storage_image_variant.dart';
import '../../core/supabase_provider.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import 'profile_model.dart';

/// Profiles (models, actors…) this account represents — the ones visible
/// in the catalogue. Tapping opens the profile page.
class RepresentedProfile {
  const RepresentedProfile({
    required this.id,
    required this.name,
    required this.photoUrl,
    required this.role,
    required this.city,
  });

  final String id;
  final String name;
  final String photoUrl;
  final String role;
  final String city;

  String subtitle(AppLocalizations t) {
    final roleLabel = switch (profileTypeFromString(role)) {
      ProfessionalProfileType.model => t.profileTypeModel,
      ProfessionalProfileType.actor => t.profileTypeActor,
      ProfessionalProfileType.photographer => t.profileTypePhotographer,
      ProfessionalProfileType.videographer => t.profileTypeVideographer,
      ProfessionalProfileType.stylist => t.profileTypeStylist,
      ProfessionalProfileType.makeupArtist => t.profileTypeMakeupArtist,
      ProfessionalProfileType.hairStylist => t.profileTypeHairStylist,
    };
    return [
      if (role.isNotEmpty) roleLabel,
      if (city.isNotEmpty) city,
    ].join(' · ');
  }
}

const representedProfilesLimit = 12;

/// One page of the account's catalogue profiles, the newest first.
Future<List<RepresentedProfile>> fetchRepresentedProfiles(
  SupabaseClient sb,
  String userId, {
  int offset = 0,
}) async {
  final rows = await sb
      .from('catalog_profiles')
      .select('id,full_name,cover_photo_url,photo_urls,profile_roles,city')
      .eq('user_id', userId)
      .order('created_at', ascending: false)
      // Two profiles created at the same moment keep their places between
      // pages.
      .order('id', ascending: false)
      .range(offset, offset + representedProfilesLimit - 1);
  return (rows as List<dynamic>)
      .map((e) {
        final m = Map<String, dynamic>.from(e as Map);
        final photos = (m['photo_urls'] as List?)?.cast<String>() ?? const [];
        final cover = (m['cover_photo_url'] ?? '').toString().trim();
        final roles = (m['profile_roles'] as List?)?.cast<String>() ?? const [];
        return RepresentedProfile(
          id: (m['id'] ?? '').toString(),
          name: (m['full_name'] ?? '').toString().trim(),
          photoUrl: cover.isNotEmpty
              ? cover
              : (photos.isEmpty ? '' : photos.first),
          role: roles.isEmpty ? '' : roles.first,
          city: (m['city'] ?? '').toString().trim(),
        );
      })
      .toList(growable: false);
}

/// The first page; the page itself asks for the next ones.
final representedProfilesProvider = FutureProvider.family
    .autoDispose<List<RepresentedProfile>, String>((ref, userId) {
      return fetchRepresentedProfiles(ref.read(supabaseProvider), userId);
    });

class AccountProfilesSection extends StatelessWidget {
  const AccountProfilesSection({super.key, required this.items});

  final List<RepresentedProfile> items;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    return Column(
      children: [
        for (final p in items)
          InkWell(
            onTap: () => context.push('${Routes.publicModelPrefix}${p.id}'),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 77,
                      height: 91,
                      child: _ProfilePhoto(url: p.photoUrl),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name.isEmpty ? (ru ? 'Анкета' : 'Profile') : p.name,
                          style: AppText.bodyStrong.copyWith(
                            color: c.ink,
                            height: 1.25,
                          ),
                        ),
                        if (p.subtitle(t).isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            p.subtitle(t),
                            style: AppText.small.copyWith(
                              color: c.muted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, size: 20, color: c.muted),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ProfilePhoto extends StatelessWidget {
  const _ProfilePhoto({required this.url});
  final String url;
  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: context.studio.veil,
      child: Icon(Icons.person_outline_rounded, color: context.studio.muted),
    );
    if (url.isEmpty) return fallback;
    final thumb = storageImageVariant(url, width: 160);
    return CachedNetworkImage(
      imageUrl: thumb,
      fit: BoxFit.cover,
      placeholder: (_, _) => fallback,
      errorWidget: (_, _, _) => thumb == url
          ? fallback
          : CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => fallback,
            ),
    );
  }
}
