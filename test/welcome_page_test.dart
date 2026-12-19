import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/account_suspension.dart';
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/app_top_bar.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/tab_alerts.dart';
import 'package:modelapp/features/castings/castings_provider.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/features/support/support_unread_provider.dart';
import 'package:modelapp/core/go_router_provider.dart';
import 'package:modelapp/core/locale_provider.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/core/supabase_provider.dart';
import 'package:modelapp/features/auth/login_page.dart';
import 'package:modelapp/features/auth/register_page.dart';
import 'package:modelapp/features/auth/welcome_page.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/core/appearance_provider.dart';
import 'package:modelapp/ui/brand/appearance_button.dart';
import 'package:modelapp/ui/brand/startup_screen.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:modelapp/ui/brand/brand_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Session extends Fake implements Session {}

class _GuestAuth extends Fake implements GoTrueClient {
  final pending = Completer<AuthResponse>();
  int attempts = 0;
  @override
  Future<AuthResponse> signInWithPassword({
    String? email,
    String? phone,
    required String password,
    String? captchaToken,
  }) {
    attempts++;
    return pending.future;
  }

  @override
  Stream<AuthState> get onAuthStateChange => const Stream.empty();
  @override
  Session? currentSession;
  @override
  User? get currentUser => null;
}

class _GuestClient extends Fake implements SupabaseClient {
  @override
  final _GuestAuth auth = _GuestAuth();
}

