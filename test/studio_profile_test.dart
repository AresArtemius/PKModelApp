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
import 'package:http/testing.dart';
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/core/tab_alerts.dart';
import 'package:modelapp/features/castings/casting_model.dart';
import 'package:modelapp/features/castings/castings_provider.dart';
import 'package:modelapp/features/catalog/agent_workspace.dart';
import 'package:modelapp/features/catalog/model_data.dart';
import 'package:modelapp/features/catalog/model_profile_page.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/feed/follow_service.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/brand_theme.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _previews = String.fromEnvironment('STUDIO_PREVIEWS');
const _photo = 'https://example.invalid/photo.jpg';
const _name = 'Александра Волкова';
const _folder = AgentFolder(
  id: '1',
  title: 'Весенняя кампания',
  containsProfile: true,
);

Map<String, dynamic> _profile({bool media = true, String name = _name}) => {
  'id': 'demo',
  'user_id': 'owner',
  'full_name': name,
  'height': 175,
  'city': 'Москва',
  'age': 25,
  'status': 'approved',
  'bust': 88,
  'waist': 62,
  'hips': 90,
  'shoe_size': 39,
  'resume':
      'Съёмки для каталогов и рекламных кампаний. Опыт работы на подиуме.',
  'photo_urls': media ? [_photo, '$_photo?side', '$_photo?look'] : [],
  'photo_category_labels': ['Портрет', 'Портфолио', 'Снэпы'],
  'video_urls': media ? ['https://example.invalid/a.mp4'] : [],
  'video_preview_urls': [_photo],
  'video_category_labels': ['Видео'],
};
Map<String, dynamic>? _row;
int _failures = 0;
// What the page asked the server to record as profile events.
final _tracked = <Map<String, dynamic>>[];

