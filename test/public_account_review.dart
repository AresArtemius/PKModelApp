// Local, offline layout review. Run explicitly with flutter test (see docs/issues_1_2_0.md).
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
import 'package:modelapp/features/castings/castings_provider.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:modelapp/core/supabase_provider.dart';
import 'package:modelapp/features/profile/public_account_profile_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'editor_review.dart' as fixture;

const _previews = String.fromEnvironment('STUDIO_PREVIEWS');
const _photo = 'https://example.invalid/photo.jpg';
Future<void> snapshot(WidgetTester tester, String name) async {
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
      matchesGoldenFile('$_previews/Public-Account-After/$name.png'),
    );
  } finally {
    image.dispose();
  }
}

late SupabaseClient sb;
late MockClientHandler handle;

Future<GoRouter> showAccount(
  WidgetTester tester, {
  double width = 390,
  double scale = 1,
  String lang = 'ru',
  Brightness brightness = Brightness.light,
  String? viewer = 'visitor',
  bool byId = false,
  String? errorOn,
  // While this answers true the request named by [errorOn] fails; a test
  // turns it off to let a retry succeed.
  bool Function()? broken,
  String errorCode = 'TEST',
  bool empty = false,
  int profiles = 2,
  bool hasPost = false,
  bool following = false,
  Map<String, dynamic> account = const {},
  Map<String, dynamic> postData = const {},
  List<Override> extra = const [],
}) async {
  final id = byId ? 'id:owner' : 'kira';
  handle = (req) async {
    final path = req.url.pathSegments.last;
    if (errorOn == path && (broken?.call() ?? true)) {
      return http.Response(
        jsonEncode({'code': errorCode, 'message': 'demo failure'}),
        400,
        request: req,
      );
    }
    final rows = switch (path) {
      'get_public_account_profile' || 'get_public_account_profile_by_id' => [
        if (!empty)
          {
            'user_id': 'owner',
            'account_tag': byId ? '' : 'kira',
            if (!byId) ...{
              'full_name': 'Кира Власова',
              'avatar_url': _photo,
              'company_name': 'FORMA',
              'account_position': 'Букер',
              'account_type': RegistrationAccountType.scoutBooker.storageValue,
              'city': 'Москва',
              'country': 'Россия',
              'bio':
                  'Подбираю моделей для съёмок каталогов, рекламных кампаний и показов.',
              'website': 'forma.example.invalid',
              'social_url': '@forma vk.com/forma_demo',
            },
            ...account,
          },
      ],
      'follow_counts' => [
        {'i_follow': following},
      ],
      // Answers page by page, as the server does for offset and limit.
      'catalog_profiles' => [
        for (
          var i = int.tryParse(req.url.queryParameters['offset'] ?? '') ?? 0,
              end =
                  i +
                  (int.tryParse(req.url.queryParameters['limit'] ?? '') ??
                      profiles);
          i < profiles && i < end;
          i++
        )
          {
            'id': 'model$i',
            'full_name': i == 0
                ? 'Марк Белов'
                : i < 12
                ? 'Лев Миронов'
                : 'Анкета $i',
            'cover_photo_url': i == 0 ? '$_photo?man' : '$_photo?child',
            'profile_roles': ['model'],
            'city': 'Москва',
          },
      ],
      'get_feed' when hasPost => [
        {
          'id': 'post',
          'author_id': 'owner',
          'author_name': 'Кира Власова',
          'author_tag': 'kira',
          'kind': 'text',
          'body': 'Новая съёмка для FORMA.',
          'visibility': 'public',
          'created_at': '2026-12-10T09:00:00Z',
          ...postData,
        },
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

  tester.view.physicalSize = Size(width, width == 320 ? 640 : 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  for (final (url, asset) in [
    (_photo, '03-woman.png'),
    ('$_photo?man', '02-man.png'),
    ('$_photo?child', '01-child.png'),
  ]) {
    final image = await tester.runAsync(() async {
      final bytes = _previews.isEmpty
          ? (await rootBundle.load(
              'assets/images/auth-hero.jpg',
            )).buffer.asUint8List()
          : await File('$_previews/Three-Frames-A/assets/$asset').readAsBytes();
      return decodeImageFromList(bytes);
    });
    if (image == null) fail('No studio fixture');
    addTearDown(image.dispose);

    final key = await CachedNetworkImageProvider(
      url,
    ).obtainKey(ImageConfiguration.empty);
    imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(
        Future.value(ImageInfo(image: image.clone())),
      ),
    );
  }
  final path = byId ? '/u/owner' : '/@kira';
  final router = GoRouter(
    initialLocation: path,
    routes: [
      GoRoute(
        path: path,
        builder: (_, _) => PublicAccountProfilePage(rawTag: id),
      ),
      for (final route in [
        Routes.login,
        Routes.authRequired,
        Routes.search,
        Routes.me,
        '${Routes.publicModelPrefix}model0',
      ])
        GoRoute(path: route, builder: (_, _) => Text(route)),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...extra,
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
        supabaseProvider.overrideWithValue(sb),
        currentUserIdProvider.overrideWithValue(viewer),
        isAdminProvider.overrideWith((_) async => false),
        canCreateSelectionsProvider.overrideWith((_) async => false),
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
  return router;
}

void setupAccounts() {
  fixture.setupEditor();
  setUpAll(() {
    sb = SupabaseClient(
      'https://example.invalid',
      'test',
      httpClient: MockClient((req) => handle(req)),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
  });
  tearDownAll(() => sb.dispose());
}

Future<void> openTab(WidgetTester tester, String id) async {
  final tab = find.byKey(ValueKey('account-tab-$id'));
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

void main() {
  setupAccounts();
  for (final (name, width, viewer, mode, scale, lang) in [
    ('guest', 390, null, Brightness.light, 1.0, 'ru'),
    ('visitor-light', 390, 'visitor', Brightness.light, 1.0, 'ru'),
    ('visitor', 390, 'visitor', Brightness.dark, 1.0, 'ru'),
    ('owner', 390, 'owner', Brightness.light, 1.0, 'ru'),
    ('tablet', 768, 'visitor', Brightness.light, 1.0, 'ru'),
    ('wide-light', 1440, 'visitor', Brightness.light, 1.0, 'ru'),
    ('wide', 1440, 'visitor', Brightness.dark, 1.0, 'ru'),
    ('small', 320, 'visitor', Brightness.light, 1.5, 'ru'),
    ('small-en', 320, 'visitor', Brightness.dark, 1.5, 'en'),
  ]) {
    testWidgets('Public account: $name', (tester) async {
      await showAccount(
        tester,
        width: width.toDouble(),
        brightness: mode,
        viewer: viewer,
        scale: scale,
        lang: lang,
      );
      expect(find.text('Кира Власова'), findsOneWidget);
      if (viewer == null) expect(find.text('Написать'), findsNothing);
      if (viewer == 'owner') expect(find.text('Подписаться'), findsNothing);
      await snapshot(tester, '$name-$width');
      if (name == 'visitor') {
        await openTab(tester, 'about');
        expect(find.text('Telegram'), findsOneWidget);
        await snapshot(tester, 'about-dark-390');
      }
    });
  }
  for (final follow in [true, false]) {
    testWidgets('Guest navigation: follow=$follow', (tester) async {
      final r = await showAccount(tester, viewer: null);
      await tester.tap(find.text(follow ? 'Подписаться' : 'Войти').last);
      await tester.pumpAndSettle();
      final uri = r.routeInformationProvider.value.uri;
      expect(uri.path, anyOf(Routes.authRequired, Routes.login));
      if (!follow) expect(uri.queryParameters['next'], '/@kira');
      debugPrint('destination: ${r.routeInformationProvider.value.uri}');
    });
  }
  for (final count in [0, 12]) {
    testWidgets('Posts after $count profiles', (tester) async {
      await showAccount(tester, profiles: count, hasPost: true);
      if (count > 0) await openTab(tester, 'posts');
      final post = find.textContaining('Новая съёмка', findRichText: true);
      expect(post, findsWidgets);
      debugPrint('Posts after $count: y=${tester.getTopLeft(post.first).dy}');
      await tester.ensureVisible(post.first);
      await tester.pumpAndSettle();
      await snapshot(tester, 'post-$count');
    });
  }
  for (final key in [
    'get_feed',
    'hidden',
    'unnamed',
    'catalog_profiles',
    'get_public_account_profile',
    'get_public_account_profile_by_id',
  ]) {
    testWidgets('State: $key', (tester) async {
      await showAccount(
        tester,
        byId: key == 'unnamed' || key.endsWith('_by_id'),
        empty: key == 'hidden',
        errorOn: key,
      );
      if (key == 'get_feed') await openTab(tester, 'posts');
      if (key == 'unnamed') await snapshot(tester, 'no-tag');
      debugPrint(
        '$key: ${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).join(' | ')}',
      );
    });
  }
  testWidgets('Initials and follow state', (tester) async {
    await showAccount(tester, account: {'avatar_url': ''}, following: true);
    await snapshot(tester, 'initials');
  });
  testWidgets('Posts in night mode', (tester) async {
    await showAccount(tester, brightness: Brightness.dark, hasPost: true);
    await openTab(tester, 'posts');
    await snapshot(tester, 'post-dark');
  });
}
