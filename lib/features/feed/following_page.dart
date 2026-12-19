import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router.dart';
import '../../ui/brand/design_tokens.dart';
import '../../ui/brand/studio_theme.dart';
import '../profile/audience_frame.dart';
import 'follow_button.dart';
import 'follow_service.dart';

class FollowingPage extends ConsumerWidget {
  const FollowingPage({super.key, this.followers = false});
  final bool followers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    final provider = followListProvider(followers ? 'followers' : 'following');
    final hint = followers
        ? (ru
              ? 'Эти люди следят за вашими публикациями.'
              : 'These people follow your posts.')
        : (ru
              ? 'Публикации этих аккаунтов попадают в ленту.'
              : 'Posts from these accounts appear in your feed.');
    final note = AppText.small.copyWith(color: c.muted, fontSize: 13);
    return AudienceFrame(
      tab: followers ? AudienceTab.followers : AudienceTab.following,
      body: ref
          .watch(provider)
          .when(
            loading: () =>
                Center(child: CircularProgressIndicator(color: c.accent)),
            error: (_, _) => ListView(
              padding: const EdgeInsets.only(top: 32),
              children: [
                Text(
                  ru
                      ? 'Не удалось загрузить список'
                      : 'Could not load the list',
                  style: note.copyWith(color: c.accent),
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: () => ref.invalidate(provider),
                  child: Text(ru ? 'Повторить' : 'Retry'),
                ),
              ],
            ),
            data: (items) => ListView.builder(
              padding: const EdgeInsets.only(top: 16, bottom: 32),
              itemCount: items.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  final empty = followers
                      ? (ru ? 'Подписчиков пока нет.' : 'No followers yet.')
                      : (ru
                            ? 'Пока никого. Подписаться можно на странице аккаунта или в анкете.'
                            : 'Nobody yet. Follow an account from its page or a profile.');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(items.isEmpty ? empty : hint, style: note),
                  );
                }
                final item = items[index - 1];
                final tag = item.accountTag.isEmpty
                    ? ''
                    : '@${item.accountTag}';
                final title = item.name.isNotEmpty
                    ? item.name
                    : tag.isNotEmpty
                    ? tag
                    : (ru ? 'Аккаунт' : 'Account');
                final role = _typeLabel(item.accountType, ru);
                return DecoratedBox(
                  key: ValueKey(item.userId),
                  decoration: BoxDecoration(
                    border: index == items.length
                        ? null
                        : Border(bottom: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => context.push(
                            Routes.accountLocation(
                              tag: item.accountTag,
                              userId: item.userId,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              children: [
                                _Avatar(url: item.avatarUrl, name: item.name),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        style: AppText.bodyStrong.copyWith(
                                          color: c.ink,
                                          height: 1.25,
                                          letterSpacing: -.4,
                                        ),
                                      ),
                                      if (tag.isNotEmpty && tag != title)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 3,
                                          ),
                                          child: Text(tag, style: note),
                                        ),
                                      if (role.isNotEmpty)
                                        Text(role, style: note),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FollowButton(
                        userId: item.userId,
                        showCount: false,
                        listName: title,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
    );
  }

  static String _typeLabel(String type, bool ru) {
    return switch (type) {
      'user' => ru ? 'Участник' : 'Talent',
      'casting_director' => ru ? 'Кастинг-директор' : 'Casting director',
      'casting_agent' => ru ? 'Кастинг-агент' : 'Casting agent',
      'director_producer' => ru ? 'Режиссёр / продюсер' : 'Director / producer',
      'brand_client' => ru ? 'Бренд / клиент' : 'Brand / client',
      'agency' => ru ? 'Агентство' : 'Agency',
      'production_agency' => ru ? 'Продакшн' : 'Production',
      'photo_video' => ru ? 'Фото / видео' : 'Photo / video',
      'scout_booker' => ru ? 'Скаут / букер' : 'Scout / booker',
      _ => '',
    };
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.name});
  final String url, name;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first)
        .join()
        .toUpperCase();
    final fallback = ColoredBox(
      color: c.veil,
      child: Center(
        child: initials.isEmpty
            ? Icon(Icons.person_outline_rounded, color: c.muted)
            : Text(
                initials,
                textScaler: TextScaler.noScaling,
                style: AppText.bodyStrong.copyWith(color: c.muted),
              ),
      ),
    );
    return ExcludeSemantics(
      child: ClipOval(
        child: SizedBox.square(
          dimension: 50,
          child: url.trim().isEmpty
              ? fallback
              : CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  placeholder: (_, _) => fallback,
                  errorWidget: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}
