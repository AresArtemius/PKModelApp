// Local, offline layout review. Run explicitly with flutter test (see docs/issues_1_2_0.md).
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
import 'package:modelapp/ui/brand/brand_theme.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:modelapp/features/profile/my_profile_edit_page.dart';
import 'package:modelapp/features/profile/profile_model.dart';
import 'package:modelapp/features/profile/profile_type_selection_page.dart';

const _previews = String.fromEnvironment('STUDIO_PREVIEWS');
const _photo = 'https://example.invalid/photo.jpg';
Future<void> showEditor(
  WidgetTester tester,
  Brightness brightness,
  double width, {
  required bool fresh,
  double scale = 1,
  String lang = 'ru',
  bool pickRole = false,
  String? focusField,
  bool admin = false,
  Map<String, dynamic> profile = const {},
}) async {
  final path = fresh ? Routes.myProfileNew : Routes.myProfileEdit;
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
    for (final size in [null, 360]) {
      final provider = ResizeImage.resizeIfNeeded(
        size,
        null,
        CachedNetworkImageProvider(url, maxWidth: size == 360 ? 720 : null),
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
    initialLocation: Routes.me,
    routes: [
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: path,
            builder: (context, state) => MyProfileEditPage(
              startBlank: fresh,
              focusField: focusField,
              initialProfileType: ProfessionalProfileType.model,
              initial: fresh
                  ? null
                  : MyProfileState.fromMap({
                      'id': 'demo',
                      'user_id': 'owner',
                      'full_name': 'Волкова Александра',
                      'profile_type': 'model',
                      'status': 'approved',
                      'height': 175,
                      'city': 'Москва',
                      'country': 'Россия',
                      'birth_date': '2001-02-01',
                      'bust': 88,
                      'hips': 90,
                      'waist': 62,
                      'shoe_size': 39,
                      'eye_color': 'Карие',
                      'hair_color': 'Русые',
                      'min_hourly_rate': 4000,
                      'unavailable_days': ['2027-01-21'],
                      'resume':
                          'Съёмки для каталогов и рекламных кампаний. Опыт работы на подиуме.',
                      'photo_urls': [_photo, '$_photo?side', '$_photo?look'],
                      'cover_photo_url': _photo,
                      'photo_category_labels': [
                        'Портрет',
                        'Портфолио',
                        'Снэпы',
                      ],
                      'video_urls': <String>[],
                      ...profile,
                    }),
            ),
          ),
          GoRoute(path: Routes.me, builder: (_, _) => const Text('Account')),
        ],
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
        currentUserIdProvider.overrideWithValue('owner'),
        isAdminProvider.overrideWith((_) async => admin),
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
  if (pickRole) {
    ProfileTypeSelectionPage.pick(tester.element(find.text('Account')));
  } else {
    router.push<void>(path);
  }
  await tester.pumpAndSettle();
}

Future<void> snapshotEditor(WidgetTester tester, String name) async {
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
      matchesGoldenFile('$_previews/Editor-After/$name.png'),
    );
  } finally {
    image.dispose();
  }
}

void setupEditor() {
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
        return http.Response('[]', 200, request: req);
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
}

void main() {
  setupEditor();
  for (final (width, dim, scale, lang) in [
    (390, false, 1.0, 'ru'),
    (390, true, 1.0, 'ru'),
    (1440, true, 1.0, 'ru'),
    (320, false, 1.5, 'ru'),
    (320, true, 1.5, 'en'),
    (768, false, 1.0, 'en'),
  ]) {
    if (width <= 390) {
      final roleName = 'roles-${dim ? "dark" : "light"}-$width';
      testWidgets(roleName, (tester) async {
        await showEditor(
          tester,
          dim ? Brightness.dark : Brightness.light,
          width.toDouble(),
          fresh: true,
          scale: scale,
          lang: lang,
          pickRole: true,
        );
        if (width == 390 && dim) {
          await snapshotEditor(tester, 'roles-create-dark-390');
        }
        expect(find.byType(ListTile), findsNWidgets(7));
      });
    }
    for (final fresh in [true, false]) {
      final mode = fresh ? 'create' : 'edit';
      final name = '$mode-${dim ? "dark" : "light"}-$width';
      testWidgets(name, (tester) async {
        await showEditor(
          tester,
          dim ? Brightness.dark : Brightness.light,
          width.toDouble(),
          fresh: fresh,
          scale: scale,
          lang: lang,
        );
        // Keep the historical diagnostic assertions, but follow the section
        // navigation introduced by the studio rather than the old long form.
        Future<void> tap(Finder widget) async {
          await tester.ensureVisible(widget);
          await tester.pumpAndSettle();
          await tester.tap(widget);
          await tester.pumpAndSettle();
        }

        if (width == 390 || width == 1440) {
          await snapshotEditor(tester, 'review-$name');
        }
        if (fresh) {
          if (width < 970) {
            await tap(
              find.text(lang == 'ru' ? 'К разделам анкеты' : 'All sections'),
            );
          }
          if (lang == 'ru') {
            await tap(find.text('Отправить на модерацию'));
            expect(find.text('Заполни фамилию').hitTestable(), findsOneWidget);
          }
          return;
        }
        expect(
          find.text('Хорошо: анкету можно отправлять на модерацию.'),
          findsNothing,
        );
        await tap(find.byKey(const ValueKey('studio-portfolio')));
        if (width == 390) await snapshotEditor(tester, 'review-media-$name');
        if (width < 970) {
          await tap(find.byTooltip(lang == 'ru' ? 'Анкета' : 'Profile'));
        }
        await tap(find.byKey(const ValueKey('studio-basics')));
        await tester.enterText(find.byType(TextField).first, 'Другая');
        await tester.pumpAndSettle();
        if (width < 970) {
          await tap(find.byTooltip(lang == 'ru' ? 'Анкета' : 'Profile'));
        }
        if (width == 390) {
          await tap(find.byTooltip('Аккаунт'));
          expect(
            find.text('Account'),
            findsNothing,
            reason: 'EDT-02: Confirm discarding edits before navigating away',
          );
        }
      });
    }
  }
}