Future<GoRouter> startGuest(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
  String language = 'ru',
  String? route,
  bool suspended = false,
  SupabaseClient? client,
  List<Override> extra = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final scope = ProviderContainer(
    overrides: [
      supabaseProvider.overrideWithValue(client ?? _GuestClient()),
      isAdminProvider.overrideWith((ref) async => false),
      ...extra,
    ],
  );
  addTearDown(scope.dispose);
  if (suspended) scope.read(suspendedNoticeProvider.notifier).state = true;
  final router = scope.read(goRouterProvider);
  if (route != null) router.go(route);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: scope,
      child: Consumer(
        builder: (context, ref, _) => MaterialApp.router(
          debugShowCheckedModeBanner: false,
          routerConfig: router,
          theme: StudioPalette.lightTheme,
          darkTheme: StudioPalette.darkTheme,
          themeMode: ref.watch(appearanceProvider),
          themeAnimationDuration: StudioPalette.transitionDuration(context),
          themeAnimationCurve: StudioPalette.transitionCurve,
          locale: ref.watch(localeProvider) ?? Locale(language),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('appearance-screen'),
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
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

  const previews = String.fromEnvironment('STUDIO_PREVIEWS');
  Future<void> capture(WidgetTester tester, String name) async {
    if (previews.isEmpty) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('appearance-screen')),
    );
    final snapshot = await boundary.toImage(pixelRatio: 2);
    try {
      await expectLater(snapshot, matchesGoldenFile('$previews/$name.png'));
    } finally {
      snapshot.dispose();
    }
  }

  test(
    'Appearance: restore the choice before a new session, ignore unknown values',
    () async {
      for (final mode in ThemeMode.values) {
        SharedPreferences.setMockInitialValues({'pk_theme_mode': mode.name});
        final restored = await loadAppearance();
        final container = ProviderContainer(
          overrides: [initialAppearanceProvider.overrideWithValue(restored)],
        );
        expect(container.read(appearanceProvider), mode);
        container.dispose();
      }
      SharedPreferences.setMockInitialValues({'pk_theme_mode': 'unknown'});
      expect(await loadAppearance(), ThemeMode.system);
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Appearance: startup in ${mode.name}, reduced motion', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: RepaintBoundary(
            key: const ValueKey('appearance-screen'),
            child: StartupScreen(
              ready: Completer<void>().future,
              child: const SizedBox(),
            ),
          ),
        ),
      );
      final logo = tester.widget<Image>(find.byType(Image));
      await tester.runAsync(
        () => precacheImage(logo.image, tester.element(find.byType(Image))),
      );
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.byType(Image)), const Offset(195, 422));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await capture(tester, 'startup-reduced-${mode.name}');
    });

    testWidgets('Appearance: one tap to ${mode.name}', (tester) async {
      final platform = tester.platformDispatcher;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      platform.platformBrightnessTestValue = mode == ThemeMode.dark
          ? Brightness.light
          : Brightness.dark;
      final router = await startGuest(tester);
      final cover = tester.element(find.byType(WelcomePage));
      await tester.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/images/auth-hero.jpg'),
          cover,
        );
        if (cover.mounted) {
          await precacheImage(
            const AssetImage('assets/images/pk-logo-red-512.png'),
            cover,
          );
        }
      });
      await tester.pumpAndSettle();
      final button = find.byType(AppearanceButton);
      expect(button.hitTestable(), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(await loadAppearance(), mode);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        Routes.welcome,
      );
      expect(find.byType(BottomSheet), findsNothing);
      await capture(tester, 'theme-cover-${mode.name}');
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      expect(
        find.byTooltip(
          mode == ThemeMode.dark
              ? 'Включить светлую тему'
              : 'Включить тёмную тему',
        ),
        findsOneWidget,
      );
      await capture(tester, 'theme-login-${mode.name}');
    });
  }

  testWidgets('Appearance: narrow screen with larger English text', (
    tester,
  ) async {
    await startGuest(
      tester,
      route: Routes.login,
      size: const Size(320, 568),
      scale: 1.5,
      language: 'en',
    );
    await tester.tap(find.byTooltip('Switch to dark mode'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Switch to light mode'), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(await loadAppearance(), ThemeMode.dark);
  });

  testWidgets('Appearance: reduced motion skips both transitions', (
    tester,
  ) async {
    final platform = tester.platformDispatcher;
    addTearDown(platform.clearAccessibilityFeaturesTestValue);
    platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    await startGuest(tester);
    final button = find.byType(AppearanceButton);
    await tester.tap(button);
    await tester.pump();
    await tester.pump();
    expect(tester.element(button).studio.paper, StudioPalette.night.paper);
    final glyph = find.descendant(
      of: button,
      matching: find.byType(TweenAnimationBuilder<double>),
    );
    expect(
      tester.widget<TweenAnimationBuilder<double>>(glyph).duration,
      Duration.zero,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('Appearance: rapid reversal keeps only the last choice', (
    tester,
  ) async {
    await startGuest(tester);
    final toggle = find.byType(AppearanceButton);
    await tester.tap(toggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(await loadAppearance(), ThemeMode.light);
    expect(tester.element(toggle).studio.paper, StudioPalette.wine.paper);
    expect(find.byTooltip('Включить тёмную тему'), findsOneWidget);
  });

  for (final width in [390.0, 1440.0]) {
    testWidgets('Appearance: account at ${width.toInt()}', (tester) async {
      final client = _GuestClient();
      client.auth.currentSession = _Session();
      final router = await startGuest(
        tester,
        route: Routes.me,
        size: Size(width, 844),
        client: client,
        extra: [
          isAuthenticatedProvider.overrideWithValue(true),
          currentUserProvider.overrideWithValue(null),
          currentUserIdProvider.overrideWithValue(null),
          appNotificationsRealtimeProvider.overrideWith((ref) {}),
          presenceHeartbeatProvider.overrideWith((ref) {}),
          onlineUsersProvider.overrideWith((ref) => Stream.value(<String>{})),
          chatListRealtimeProvider.overrideWith((ref) {}),
          tabAlertsSyncProvider.overrideWith((ref) {}),
          unreadChatCountProvider.overrideWith((ref) async => 0),
          unreadNotificationsCountProvider.overrideWithValue(
            const AsyncData(0),
          ),
          adminDashboardCountsProvider.overrideWith(
            (ref) async => const AdminDashboardCounts(),
          ),
          actionableCastingsCountProvider.overrideWith((ref) async => 0),
          supportUnreadTotalProvider.overrideWithValue(0),
        ],
      );
      final button = find.byType(AppearanceButton);
      expect(button, findsOneWidget);
      expect(button.hitTestable(), findsOneWidget);
      expect(
        find.ancestor(of: button, matching: find.byType(AppTopBar)),
        width >= 900 ? findsOneWidget : findsNothing,
      );
      if (width >= 900) {
        await tester.runAsync(
          () => precacheImage(
            const AssetImage('assets/images/pk-logo-red-512.png'),
            tester.element(button),
          ),
        );
        await tester.pumpAndSettle();
      }
      await capture(tester, 'theme-account-light-${width.toInt()}');
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(router.routerDelegate.currentConfiguration.uri.path, Routes.me);
      expect(client.auth.currentSession, isNotNull);
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.element(button).studio.dark, isTrue);
      await capture(tester, 'theme-account-dark-${width.toInt()}');
    });
  }

  testWidgets(
    'Appearance keeps the login route and input and follows the OS only in auto',
    (tester) async {
      final platform = tester.platformDispatcher;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      platform.platformBrightnessTestValue = Brightness.dark;
      final router = await startGuest(tester, route: '/login?next=/castings');
      final email = find.byType(TextField).first;
      await tester.enterText(email, 'test@example.org');
      final uri = router.routerDelegate.currentConfiguration.uri;
      Brightness brightness() => Theme.of(tester.element(email)).brightness;
      expect(brightness(), Brightness.dark);
      platform.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(brightness(), Brightness.light);
      Future<void> toggle() async {
        await tester.tap(find.byType(AppearanceButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 125));
        final paper = tester.element(email).studio.paper;
        expect(paper, isNot(StudioPalette.night.paper));
        expect(paper, isNot(StudioPalette.wine.paper));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(email).controller!.text,
          'test@example.org',
        );
        expect(router.routerDelegate.currentConfiguration.uri, uri);
      }

      await toggle();
      expect(brightness(), Brightness.dark);
      expect(await loadAppearance(), ThemeMode.dark);
      await toggle();
      expect(await loadAppearance(), ThemeMode.light);
      expect(brightness(), Brightness.light);
      platform.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(brightness(), Brightness.light);
    },
  );

  testWidgets('guest sees the cover and can change language before sign in', (
    tester,
  ) async {
    final router = await startGuest(tester);
    expect(router.routerDelegate.currentConfiguration.uri.path, Routes.welcome);
    expect(find.byType(WelcomePage), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Смотреть кастинги').hitTestable(), findsOneWidget);
    expect(find.text('Найти исполнителей').hitTestable(), findsOneWidget);
    await tester.tap(find.text('RU'));
    await tester.pumpAndSettle();
    expect(find.text('Browse castings'), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to your account'), findsOneWidget);
    expect(find.text('Sign in with Apple'), findsNothing);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, Routes.welcome);
    expect(find.byType(LoginPage), findsNothing);
  });
  testWidgets(
    'public links stay public and an existing session skips the cover',
    (tester) async {
      final client = _GuestClient();
      final router = await startGuest(tester, client: client);
      final context = tester.element(find.byType(WelcomePage));
      final config = router.configuration;
      Future<String> resolve(String path) async {
        final result = await config.redirect(
          context,
          config.findMatch(path),
          redirectHistory: [],
        );
        expect(result.isError, isFalse);
        return result.uri.toString();
      }

      for (final path in [
        '/castings?id=abc',
        '/search',
        '/p/abc',
        '/privacy',
      ]) {
        expect(await resolve(path), path);
      }
      client.auth.currentSession = _Session();
      expect(await resolve('/'), Routes.feed);
      expect(
        await resolve('/login?next=%2Fcastings%3Fid%3Dabc'),
        '/castings?id=abc',
      );
      expect(
        await resolve('/login?next=https%3A%2F%2Fexample.invalid'),
        Routes.feed,
      );
    },
  );

  testWidgets('registration from portfolio still offers direct sign in', (
    tester,
  ) async {
    await startGuest(tester);
    await tester.tap(find.text('Создать портфолио'));
    await tester.pumpAndSettle();
    expect(find.byType(RegisterPage), findsOneWidget);
    await tester.tap(find.text('Войти').first);
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets(
    'a direct login link opens the sheet with the casting return path',
    (tester) async {
      const next = '/castings?id=abc';
      final router = await startGuest(
        tester,
        route: '/login?next=${Uri.encodeComponent(next)}',
      );
      expect(find.byType(LoginPage), findsOneWidget);
      expect(
        GoRouterState.of(
          tester.element(find.byType(LoginPage)),
        ).uri.queryParameters['next'],
        next,
      );
      expect(router.canPop(), isTrue);
      await tester.tap(find.widgetWithText(FilledButton, 'Войти').last);
      await tester.pumpAndSettle();
      expect(find.text('Введите email'), findsOneWidget);
      await tester.tap(find.text('Телефон'));
      await tester.pumpAndSettle();
      expect(find.text('RU +7'), findsOneWidget);
      expect(find.text('Введите email'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsNothing);
    },
  );
  testWidgets(
    'closing the sheet while waiting for auth ignores a late response',
    (tester) async {
      final client = _GuestClient();
      await startGuest(tester, route: Routes.login, client: client);
      await tester.enterText(
        find.byType(TextField).first,
        'test@example.invalid',
      );
      await tester.enterText(find.byType(TextField).last, 'example-pass');
      await tester.tap(find.widgetWithText(FilledButton, 'Войти').last);
      await tester.pumpAndSettle();
      expect(client.auth.attempts, 1);
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsNothing);
      client.auth.pending.completeError(const AuthException('invalid'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(WelcomePage), findsOneWidget);
    },
  );

  testWidgets('suspension notice is not hidden behind the new welcome page', (
    tester,
  ) async {
    await startGuest(tester, suspended: true);
    expect(find.textContaining('Аккаунт заблокирован'), findsOneWidget);
  });
  testWidgets(
    'iOS login scrolls above keyboard at large text size',
    (tester) async {
      await startGuest(tester, size: const Size(375, 667), scale: 1.45);
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();
      expect(find.text('Войти через Apple'), findsOneWidget);
      await tester.tap(find.text('Телефон'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 295);
      await tester.pumpAndSettle();
      final apple = find.text('Войти через Apple');
      await tester.ensureVisible(apple);
      await tester.pumpAndSettle();
      expect(apple.hitTestable(), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