Future<void> _show(
  WidgetTester tester,
  Brightness brightness,
  double width, {
  bool agent = false,
  double scale = 1,
  String lang = 'ru',
  Map<String, dynamic>? data,
  bool hidden = false,
  int failures = 0,
  String path = '/p/demo',
}) async {
  _row = hidden ? null : (data ?? _profile());
  _failures = failures;
  _tracked.clear();
  tester.view.physicalSize = Size(width, width == 320 ? 640 : 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final image = await tester.runAsync(() async {
    final bytes = _previews.isEmpty
        ? (await rootBundle.load(
            'assets/images/auth-hero.jpg',
          )).buffer.asUint8List()
        : await File(
            '$_previews/Three-Frames-A/assets/03-woman.png',
          ).readAsBytes();
    return decodeImageFromList(bytes);
  });
  if (image == null) fail('No studio fixture');
  addTearDown(image.dispose);
  for (final url in [_photo, '$_photo?side', '$_photo?look']) {
    for (final size in [null, 180, 360, 1000]) {
      final provider = ResizeImage.resizeIfNeeded(
        size,
        null,
        CachedNetworkImageProvider(
          url,
          maxWidth: size == 180 || size == 360 ? size : null,
        ),
      );
      final key = await provider.obtainKey(ImageConfiguration.empty);
      imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image.clone())),
        ),
      );
    }
  }
  final router = GoRouter(
    initialLocation: path,
    routes: [
      GoRoute(
        path: Routes.publicModel,
        builder: (_, state) =>
            ModelProfilePage(modelId: state.pathParameters['id']!),
      ),
      ...appRoutes.whereType<GoRoute>().where(
        (r) => r.path == Routes.modelPhotos || r.path == Routes.modelVideo,
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(null),
        appNotificationsRealtimeProvider.overrideWith((ref) {}),
        presenceHeartbeatProvider.overrideWith((ref) {}),
        onlineUsersProvider.overrideWith((ref) => Stream.value(<String>{})),
        chatListRealtimeProvider.overrideWith((ref) {}),
        tabAlertsSyncProvider.overrideWith((ref) {}),
        unreadChatCountProvider.overrideWith((ref) async => 0),
        unreadNotificationsCountProvider.overrideWithValue(AsyncData(0)),
        adminDashboardCountsProvider.overrideWith(
          (ref) async => const AdminDashboardCounts(safety: 1),
        ),
        actionableCastingsCountProvider.overrideWith((ref) async => 0),

        authSessionProvider.overrideWithValue(null),
        currentUserIdProvider.overrideWithValue(agent ? 'agent' : null),
        isAdminProvider.overrideWith((_) async => false),
        canCreateSelectionsProvider.overrideWith((_) async => agent),
        followCountsProvider.overrideWith((_, _) async => FollowCounts.empty),
        agentFoldersProvider.overrideWith((_) async => [_folder]),
        agentFoldersForProfileProvider.overrideWith((_, _) async => [_folder]),
        agentModelNoteProvider.overrideWith(
          (_, _) async => 'Готова к выездным съёмкам',
        ),
        castingsProvider.overrideWith(
          (_) async => [
            CastingModel.fromMap({'id': 'demo', 'title': 'Весенняя кампания'}),
          ],
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: Locale(lang),
        theme: brightness == Brightness.dark
            ? StudioPalette.darkTheme
            : StudioPalette.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('profile-screen'),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _snapshot(WidgetTester tester, String name) async {
  if (_previews.isEmpty) return;
  for (final element in find.byType(Image).evaluate()) {
    await tester.runAsync(
      () => precacheImage((element.widget as Image).image, element),
    );
  }
  await tester.pumpAndSettle();
  final screen = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('profile-screen')),
  );
  final image = await screen.toImage(
    pixelRatio: screen.size.width < 600 ? 1.5 : 1,
  );
  try {
    await expectLater(
      image,
      matchesGoldenFile('$_previews/Profile-After/$name.png'),
    );
  } finally {
    image.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader(kBrandFontFamily);
    for (final style in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/GolosText-$style.ttf'));
    }
    await font.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
      httpClient: MockClient((req) async {
        if (req.method == 'GET' && req.url.path.endsWith('/profiles')) {
          if (_failures > 0) {
            _failures--;
            return http.Response('{"message":"offline"}', 400, request: req);
          }
          return http.Response(
            jsonEncode([if (_row != null) _row]),
            200,
            request: req,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.method == 'POST' &&
            req.url.path.endsWith('/profile_analytics_events')) {
          _tracked.add(jsonDecode(req.body) as Map<String, dynamic>);
        }
        return http.Response('[]', 200, request: req);
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  // ANL-05: the owner's own openings and a moderator's from the admin desk
  // were recorded as views of the profile. The signed-in viewer in this
  // fixture is the account "agent".
  for (final (who, signedIn, ownerId, path, views) in [
    ('a guest', false, 'owner', '/p/demo', 1),
    ('another account', true, 'owner', '/p/demo', 1),
    ('the owner', true, 'agent', '/p/demo', 0),
    ('a moderator from the admin desk', true, 'owner', '/p/demo?from=admin', 0),
  ]) {
    testWidgets('opening by $who is recorded as $views view(s)', (
      tester,
    ) async {
      await _show(
        tester,
        Brightness.light,
        390,
        agent: signedIn,
        data: {..._profile(), 'user_id': ownerId},
        path: path,
      );
      expect(
        [
          for (final event in _tracked)
            (event['profile_id'], event['event_type']),
        ],
        List.filled(views, ('demo', 'profile_view')),
      );
    });
  }
  for (final theme in Brightness.values) {
    for (final width in [390, 1440]) {
      testWidgets('profile ${theme.name} $width', (tester) async {
        await _show(tester, theme, width.toDouble());
        final tab = find.text('Фото 3');
        expect(tab, findsOneWidget);
        final title = find.text(_name);
        final info = find.textContaining('25 лет · 175 см · Москва');
        final palette = theme == Brightness.dark
            ? StudioPalette.night
            : StudioPalette.wine;
        expect(tester.widget<Text>(title).style!.color, palette.ink);
        expect(tester.widget<Text>(info).style!.color, palette.muted);
        expect(
          tester.getBottomLeft(title).dy,
          lessThan(tester.getTopLeft(info).dy),
        );
        expect(
          tester.getBottomLeft(info).dy,
          lessThan(tester.getTopLeft(tab).dy),
        );
        if (width == 390) {
          expect(
            tester.getBottomLeft(find.byType(Hero).first).dy,
            lessThan(tester.getTopLeft(title).dy),
          );
        }
        await _snapshot(tester, 'profile-${theme.name}-$width');
        await _tap(tester, find.text('Опыт'));
        if (width == 1440) {
          // Recreate the scrolled desktop view with tabs at the top.
          final barBottom = tester
              .getBottomLeft(find.byType(NavigationToolbar).first)
              .dy;
          final tabTop = tester.getTopLeft(find.text('Опыт')).dy;
          final coverTop = tester.getTopLeft(find.byType(Hero).first).dy;
          expect(tabTop - barBottom, greaterThanOrEqualTo(24));
          expect(coverTop - barBottom, greaterThanOrEqualTo(32));
          expect((tabTop - coverTop).abs(), lessThan(10));
        }
        await _snapshot(tester, 'about-${theme.name}-$width');
      });
    }
    testWidgets('no photos, empty tabs, long name ${theme.name}', (
      tester,
    ) async {
      const longName = 'Александра Сергеевна Волкова-Смирнова';
      await _show(
        tester,
        theme,
        320,
        data: _profile(media: false, name: longName),
      );
      expect(tester.getTopLeft(find.text(longName)).dy, lessThan(100));
      expect(find.text('Фото/видео пока не добавлены'), findsOneWidget);
      await _tap(tester, find.text('Видео 0'));
      expect(find.text('Видео пока нет'), findsOneWidget);
      expect(find.text('В подборку'), findsNothing);
    });
    testWidgets('agent panel ${theme.name}', (tester) async {
      await _show(
        tester,
        theme,
        390,
        agent: true,
        data: _profile(media: false),
      );
      expect(find.text('Пригласить на кастинг'), findsOneWidget);
      expect(find.text('В ленту'), findsNothing);
      await _snapshot(tester, 'agent-${theme.name}-390');
      await tester.drag(find.byType(ListView).first, const Offset(0, -620));
      await tester.pumpAndSettle();
      expect(find.text('Готова к выездным съёмкам'), findsOneWidget);
      await _snapshot(tester, 'facts-${theme.name}-390');
    });
    testWidgets('unavailable ${theme.name}', (tester) async {
      await _show(tester, theme, 390, hidden: true);
      expect(find.text('АНКЕТА НЕ НАЙДЕНА'), findsOneWidget);
      expect(find.text(_name), findsNothing);
      expect(find.byType(CachedNetworkImage), findsNothing);
    });
  }
  testWidgets('gallery opens at selected image, next then escape', (
    tester,
  ) async {
    await _show(tester, Brightness.dark, 390);
    await _tap(tester, find.text('Портфолио'));
    expect(find.text('Фото 2 из 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('Фото 3 из 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(_name), findsOneWidget);
  });
  testWidgets('English tablet and video', (tester) async {
    await _show(tester, Brightness.light, 768, lang: 'en', scale: 1.5);
    await tester.drag(find.byType(ListView).first, const Offset(0, -550));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Videos 1'));
    expect(find.text('Video'), findsOneWidget);
    await _tap(tester, find.text('Photos 3'));
    expect(find.text('Portrait'), findsOneWidget);
  });
  // PRF-01–07 (docs/issues_1_2_0.md). These were separate diagnostics behind
  // PROFILE_DIAGNOSTICS until the defects were fixed; now they always run.
  group('Profile diagnostics', () {
      testWidgets('offline and retry', (tester) async {
        await _show(tester, Brightness.dark, 390, failures: 1);
        expect(find.text(_name), findsNothing);
        await _tap(tester, find.text('ПОВТОРИТЬ'));
        expect(find.text(_name), findsOneWidget);
      });
      testWidgets('offline: a second failure keeps the retry', (tester) async {
        await _show(tester, Brightness.light, 390, failures: 2);
        await _tap(tester, find.text('ПОВТОРИТЬ'));
        expect(find.text(_name), findsNothing);
        await _tap(tester, find.text('ПОВТОРИТЬ'));
        expect(find.text(_name), findsOneWidget);
      });
      testWidgets('agent tools', (tester) async {
        await _show(
          tester,
          Brightness.dark,
          390,
          agent: true,
          data: _profile(media: false),
        );

        await _tap(tester, find.text('Пригласить на кастинг'));
        expect(find.byType(TextField), findsOneWidget);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          startsWith('Здравствуйте!'),
          reason: 'The invitation text follows the app language.',
        );
      });
      testWidgets('agent tools in English', (tester) async {
        await _show(
          tester,
          Brightness.light,
          390,
          agent: true,
          lang: 'en',
          data: _profile(media: false),
        );
        await _tap(tester, find.text('Invite to a casting'));
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          startsWith('Hello!'),
        );
      });
      testWidgets('compact large print', (tester) async {
        await _show(tester, Brightness.light, 320, scale: 1.5);
        await tester.drag(find.byType(ListView).first, const Offset(0, -350));
        await tester.pumpAndSettle();
        final tab = find.text('Опыт');
        expect(tester.getTopRight(tab).dx, lessThanOrEqualTo(320));
      });
      testWidgets('wide agent', (tester) async {
        await _show(tester, Brightness.dark, 1000, agent: true);
      });

      testWidgets('cover and photo labels stay paired', (tester) async {
        await _show(
          tester,
          Brightness.dark,
          390,
          data: {..._profile(), 'cover_photo_url': '$_photo?side'},
        );
        expect(
          tester
              .widget<CachedNetworkImage>(find.byType(CachedNetworkImage).first)
              .imageUrl,
          '$_photo?side',
        );
        expect(
          tester.getTopLeft(find.text('Портфолио')).dx,
          lessThan(tester.getTopLeft(find.text('Портрет')).dx),
        );
      });
      test(
        'repeated or blank categories and previews preserve their positions',
        () {
          final model = ModelVm.fromMap({
            ..._profile(),
            'photo_category_labels': ['Портрет', 'Портрет', 'Снэпы'],
            'video_urls': ['a', 'b', 'c'],
            'video_preview_urls': ['', _photo, _photo],
            'video_category_labels': ['Видео', 'Видео', 'Визитка'],
          });
          expect(
            [
              model.photoCategoryLabels,
              model.videoPreviewUrls,
              model.videoCategoryLabels,
            ],
            [
              ['Портрет', 'Портрет', 'Снэпы'],
              ['', _photo, _photo],
              ['Видео', 'Видео', 'Визитка'],
            ],
          );
        },
      );
      test('a blank or repeated file leaves with its own label', () {
        final model = ModelVm.fromMap({
          ..._profile(),
          'photo_urls': [_photo, '', '$_photo?side', _photo],
          'photo_category_labels': ['Портрет', 'Лишняя', 'Снэпы', 'Повтор'],
          'cover_photo_url': '$_photo?side',
        });
        expect(model.photoUrls, [_photo, '$_photo?side']);
        expect(model.photoCategoryLabels, ['Портрет', 'Снэпы']);
        expect(model.displayPhotoUrls, ['$_photo?side', _photo]);
        expect(model.displayPhotoCategoryLabels, ['Снэпы', 'Портрет']);
      });
      test('a cover outside the list has no label of its own', () {
        final model = ModelVm.fromMap({
          ..._profile(),
          'cover_photo_url': '$_photo?cover',
        });
        expect(model.displayPhotoUrls.first, '$_photo?cover');
        expect(model.displayPhotoCategoryLabels, [
          '',
          'Портрет',
          'Портфолио',
          'Снэпы',
        ]);
      });
      testWidgets('showreel counted once', (tester) async {
        await _show(
          tester,
          Brightness.light,
          390,
          data: {
            ..._profile(),
            'showreel_url': 'https://example.invalid/a.mp4',
            'showreel_preview_url': _photo,
          },
        );
        expect(find.text('Видео 1'), findsOneWidget);
      });
      testWidgets('a separate showreel is one more video', (tester) async {
        await _show(
          tester,
          Brightness.light,
          390,
          data: {
            ..._profile(),
            'showreel_url': 'https://example.invalid/reel.mp4',
            'showreel_preview_url': _photo,
          },
        );
        expect(find.text('Видео 2'), findsOneWidget);
      });
  });
}
