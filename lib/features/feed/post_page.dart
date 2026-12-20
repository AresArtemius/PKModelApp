import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth_providers.dart';
import '../../core/router.dart';
import '../../ui/brand/public_page_frame.dart';
import '../../ui/brand/ui_constants.dart';
import '../../ui/brand/studio_theme.dart';
import 'feed_page.dart';
import 'feed_service.dart';

/// One post on its own page (/post/:id): what a shared link opens.
/// From here the author's name leads to the account page with «Подписаться».
class PostPage extends ConsumerWidget {
  const PostPage({super.key, required this.postId});

  final String postId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final scope = 'post:$postId';
    // A guest may read a post published for everyone. The feed is closed to
    // them, so their way on is to sign in and come back here.
    final signedIn = ref.watch(isAuthenticatedProvider);
    final feed = ref.watch(feedControllerProvider(scope));
    final post = feed.posts.isEmpty ? null : feed.posts.first;

    Widget body;
    if (feed.loading && post == null) {
      body = const Padding(
        padding: EdgeInsets.all(Tokens.s16),
        child: Skeleton(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(width: 160, height: 20),
              SizedBox(height: Tokens.s12),
              SkeletonBox(height: 80),
              SizedBox(height: Tokens.s12),
              SkeletonBox(height: 240),
            ],
          ),
        ),
      );
    } else if (post == null && feed.error != null) {
      // A failed request is not a missing post: it says so and can be
      // tried again, without a word about who may see the post.
      body = Padding(
        padding: const EdgeInsets.all(Tokens.s24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ru ? 'Не удалось загрузить пост' : 'Could not load the post',
              style: AppText.h2.copyWith(color: context.studio.ink),
            ),
            const SizedBox(height: Tokens.s8),
            Text(
              ru
                  ? 'Проверьте соединение и попробуйте ещё раз.'
                  : 'Check your connection and try again.',
              style: AppText.small.copyWith(color: context.studio.muted),
            ),
            const SizedBox(height: Tokens.s16),
            FilledButton(
              key: const ValueKey('post-retry'),
              onPressed: ref.read(feedControllerProvider(scope).notifier).refresh,
              child: Text(ru ? 'Повторить' : 'Retry'),
            ),
          ],
        ),
      );
    } else if (post == null) {
      body = Padding(
        padding: const EdgeInsets.all(Tokens.s24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ru ? 'Пост не найден' : 'Post not found',
              style: AppText.h2.copyWith(color: context.studio.ink),
            ),
            const SizedBox(height: Tokens.s8),
            Text(
              signedIn
                  ? (ru
                        ? 'Он удалён или доступен только подписчикам автора.'
                        : 'It was deleted or is visible to the author’s followers only.')
                  : (ru
                        ? 'Он удалён или доступен только подписчикам автора. Если вы подписаны, войдите в аккаунт.'
                        : 'It was deleted or is visible to the author’s followers only. If you follow the author, sign in.'),
              style: AppText.small.copyWith(color: context.studio.muted),
            ),
            const SizedBox(height: Tokens.s16),
            if (signedIn)
              OutlinedButton(
                onPressed: () => context.go(Routes.feed),
                child: Text(ru ? 'В ленту' : 'Open feed'),
              )
            else
              OutlinedButton(
                key: const ValueKey('post-sign-in'),
                onPressed: () =>
                    context.go(PublicPageFrame.loginWithReturn(context)),
                child: Text(ru ? 'Войти' : 'Sign in'),
              ),
          ],
        ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.only(bottom: Tokens.s48),
        children: [FeedPostCard(post: post, last: true, openComments: true)],
      );
    }

    return PublicPageFrame(
      currentIndex: 5,
      useStudio: true,
      onBack: signedIn ? () => context.go(Routes.feed) : null,
      backLabel: ru ? 'Лента' : 'Feed',
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: body,
        ),
      ),
    );
  }
}
