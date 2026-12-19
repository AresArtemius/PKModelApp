// Offline review of the existing screen. Run explicitly (see docs/issues_1_2_0.md).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/appearance_provider.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/core/tab_alerts.dart';
import 'package:modelapp/features/analytics/profile_analytics.dart';
import 'package:modelapp/features/analytics/profile_analytics_page.dart';
import 'package:modelapp/features/castings/castings_provider.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/features/profile/my_profile_controller.dart';
import 'package:modelapp/features/profile/my_profile_page.dart';
import 'package:modelapp/features/profile/profile_model.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'editor_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _key = ValueKey('analytics-review');
final analyticsExample = ProfileAnalyticsSummary.fromBreakdown({
  'profiles': [
    for (final (name, views, adds, chats) in [
      ('Анна Власова', 1024, 18, 5),
      ('Марк Власов', 516, 11, 1),
      ('Лев Власов', 302, 7, 2),
    ])
      {
        'id': name,
        'name': name,
        'views': views,
        'selection_adds': adds,
        'chats': chats,
      },
  ],
  'last_event_at': '2026-12-12T09:40:00Z',
});

// Keep the real account menu without subscribing to Supabase Realtime.
class _OfflineProfiles extends StateNotifier<AsyncValue<List<MyProfileState>>>
    implements MyProfileController {
  _OfflineProfiles() : super(const AsyncData([]));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<GoRouter> pumpAnalytics(
  WidgetTester tester, {
  double width = 390,
  Brightness theme = Brightness.light,
  String lang = 'ru',
  double scale = 1,
  String? viewer = 'fixture',
  bool fromAccount = false,
  FutureOr<ProfileAnalyticsSummary> Function()? load,
}) async {
  tester.view.physicalSize = Size(width, width == 320 ? 640 : 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final router = GoRouter(
    initialLocation: fromAccount ? Routes.me : Routes.profileAnalytics,
    routes: [
      ShellRoute(
        builder: (_, _, child) => AppShell(child: child),
        routes: [
          if (fromAccount)
            GoRoute(path: Routes.me, builder: (_, _) => const MyProfilePage()),
          GoRoute(
            path: Routes.profileAnalytics,
            builder: (_, _) => const ProfileAnalyticsPage(),
          ),
        ],
      ),
      if (!fromAccount)
        GoRoute(path: Routes.me, builder: (_, _) => const Text('Account')),
      GoRoute(path: Routes.login, builder: (_, _) => const Text('Login')),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (fromAccount)
          myProfileProvider.overrideWith((_) => _OfflineProfiles()),
        profileAnalyticsProvider.overrideWith(
          (_) => load?.call() ?? Future.value(analyticsExample),
        ),
        initialAppearanceProvider.overrideWithValue(
          theme == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        ),
        currentUserIdProvider.overrideWithValue(viewer),
        currentUserProvider.overrideWithValue(null),
        authSessionProvider.overrideWithValue(null),
        isAdminProvider.overrideWith((_) async => false),
        appNotificationsRealtimeProvider.overrideWith((_) {}),
        presenceHeartbeatProvider.overrideWith((_) {}),
        onlineUsersProvider.overrideWith((_) => Stream.value(<String>{})),
        chatListRealtimeProvider.overrideWith((_) {}),
        tabAlertsSyncProvider.overrideWith((_) {}),
        unreadChatCountProvider.overrideWith((_) async => 0),
        unreadNotificationsCountProvider.overrideWithValue(const AsyncData(0)),
        adminDashboardCountsProvider.overrideWith(
          (_) async => const AdminDashboardCounts(),
        ),
        actionableCastingsCountProvider.overrideWith((_) async => 0),
      ],
      child: Consumer(
        builder: (_, ref, _) => MaterialApp.router(
          routerConfig: router,
          theme: StudioPalette.lightTheme,
          darkTheme: StudioPalette.darkTheme,
          themeMode: ref.watch(appearanceProvider),
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: RepaintBoundary(key: _key, child: child!),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  return router;
}

Future<void> _record(WidgetTester tester, String name) async {
  final scope = find.byType(ProfileAnalyticsPage);
  expect(scope, findsOneWidget);
  final scaffold = find.descendant(of: scope, matching: find.byType(Scaffold));
  final canvas = tester.widget<Scaffold>(scaffold).backgroundColor;
  final clipped = <String>[];
  for (final element
      in find
          .descendant(of: scope, matching: find.byType(RichText))
          .evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    if (paragraph.didExceedMaxLines) clipped.add(paragraph.text.toPlainText());
  }
  expect(clipped, isEmpty, reason: name);
  expect(canvas, Theme.of(tester.element(scope)).scaffoldBackgroundColor);
  if (_dir.isEmpty) return;
  final screen = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  final image = await screen.toImage(
    pixelRatio: screen.size.width < 600 ? 1.5 : 1,
  );
  try {
    await expectLater(
      image,
      matchesGoldenFile('$_dir/Analytics-After/$name.png'),
    );
  } finally {
    image.dispose();
  }
}

void main() {
  fixture.setupEditor();
  for (final width in [320, 390, 768, 960, 1440]) {
    for (final theme in Brightness.values) {
      final name = '${theme.name}-$width';
      testWidgets(name, (tester) async {
        await pumpAnalytics(tester, width: width.toDouble(), theme: theme);
        await tester.pumpAndSettle();
        expect(find.text('1\u00a0842'), findsOneWidget);
        await _record(tester, name);
        if (width == 390 && theme == Brightness.light) {
          for (final m in ['selections', 'chats']) {
            await tester.tap(find.byKey(ValueKey('analytics-$m')));
            await tester.pumpAndSettle();
            await _record(tester, '$m-390');
          }
        }
      });
    }
  }
  for (final lang in ['ru', 'en']) {
    testWidgets('large $lang', (tester) async {
      await pumpAnalytics(
        tester,
        width: 320,
        scale: 1.5,
        lang: lang,
        load: () => ProfileAnalyticsSummary.fromBreakdown({
          'profiles': [
            {
              'id': '1',
              'name': 'Александра Кузнецова-Смирнова',
              'views': 1234567,
              'selection_adds': 1234,
              'chats': 85,
            },
          ],
        }),
      );
      await tester.pumpAndSettle();
      await _record(tester, 'large-$lang-320');
    });
  }
  for (final count in [0, 3]) {
    testWidgets('empty $count', (tester) async {
      await pumpAnalytics(
        tester,
        load: () => ProfileAnalyticsSummary.fromBreakdown({
          'profiles': [
            for (final row in analyticsExample.profiles!.take(count))
              {
                'id': row.id,
                'name': row.name,
                'views': 0,
                'selection_adds': 0,
                'chats': 0,
              },
          ],
        }),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(count == 0 ? 'У вас пока нет анкет' : 'Пока нет активности'),
        findsOneWidget,
      );
      await _record(tester, 'empty-$count');
    });
  }

  testWidgets('pending request', (tester) async {
    final gate = Completer<ProfileAnalyticsSummary>();
    await pumpAnalytics(tester, load: () => gate.future);
    await _record(tester, 'loading');
    gate.complete(analyticsExample);
    await tester.pumpAndSettle();
    expect(find.text('1\u00a0842'), findsOneWidget);
  });
  testWidgets('legacy totals', (tester) async {
    await pumpAnalytics(
      tester,
      load: () => const ProfileAnalyticsSummary(
        profileCount: 3,
        views: 1842,
        selectionAdds: 36,
        invitations: 8,
        lastEventAt: null,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Пока доступна'), findsOneWidget);
    await _record(tester, 'legacy');
  });
  testWidgets('network error, refresh and back', (tester) async {
    var loads = 0;
    final router = await pumpAnalytics(
      tester,
      load: () {
        if (++loads == 1) throw Exception('Failed host lookup');
        return analyticsExample;
      },
    );
    await tester.pumpAndSettle();
    final t = AppLocalizations.of(
      tester.element(find.byType(ProfileAnalyticsPage)),
    )!;
    expect(find.text(t.analyticsUnavailable), findsOneWidget);
    await _record(tester, 'error');
    await tester.tap(find.text(t.analyticsRetry));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.text('1\u00a0842'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, Routes.me);
  });
}
