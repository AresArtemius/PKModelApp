import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/catalog/profile_media_viewer.dart';
import 'package:modelapp/features/feed/feed_album.dart';
import 'package:modelapp/features/feed/following_page.dart';
import 'package:modelapp/features/profile/publications_page.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'feed_review.dart' show LocalFeedActions, mountFeed;
import 'public_account_review.dart' show setupAccounts;
import 'studio_video_stub.dart';

void main() {
  setupAccounts();
  Finder tile(int index) => find.byKey(ValueKey('feed-photo-$index'));

  for (final n in [1, 2, 3]) {
    testWidgets(
      'Feed: $n frames use the full album, caption follows reactions',
      (t) async {
        await mountFeed(t, count: n, dark: true, fromProfile: false);
        final album = find.byType(FeedAlbum);
        expect(Theme.of(t.element(album)).brightness, Brightness.dark);
        final bounds = t.getRect(album);
        final cover = t.getRect(tile(0));
        expect(cover.topLeft, bounds.topLeft);
        expect(cover.bottom, bounds.bottom);
        expect(
          (t.getRect(tile(n - 1)).bottomRight - bounds.bottomRight).distance,
          lessThan(.001),
        );
        if (n == 1) {
          expect(cover, bounds);
          expect(
            t
                .widgetList<RawImage>(
                  find.descendant(of: album, matching: find.byType(RawImage)),
                )
                .single
                .fit,
            BoxFit.contain,
          );
        } else if (n == 2) {
          expect(t.getSize(tile(1)), cover.size);
        } else {
          final upper = t.getRect(tile(1)), lower = t.getRect(tile(2));
          expect(upper.left, lower.left);
          expect(upper.top, cover.top);
          expect(upper.bottom, lessThan(lower.top));
          expect(cover.width, greaterThan(upper.width));
        }
        expect(
          t.getTopLeft(find.textContaining('Новая серия')).dy,
          greaterThan(t.getCenter(find.byTooltip('Нравится').first).dy),
        );
        await t.tap(tile(n - 1));
        await t.pumpAndSettle();
        expect(find.text('Фото $n из $n'), findsOneWidget);
      },
    );
  }

  testWidgets('Hidden media retain order and close back at the same position', (
    t,
  ) async {
    final player = useVideoStub();
    await mountFeed(t, count: 5, videoPosition: 4);
    expect(find.text('Открыть анкету'), findsOneWidget);
    await t.drag(find.byType(FeedAlbum), const Offset(0, -95));
    await t.pumpAndSettle();
    final rect = t.getRect(tile(0));
    await t.tap(find.text('+2'));
    await t.pumpAndSettle();
    final gallery = t.widget<StudioMediaGallery>(
      find.byType(StudioMediaGallery),
    );
    expect(gallery.initialIndex, 3);
    expect(gallery.items.last.video, isTrue);
    expect(gallery.items.last.url, endsWith('clip.mp4'));
    expect(find.text('Фото 4 из 5'), findsOneWidget);
    expect(player.urls, isEmpty);
    await t.tap(find.byKey(const ValueKey('media-item-4')));
    await t.pump();
    await t.pump();
    expect(player.urls, [gallery.items.last.url]);
    player.events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 10),
        size: const Size(9, 16),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Видео 5 из 5'), findsOneWidget);
    expect(player.playing, isTrue);
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    expect(player.disposed, 1);
    expect(t.getRect(tile(0)), rect);
  });

  testWidgets(
    'Large type and keyboard: editor stays reachable, back protects draft',
    (t) async {
      await mountFeed(t, width: 320, scale: 1.5);
      expect(t.widget<Text>(find.text('Лента').first).maxLines, 1);
      await t.tap(find.byTooltip('Новая публикация'));
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 290);
      await t.enterText(find.byType(TextField).first, 'Кадр из серии');
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Опубликовать'));
      await t.pumpAndSettle();
      expect(
        t.getBottomLeft(find.text('Опубликовать')).dy,
        lessThanOrEqualTo(350),
      );
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.text('Продолжить'));
      await t.pumpAndSettle();
      expect(find.text('Кадр из серии'), findsOneWidget);
    },
  );

  // FEED-05: with the keyboard up on 320 × 640 the repost dialog overflowed by
  // 161 px and its actions were out of reach.
  testWidgets(
    'Repost with keyboard: caption, audience and actions stay in reach',
    (t) async {
      final actions = _Reposts();
      await mountFeed(t, kind: 'casting', width: 320, actions: actions);
      final dialog = find.byType(AlertDialog);
      Finder inDialog(Finder what) =>
          find.descendant(of: dialog, matching: what);
      Future<void> open() async {
        await t.tap(find.byTooltip('Поделиться в ленту').first);
        await t.pumpAndSettle();
        t.view.viewInsets = const FakeViewPadding(bottom: 290);
        await t.pumpAndSettle();
      }

      await open();
      await t.enterText(inDialog(find.byType(TextField)), 'Подпись к кастингу');
      await t.pumpAndSettle();
      await t.ensureVisible(inDialog(find.text('Подписчики')));
      await t.pumpAndSettle();
      await t.tap(inDialog(find.text('Подписчики')));
      await t.pumpAndSettle();
      expect(inDialog(find.text('Подпись к кастингу')), findsOneWidget);
      for (final action in ['Отмена', 'Поделиться']) {
        final button = inDialog(find.text(action));
        expect(button.hitTestable(), findsOneWidget);
        expect(
          t.getBottomLeft(button).dy,
          lessThanOrEqualTo(350),
          reason: '"$action" stays above the keyboard.',
        );
      }
      await t.tap(inDialog(find.text('Отмена')));
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(actions.sent, isEmpty, reason: 'Cancel publishes nothing.');

      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await open();
      await t.enterText(inDialog(find.byType(TextField)), 'Вторая подпись');
      await t.pumpAndSettle();
      await t.tap(inDialog(find.text('Поделиться')));
      await t.pumpAndSettle();
      expect(actions.sent, [('Вторая подпись', 'public')]);
    },
  );

  const postPage = '/post/demo';
  const castingText = 'Ищем моделей для новой коллекции.';

  // FEED-01: subscriptions and publication settings stayed white under the
  // dark shell. A page that is not given the Studio theme gets the old light
  // one, so the brightness seen by the page itself is the check.
  for (final (path, page) in [
    (Routes.following, FollowingPage),
    (Routes.publications, PublicationsPage),
  ]) {
    testWidgets('The dark theme reaches $path', (t) async {
      await mountFeed(t, path: path, dark: true);
      expect(
        Theme.of(t.element(find.byType(page))).brightness,
        Brightness.dark,
      );
    });
  }

  // FEED-04: with large type on a small phone the counters ran past the
  // edge, in the feed and on the page of one post alike.
  for (final path in [Routes.feed, postPage]) {
    testWidgets('Small phone, 150%: counters and actions fit – $path', (
      t,
    ) async {
      await mountFeed(
        t,
        path: path,
        kind: 'casting',
        huge: true,
        width: 320,
        scale: 1.5,
      );
      for (final count in ['125', '17', '12']) {
        expect(find.text(count), findsOneWidget, reason: count);
      }
      for (final action in ['Нравится', 'Комментарии', 'Сохранить']) {
        expect(find.byTooltip(action), findsOneWidget, reason: action);
      }
    });
  }

  // FEED-07: a like or a bookmark reached the home feed and the bookmarks
  // only. On the page of one post nothing changed, and a bookmark made in
  // the feed left an already opened «Сохранённое» empty.
  testWidgets('A like on the page of one post shows at once', (t) async {
    final actions = LocalFeedActions();
    await mountFeed(t, path: postPage, kind: 'casting', actions: actions);
    expect(find.text('24'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    await t.tap(find.byTooltip('Нравится').first);
    await t.pumpAndSettle();
    expect(actions.liked, contains('demo'));
    expect(find.text('25'), findsOneWidget);
    expect(find.text('24'), findsNothing);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
  });

  testWidgets('A bookmark made in the feed appears in open bookmarks', (
    t,
  ) async {
    final actions = LocalFeedActions();
    await mountFeed(t, kind: 'casting', emptySaved: true, actions: actions);
    await t.tap(find.text('Сохранённое'));
    await t.pumpAndSettle();
    expect(find.text('Сохранённых постов нет'), findsOneWidget);
    await t.tap(find.text('Все публикации'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Сохранить').first);
    await t.pumpAndSettle();
    expect(actions.saved, contains('demo'));
    await t.tap(find.text('Сохранённое'));
    await t.pumpAndSettle();
    expect(find.text('Сохранённых постов нет'), findsNothing);
    expect(find.byIcon(Icons.bookmark_rounded), findsWidgets);
  });

  testWidgets('A refused bookmark leaves the bookmarks as they were', (
    t,
  ) async {
    final actions = _RefusedSave();
    await mountFeed(t, kind: 'casting', emptySaved: true, actions: actions);
    await t.tap(find.text('Сохранённое'));
    await t.pumpAndSettle();
    await t.tap(find.text('Все публикации'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Сохранить').first);
    await t.pumpAndSettle();
    expect(actions.asked, 1);
    expect(find.byIcon(Icons.bookmark_rounded), findsNothing);
    await t.tap(find.text('Сохранённое'));
    await t.pumpAndSettle();
    expect(find.text('Сохранённых постов нет'), findsOneWidget);
  });

  // FEED-08: a failed request looked like a missing post, with a note about
  // deletion or followers only; failed comments could not be asked again.
  testWidgets('A post that failed to load can be asked again', (t) async {
    await mountFeed(t, path: postPage, kind: 'casting', failOnce: true);
    expect(find.text('Не удалось загрузить пост'), findsOneWidget);
    expect(find.text('Пост не найден'), findsNothing);
    expect(find.textContaining('подписчикам'), findsNothing);
    expect(find.textContaining('offline'), findsNothing);
    await t.tap(find.byKey(const ValueKey('post-retry')));
    await t.pumpAndSettle();
    expect(find.text(castingText), findsOneWidget);
    expect(find.text('Не удалось загрузить пост'), findsNothing);
  });

  testWidgets('A missing post is not called a failure', (t) async {
    await mountFeed(t, path: postPage, empty: true);
    expect(find.text('Пост не найден'), findsOneWidget);
    expect(find.byKey(const ValueKey('post-retry')), findsNothing);
  });

  // FEED-09, decision of 20.12: a guest may open a post published for
  // everyone. The feed stays closed to them, so the page offers sign-in
  // where a member gets the way back to the feed.
  testWidgets('A guest reads a public post and is not sent to the feed', (
    t,
  ) async {
    // The comments would fail if the page asked for them. For a guest it
    // does not ask (decision of 20.12): the server would give the texts
    // without their authors.
    await mountFeed(
      t,
      path: postPage,
      kind: 'casting',
      guest: true,
      failCommentsOnce: true,
    );
    final invite = find.byKey(const ValueKey('comments-sign-in'));
    expect(find.text(castingText), findsOneWidget);
    expect(find.byTooltip('Лента'), findsNothing);
    expect(
      find.text('Войдите, чтобы читать и писать комментарии'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('comments-retry')), findsNothing);
    expect(
      find.textContaining('Какая пластика', findRichText: true),
      findsNothing,
    );

    await t.ensureVisible(invite);
    await t.pumpAndSettle();
    await t.tap(invite);
    await t.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('A guest is not invited to comments that are off', (t) async {
    await mountFeed(
      t,
      path: postPage,
      kind: 'text',
      count: 0,
      guest: true,
      locked: true,
    );
    expect(find.text('Комментарии к этому посту выключены'), findsWidgets);
    expect(find.byKey(const ValueKey('comments-sign-in')), findsNothing);
  });

  testWidgets('A member keeps the way back to the feed and the comments', (
    t,
  ) async {
    await mountFeed(t, path: postPage, kind: 'casting');
    expect(find.text(castingText), findsOneWidget);
    expect(find.byTooltip('Лента'), findsOneWidget);
    expect(
      find.textContaining('Какая пластика', findRichText: true),
      findsWidgets,
    );
    expect(find.byKey(const ValueKey('comments-sign-in')), findsNothing);
  });

  testWidgets('A guest on a hidden or missing post is offered to sign in', (
    t,
  ) async {
    await mountFeed(
      t,
      path: postPage,
      guest: true,
      empty: true,
      outsideRoutes: [
        GoRoute(
          path: Routes.login,
          builder: (_, state) =>
              Text('login → ${state.uri.queryParameters['next']}'),
        ),
      ],
    );
    expect(find.text('Пост не найден'), findsOneWidget);
    expect(find.textContaining('войдите в аккаунт'), findsOneWidget);
    expect(find.text('В ленту'), findsNothing);
    await t.tap(find.byKey(const ValueKey('post-sign-in')));
    await t.pumpAndSettle();
    expect(find.text('login → /post/demo'), findsOneWidget);
  });

  testWidgets('Comments that failed to load can be asked again', (t) async {
    await mountFeed(
      t,
      path: postPage,
      kind: 'casting',
      failCommentsOnce: true,
    );
    expect(find.text('Не удалось загрузить комментарии'), findsOneWidget);
    expect(find.text(castingText), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('comments-retry')));
    await t.pumpAndSettle();
    expect(find.text('Не удалось загрузить комментарии'), findsNothing);
    expect(
      find.text('Какая пластика в движении! Особенно нравится второй кадр.'),
      findsOneWidget,
    );
  });
}

class _RefusedSave extends LocalFeedActions {
  int asked = 0;

  @override
  Future<void> save(String postId) async {
    asked++;
    throw StateError('refused');
  }
}

class _Reposts extends LocalFeedActions {
  final sent = <(String, String)>[];

  @override
  Future<void> repost({
    String? repostOf,
    String? profileId,
    String? castingId,
    String body = '',
    String visibility = 'public',
  }) async {
    sent.add((body, visibility));
  }
}
