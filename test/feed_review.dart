// Local, offline layout review. Run explicitly with flutter test (see docs/issues_1_2_0.md).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' show MockClientHandler;
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/appearance_provider.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/core/tab_alerts.dart';
import 'package:modelapp/features/castings/castings_provider.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:modelapp/core/supabase_provider.dart';
import 'package:modelapp/features/feed/feed_page.dart';
import 'package:modelapp/features/feed/feed_service.dart';
import 'package:modelapp/features/feed/post_page.dart';
import 'package:modelapp/features/feed/follow_service.dart';
import 'package:modelapp/features/feed/following_page.dart';
import 'package:modelapp/features/castings/casting_model.dart';
import 'package:modelapp/features/profile/publication_service.dart';
import 'package:modelapp/features/profile/publications_page.dart';
import 'public_account_review.dart' as fixture;

const _previews = String.fromEnvironment('STUDIO_PREVIEWS');
const _assets = String.fromEnvironment('FEED_PHOTOS');
const _photo = 'https://example.invalid/portrait-';
const _post = '/post/demo';
const _caption =
    'Новая серия для FORMA. Люблю этот свет и чистые линии в кадре.';
const _comment = 'Какая пластика в движении! Особенно нравится второй кадр.';
const _person = {
  'user_id': 'artist',
  'full_name': 'Анна Орлова',
  'avatar_url': '${_photo}0',
  'account_tag': 'anna.orlova',
  'account_type': 'user',
};

class LocalFeedActions extends FeedService {
  LocalFeedActions() : super(fixture.sb);
  final saved = <String>{};
  final liked = <String>{};
  @override
  Future<void> save(String postId) async {
    saved.add(postId);
  }

  @override
  Future<void> like(String postId) async {
    liked.add(postId);
  }
}

Map<String, dynamic> _row(
  String kind, {
  int count = 3,
  bool huge = false,
  bool locked = false,
  bool fromProfile = true,
}) => {
  'id': 'demo',
  'kind': kind,
  'author_id': 'artist',
  'author_name': huge ? 'Александра Александрова-Кузнецова' : 'Анна Орлова',
  'author_tag': 'anna.orlova',
  'author_avatar_url': '${_photo}0',
  'created_at': DateTime.now()
      .subtract(const Duration(hours: 2))
      .toIso8601String(),
  'body': kind == 'casting' ? 'Ищем моделей для новой коллекции.' : _caption,
  'visibility': locked ? 'followers' : 'public',
  'comments_enabled': !locked,
  'like_count': huge ? 125 : 24,
  'comment_count': huge ? 17 : 1,
  'repost_count': huge ? 12 : 2,
  if (kind == 'casting') ...{
    'city': 'Москва',
    'casting_id': 'campaign',
    'casting_title': 'Весенняя кампания',
  },
  if (kind == 'media' && fromProfile) ...{
    'profile_id': 'profile',
    'profile_name': 'Анна Орлова',
  },
  if (kind == 'media' || kind == 'text')
    'media': [
      for (var i = 0; i < count; i++) {'type': 'image', 'url': '$_photo$i'},
    ],
};

Future<void> _screen(
  WidgetTester t,
  String name, {
  bool loading = false,
}) async {
  if (!loading) await t.pumpAndSettle();
  if (_previews.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('feed-review')),
  );
  final image = await screen.toImage();
  try {
    await expectLater(
      image,
      matchesGoldenFile('$_previews/Feed-After/$name.png'),
    );
  } finally {
    image.dispose();
  }
}

Future<void> mountFeed(
  WidgetTester tester, {
  String path = Routes.feed,
  bool dark = false,
  double width = 390,
  bool guest = false,
  bool fromProfile = true,
  bool failOnce = false,
  bool failComments = false,
  // The comments fail the first time and load on the next request.
  bool failCommentsOnce = false,
  bool empty = false,
  bool emptySaved = false,
  bool locked = false,
  bool huge = false,
  String kind = 'media',
  int? videoPosition,
  int count = 3,
  String lang = 'ru',
  double scale = 1,
  Completer<void>? loading,
  LocalFeedActions? actions,
  FollowService? follows,
  PublicationService? publisher,
  List<Override> extra = const [],
  Override? viewerOverride,
  Override? accountOverride,
  List<RouteBase> shellRoutes = const [],
  List<RouteBase> outsideRoutes = const [],
  MockClientHandler? mockHandler,
  bool admin = false,
  bool settle = true,
  AdminDashboardCounts counts = const AdminDashboardCounts(safety: 1),
}) async {
  final viewer = guest ? null : 'viewer';
  fixture.handle = (req) async {
    final rpc = req.url.pathSegments.last;
    if (rpc == 'get_feed' && loading != null) await loading.future;
    final commentsFail =
        rpc == 'list_post_comments' && (failComments || failCommentsOnce);
    if ((rpc == 'get_feed' && failOnce) || commentsFail) {
      failOnce = false;
      if (commentsFail) failCommentsOnce = false;
      return http.Response(
        jsonEncode({'code': 'TEST', 'message': 'offline'}),
        400,
        request: req,
      );
    }
    final scope = rpc == 'get_feed' ? jsonDecode(req.body)['p_scope'] : null;
    final rows = switch (rpc) {
      'get_feed'
          when !empty &&
              !(scope == 'saved' &&
                  emptySaved &&
                  actions?.saved.contains('demo') != true) =>
        [
          {
            ..._row(
              kind,
              count: count,
              huge: huge,
              locked: locked,
              fromProfile: fromProfile,
            ),
            if (videoPosition != null)
              'media': [
                for (var i = 0; i < count; i++)
                  i == videoPosition
                      ? {
                          'type': 'video',
                          'url': 'https://example.invalid/clip.mp4',
                          'thumbnail_url': '$_photo$i',
                        }
                      : {'type': 'image', 'url': '$_photo$i'},
              ],
            'saved':
                scope == 'saved' || actions?.saved.contains('demo') == true,
          },
          if (scope == 'home' && !huge && !locked)
            {
              ..._row('casting'),
              'id': 'second',
              'author_name': 'FORMA Studio',
              'author_tag': 'forma',
              'author_id': 'brand',
              'author_avatar_url': '',
            },
        ],
      'list_post_comments' when !locked => [
        {
          'post_id': 'demo',
          'id': 'comment',
          'author_name': 'Кира Власова',
          'author_id': 'kira',
          'author_tag': 'kira',
          'body': _comment,
          'created_at': DateTime.now().toIso8601String(),
        },
      ],
      'list_follow_accounts' => [
        {..._person, 'i_follow': true},
      ],
      'follow_counts' => [
        {'i_follow': path == Routes.following},
      ],
      _ => [],
    };
    return http.Response.bytes(
      utf8.encode(jsonEncode(rows)),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  };
  if (mockHandler != null) fixture.handle = mockHandler;
  tester.view.physicalSize = Size(width, width == 320 ? 640 : 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  for (var i = 0; i < (count > 3 ? count : 3); i++) {
    final image = await tester.runAsync(() async {
      final bytes = _assets.isEmpty
          ? (await rootBundle.load(
              'assets/images/auth-hero.jpg',
            )).buffer.asUint8List()
          : await File('$_assets/$i.jpg').readAsBytes();
      return decodeImageFromList(bytes);
    });
    if (image == null) fail('Missing local photo');
    addTearDown(image.dispose);
    if (publisher != null) {
      final key = NetworkImage('$_photo$i');
      imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image.clone())),
        ),
      );
      addTearDown(() => imageCache.evict(key));
    }
    for (final (size, disk) in [(null, null), (180, 180), (180, 400)]) {
      final key = await ResizeImage.resizeIfNeeded(
        size,
        null,
        CachedNetworkImageProvider('$_photo$i', maxWidth: disk),
      ).obtainKey(ImageConfiguration.empty);
      imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image.clone())),
        ),
      );
      addTearDown(() => imageCache.evict(key));
    }
  }

  final router = GoRouter(
    initialLocation: path,
    routes: [
      ...outsideRoutes,
      ShellRoute(
        builder: (_, _, child) => AppShell(child: child),
        routes: [
          ...shellRoutes,
          GoRoute(
            path: Routes.me,
            builder: (_, _) => const Text('My account fixture'),
          ),
          GoRoute(
            path: '/@anna.orlova',
            builder: (_, _) => const Text('Public account fixture'),
          ),
          GoRoute(path: Routes.feed, builder: (_, _) => const FeedPage()),
          GoRoute(
            path: Routes.following,
            builder: (_, state) => FollowingPage(
              followers: state.uri.queryParameters['tab'] == 'followers',
            ),
          ),
          GoRoute(
            path: Routes.publications,
            builder: (_, _) => const PublicationsPage(),
          ),
        ],
      ),
      GoRoute(
        path: _post,
        builder: (_, _) => const PostPage(postId: 'demo'),
      ),
      GoRoute(
        path: Routes.authRequired,
        builder: (_, _) => const Text('Sign in'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...extra,
        initialAppearanceProvider.overrideWithValue(
          dark ? ThemeMode.dark : ThemeMode.light,
        ),
        accountOverride ?? currentUserProvider.overrideWithValue(null),
        appNotificationsRealtimeProvider.overrideWith((ref) {}),
        presenceHeartbeatProvider.overrideWith((ref) {}),
        onlineUsersProvider.overrideWith((ref) => Stream.value(<String>{})),
        chatListRealtimeProvider.overrideWith((ref) {}),
        tabAlertsSyncProvider.overrideWith((ref) {}),
        unreadChatCountProvider.overrideWith((ref) async => 0),
        unreadNotificationsCountProvider.overrideWithValue(AsyncData(0)),
        adminDashboardCountsProvider.overrideWith((ref) async => counts),
        actionableCastingsCountProvider.overrideWith((ref) async => 0),

        followSuggestionsProvider.overrideWith(
          (_) async => [
            FollowSuggestion.fromMap({
              ..._person,
              'city': 'Москва',
              'reason': 'city',
            }),
          ],
        ),
        castingsProvider.overrideWith(
          (_) async => [
            CastingModel.fromMap({
              'id': 'campaign',
              'title': 'Весенняя кампания',
              'dates': '2027-01-21',
              'fee': '25 000 ₽',
            }),
          ],
        ),
        if (follows != null) followServiceProvider.overrideWithValue(follows),
        if (publisher != null)
          publicationServiceProvider.overrideWithValue(publisher)
        else
          publicationOptionsProvider('viewer').overrideWith(
            (_) async => const PublicationOptions([
              PublicationProfile('profile', 'Анна Орлова', false, [], [
                ProjectDisclosure('id', 'Весенняя кампания'),
              ]),
            ], []),
          ),
        authSessionProvider.overrideWithValue(null),
        if (actions != null) feedServiceProvider.overrideWithValue(actions),
        supabaseProvider.overrideWithValue(fixture.sb),
        viewerOverride ?? currentUserIdProvider.overrideWithValue(viewer),
        isAdminProvider.overrideWith((_) async => admin),
        canCreateSelectionsProvider.overrideWith((_) async => admin),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: Locale(lang),
        theme: dark ? StudioPalette.darkTheme : StudioPalette.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('feed-review'),
            child: child!,
          ),
        ),
      ),
    ),
  );
  if (loading == null && settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  fixture.setupAccounts();
  for (final (w, dark, lang) in [
    (390, false, 'ru'),
    (390, true, 'ru'),
    (768, false, 'en'),
    (1440, true, 'ru'),
    (1440, false, 'ru'),
    (320, false, 'ru'),
  ]) {
    final id = '${dark ? 'dark' : 'light'}-$w';
    testWidgets('Feed $id', (t) async {
      await mountFeed(t, width: w.toDouble(), dark: dark, lang: lang);
      expect(find.text(_caption), findsOneWidget);
      await _screen(t, 'home-$id');
      if (w == 390) {
        await t.tap(find.text('Сохранённое'));
        await t.pumpAndSettle();
        expect(find.byIcon(Icons.bookmark_rounded), findsWidgets);
        await _screen(t, 'saved-$id');
      }
    });
  }
  testWidgets('Draft dismissal: keep editing or discard', (t) async {
    await mountFeed(t, width: 430, emptySaved: true);
    await t.tap(find.byTooltip('Новая публикация'));
    await t.pumpAndSettle();
    await t.enterText(
      find.byType(TextField).first,
      'Кадры со съёмки для нового каталога.',
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Подписчики'));
    await _screen(t, 'composer-light-430');
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    expect(find.text('Удалить черновик?'), findsOneWidget);
    await t.tap(find.text('Продолжить'));
    await t.pumpAndSettle();
    expect(find.text('Кадры со съёмки для нового каталога.'), findsOneWidget);
    expect(
      t
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Подписчики'))
          .selected,
      isTrue,
    );
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    await t.tap(find.text('Удалить'));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });
  const stress = bool.fromEnvironment('FEED_STRESS');
  if (stress) {
    testWidgets('Draft and followers only', (t) async {
      await mountFeed(t, dark: true);
      await t.tap(find.byTooltip('Новая публикация'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byType(TextField).first,
        'Кадры со съёмки для нового каталога.',
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Подписчики'));
      await _screen(t, 'composer-dark-390');
    });
  }
  testWidgets('Comment and repost, no publishing', (t) async {
    await mountFeed(t, kind: 'casting', dark: true);
    await t.tap(find.byTooltip('Комментарии').first);
    await t.pumpAndSettle();
    expect(find.text(_comment), findsOneWidget);
    await _screen(t, 'comments-dark-390');
    await t.tap(find.byTooltip('Поделиться в ленту').first);
    await _screen(t, 'repost-dark-390');
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await t.tap(find.byTooltip('Ещё').first);
    await _screen(t, 'menu-dark-390');
  });
  testWidgets('Following, followers', (t) async {
    await mountFeed(t, path: Routes.following, dark: true);
    await _screen(t, 'following-dark-390');
    await t.tap(find.text('Подписчики'));
    await t.pumpAndSettle();
    await _screen(t, 'followers-dark-390');
    expect(
      find.text('Эти люди следят за вашими публикациями.'),
      findsOneWidget,
    );
  });
  testWidgets('Profile privacy and posting', (t) async {
    await mountFeed(t, path: Routes.publications, dark: true);
    await _screen(t, 'privacy-dark-390');
  });
  testWidgets('Like on a separate post', (t) async {
    final actions = LocalFeedActions();
    await mountFeed(
      t,
      path: _post,
      dark: true,
      kind: 'casting',
      actions: actions,
    );
    await _screen(t, 'post-dark-390');
    await t.tap(find.byTooltip('Нравится').first);
    await t.pumpAndSettle();
    expect(actions.liked, contains('demo'));
    await _screen(t, 'post-after-like-390');
  });
  testWidgets('Save with previously empty saved list', (t) async {
    final actions = LocalFeedActions();
    await mountFeed(t, kind: 'casting', emptySaved: true, actions: actions);
    await t.tap(find.text('Сохранённое'));
    await t.pumpAndSettle();
    await t.tap(find.text('Все публикации'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Сохранить').first);
    await t.pumpAndSettle();
    expect(actions.saved, contains('demo'));
    await _screen(t, 'saved-action-390');
    await t.tap(find.text('Сохранённое'));
    await _screen(t, 'after-save-390');
  });
  testWidgets('Guest rendering in isolation without app redirects', (t) async {
    await mountFeed(t, path: _post, dark: true, guest: true, kind: 'casting');
    expect(
      find.text('Войдите, чтобы читать и писать комментарии'),
      findsOneWidget,
    );
    await _screen(t, 'guest-dark-390');
  });
  testWidgets('Restricted comments', (t) async {
    await mountFeed(t, path: _post, locked: true, kind: 'text', count: 0);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Поделиться в ленту'), findsNothing);
    await _screen(t, 'restricted-light-390');
  });
  testWidgets('Load, fail and retry, empty saved', (t) async {
    final wait = Completer<void>();
    await mountFeed(t, loading: wait, failOnce: true, emptySaved: true);
    await _screen(t, 'loading-light-390', loading: true);
    wait.complete();
    await t.pumpAndSettle();
    await _screen(t, 'failed-light-390');
    await t.tap(find.text('Повторить'));
    await t.pumpAndSettle();
    expect(find.text(_caption), findsOneWidget);
    await t.tap(find.text('Сохранённое'));
    await _screen(t, 'empty-saved-390');
    expect(find.text('Сохранённых постов нет'), findsOneWidget);
  });
  testWidgets('No subscriptions', (t) async {
    await mountFeed(t, empty: true);
    expect(find.text('Лента пока пуста'), findsOneWidget);
    await _screen(t, 'empty-home-390');
  });
  testWidgets('Five photos in manual post', (t) async {
    await mountFeed(t, count: 5, kind: 'media', fromProfile: false);
    expect(find.text('+2'), findsOneWidget);
    await _screen(t, 'album-390');
    await t.tap(find.text('+2'));
    await t.pumpAndSettle();
    expect(find.text('Фото 4 из 5'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('media-item-4')));
    await t.pumpAndSettle();
    expect(find.text('Фото 5 из 5'), findsOneWidget);
    await _screen(t, 'album-tap-390');
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    expect(find.text('+2'), findsOneWidget);
  });
  for (final count in [1, 2, 3]) {
    testWidgets('Tap selected photo of $count', (t) async {
      await mountFeed(t, count: count, fromProfile: false);
      await _screen(t, 'series-$count-390');
      await t.tap(find.byKey(ValueKey('feed-photo-${count - 1}')));
      await t.pumpAndSettle();
      expect(find.text('Фото $count из $count'), findsOneWidget);
    });
  }
  testWidgets('Post unavailable after RPC error', (t) async {
    await mountFeed(t, path: _post, failOnce: true);
    await _screen(t, 'post-offline-390');
  });
  testWidgets('Cannot load comments', (t) async {
    await mountFeed(t, path: _post, failComments: true, kind: 'casting');
    await _screen(t, 'comments-offline-390');
  });

  if (stress) {
    for (final path in [Routes.feed, _post]) {
      testWidgets('High count $path', (t) async {
        await mountFeed(
          t,
          path: path,
          kind: 'casting',
          huge: true,
          width: 320,
          scale: 1.5,
        );
        await _screen(t, path == _post ? 'large-post-320' : 'large-feed-320');
      });
    }
    for (final lang in ['ru', 'en']) {
      testWidgets('Large composer $lang', (t) async {
        await mountFeed(t, empty: true, width: 320, scale: 1.5, lang: lang);
        await t.tap(
          find.byTooltip(lang == 'ru' ? 'Новая публикация' : 'New post'),
        );
        await _screen(t, 'large-editor-$lang-320');
      });
    }
    testWidgets('Repost with keyboard', (t) async {
      await mountFeed(t, kind: 'casting', width: 320);
      await t.tap(find.byTooltip('Поделиться в ленту').first);
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 290);
      await _screen(t, 'repost-keyboard-320');
    });
  }
}
