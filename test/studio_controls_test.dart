import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/core/tab_alerts.dart';
import 'package:modelapp/features/castings/casting_page.dart';
import 'package:modelapp/features/castings/castings_provider.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/entitlements_provider.dart';
import 'package:modelapp/features/catalog/catalog_controller.dart';
import 'package:modelapp/features/catalog/catalog_page.dart';
import 'package:modelapp/features/catalog/catalog_providers.dart';
import 'package:modelapp/features/catalog/catalog_repository.dart';
import 'package:modelapp/features/catalog/model_data.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/features/castings/casting_model.dart';
import 'package:modelapp/features/castings/casting_response_status.dart';
import 'package:modelapp/ui/brand/app_theme.dart';
import 'package:modelapp/ui/brand/brand_pill_button.dart';
import 'package:modelapp/ui/brand/brand_theme.dart';
import 'package:modelapp/ui/brand/studio_controls.dart';

import 'casting_responses_test.dart' as fixtures;

class _NoNetwork extends Fake implements CatalogRepository {}

class _Catalog extends CatalogController {
  _Catalog() : super(repo: _NoNetwork());
  @override
  Future<void> loadBounds() async {}
  @override
  Future<void> loadFacets() async {}
  @override
  Future<void> reload() async {
    isInitialLoading = false;
    hasMore = false;
    lastError = null;
    notifyListeners();
  }

  @override
  List<ModelVm> get loaded => query.isEmpty && lastError == null
      ? const [
          ModelVm(
            id: '1',
            fullName: 'Александра',
            age: 25,
            height: 175,
            bust: 88,
            waist: 60,
            hips: 90,
            city: 'Москва',
            photoUrls: [],
          ),
        ]
      : const [];
}

fixtures.FakeService _service() => fixtures.FakeService()
  ..items = [
    fixtures.casting(),
    CastingModel.fromMap({
      'id': 'winter',
      'title': 'Зимний лукбук',
      'description': 'Казань · Реклама одежды',
      'dates': ['2027-01-28'],
      'fee': '18 000 ₽',
    }),
  ]
  ..statuses = {
    'main': {
      'a': CastingResponseStatus.callback,
      'b': CastingResponseStatus.reserve,
    },
    'winter': {'b': CastingResponseStatus.submitted},
  };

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

  testWidgets('porcelain: only an invitation gets a burgundy monogram', (
    tester,
  ) async {
    final service = _service();
    await fixtures.showPage(
      tester,
      service,
      width: 320,
      scale: 1.5,
      route: '/castings?casting=main&profile=b',
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    const accent = Color(0xff892341);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.search_rounded)).color,
      accent,
    );
    expect(field.decoration!.focusedBorder!.borderSide.color, accent);
    expect(
      tester.widget<Text>(find.text('Приглашение на пробы')).style!.color,
      accent,
    );
    expect(
      tester.widget<Text>(find.text('В резерве')).style!.color,
      const Color(0xff625968),
    );
    expect(
      tester.widget<Material>(find.byKey(const ValueKey('a'))).color,
      Colors.transparent,
    );
    expect(tester.widget<Text>(find.text('А')).style!.color, Colors.white);
    expect(
      tester.widget<Text>(find.text('Б')).style!.color,
      const Color(0xff211d20),
    );
    await tester.ensureVisible(find.text('В резерве'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('В резерве'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Дождитесь решения'), findsOneWidget);
    expect(service.sends, isEmpty);
  });

  const previews = String.fromEnvironment('STUDIO_PREVIEWS');
  for (final config in [
    (width: 390.0, role: 'member', dark: false),
    (width: 390.0, role: 'member', dark: true),
    (width: 320.0, role: 'admin', dark: false),
    (width: 375.0, role: 'guest', dark: false),
    (width: 768.0, role: 'admin', dark: true),
  ]) {
    final name =
        'capsule-${config.role}-${config.dark ? "dark" : "light"}-${config.width.toInt()}';
    testWidgets(name, (tester) async {
      final admin = config.role == 'admin';
      final signedIn = config.role != 'guest';
      final tabs = {
        if (signedIn) 'Лента': Routes.feed,
        'Кастинги': Routes.castings,
        'Каталог': Routes.search,
        'Чаты': Routes.chats,
        'Мой аккаунт': Routes.me,
        if (admin) 'Админ': Routes.admin,
      };
      final router = await fixtures.showPage(
        tester,
        _service(),
        admin: admin,
        user: signedIn ? 'me' : null,
        width: config.width,
        brightness: config.dark ? Brightness.dark : Brightness.light,
        routes: [
          ShellRoute(
            builder: (_, _, child) => AppShell(child: child),
            routes: [
              GoRoute(
                path: Routes.castings,
                builder: (_, _) => const CastingPage(),
              ),
              for (final path in tabs.values.where(
                (path) => path != Routes.castings,
              ))
                GoRoute(path: path, builder: (_, _) => const SizedBox.shrink()),
            ],
          ),
        ],
        extra: [
          currentUserProvider.overrideWithValue(null),
          appNotificationsRealtimeProvider.overrideWith((ref) {}),
          presenceHeartbeatProvider.overrideWith((ref) {}),
          onlineUsersProvider.overrideWith((ref) => Stream.value(<String>{})),
          chatListRealtimeProvider.overrideWith((ref) {}),
          tabAlertsSyncProvider.overrideWith((ref) {}),
          unreadChatCountProvider.overrideWith(
            (ref) async => signedIn ? 123 : 0,
          ),
          unreadNotificationsCountProvider.overrideWithValue(
            AsyncData(admin ? 2 : 0),
          ),
          adminDashboardCountsProvider.overrideWith(
            (ref) async => const AdminDashboardCounts(safety: 1),
          ),
          actionableCastingsCountProvider.overrideWith(
            (ref) async => signedIn ? 2 : 0,
          ),
        ],
      );
      if (admin) {
        final plus = find.descendant(
          of: find.byType(IconButton),
          matching: find.byIcon(Icons.add_rounded),
        );
        final theme = Theme.of(tester.element(plus));
        expect(tester.widget<Icon>(plus).color, theme.colorScheme.onPrimary);
        expect(theme.colorScheme.onPrimary, isNot(theme.colorScheme.primary));
      }
      if (previews.isNotEmpty && config.width < 700) {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('casting-screen')),
        );
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          await expectLater(image, matchesGoldenFile('$previews/$name.png'));
        } finally {
          image.dispose();
        }
      }
      final nav = find.byType(AppBottomNav);
      Finder inside(Finder f) => find.descendant(of: nav, matching: f);
      expect(inside(find.byType(Tooltip)), findsNWidgets(tabs.length));
      expect(
        inside(find.text('99+')),
        signedIn ? findsOneWidget : findsNothing,
      );
      for (final tab in tabs.entries) {
        final item = inside(find.byTooltip(tab.key));
        expect(item, findsOneWidget);
        await tester.tap(item);
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, tab.value);
        final label = inside(find.text(tab.key));
        expect(label, findsOneWidget);
        expect(
          tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
          isFalse,
        );
        expect(tester.getSemantics(label).label, tab.key);
        double lastRight = 0;
        for (final key in tabs.keys) {
          final box = tester.getRect(inside(find.byTooltip(key)));
          expect(box.width, greaterThanOrEqualTo(44));
          expect(box.left, greaterThanOrEqualTo(lastRight - .01));
          expect(box.right, lessThanOrEqualTo(config.width));
          lastRight = box.right;
        }
      }
    });
  }
  for (final brightness in Brightness.values) {
    for (final width in [320.0, 390.0, 1440.0]) {
      testWidgets('Studio: ${brightness.name} at $width, tap to see details', (
        tester,
      ) async {
        final service = _service();
        await fixtures.showPage(
          tester,
          service,
          width: width,
          brightness: brightness,
        );
        final screen = find.byKey(const ValueKey('casting-screen'));
        expect(
          Theme.of(tester.element(find.byType(TextField))).brightness,
          brightness,
        );
        if (previews.isNotEmpty) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(screen);
          final snapshot = await boundary.toImage(
            pixelRatio: width > 900 ? 1.5 : 3,
          );
          try {
            await expectLater(
              snapshot,
              matchesGoldenFile(
                width >= 900
                    ? '$previews/castings-step4-${brightness.name}-${width.toInt()}.png'
                    : '$previews/studio-${brightness == Brightness.light ? "porcelain" : "dark"}-${width.toInt()}.png',
              ),
            );
          } finally {
            snapshot.dispose();
          }
        }
        if (width < 900) {
          expect(find.text('MANAGEMENT'), findsOneWidget);
          expect(find.text('Москва · Съёмка для каталога'), findsNothing);
          await tester.tap(find.textContaining('Москва · 21 января'));
          await tester.pumpAndSettle();
          expect(find.text('Москва · Съёмка для каталога'), findsOneWidget);
        }
        expect(find.textContaining('Уточните у организатора'), findsNothing);
        await tester.tap(find.text('Приглашение на пробы'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Уточните у организатора'), findsOneWidget);
        expect(service.sends, isEmpty);
      });
    }
  }

  for (final width in [900.0, 1440.0]) {
    for (final language in ['ru', 'en']) {
      testWidgets(
        'Studio: switch projects with long details at $width ($language)',
        (tester) async {
          const title =
              'Зимняя рекламная кампания новой коллекции верхней одежды';
          const extra = 'Взять с собой сменную обувь';
          final description = 'Съёмка в студии и на улице. ' * 35;
          final service = _service()
            ..items = [
              fixtures.casting(),
              CastingModel.fromMap({
                'id': 'winter',
                'title': title,
                'description': description,
                'rights': 'Россия, 6 месяцев',
                'extra_info': extra,
                'dates': ['2027-01-28', '2027-02-02'],
              }),
            ];
          await fixtures.showPage(
            tester,
            service,
            width: width,
            profiles: [fixtures.family.first],
            scale: 1.5,
            language: language,
            brightness: language == 'ru' ? Brightness.light : Brightness.dark,
          );
          expect(find.text(extra), findsNothing);
          await tester.tap(find.text(title));
          await tester.pumpAndSettle();
          expect(find.text(title), findsNWidgets(2));
          final detail = find.byKey(const ValueKey('winter'));
          expect(
            find.descendant(
              of: detail,
              matching: find.textContaining(RegExp('2027.*2027')),
            ),
            findsWidgets,
          );
          final scroll = find
              .descendant(of: detail, matching: find.byType(Scrollable))
              .first;
          await tester.scrollUntilVisible(
            find.text(extra),
            320,
            scrollable: scroll,
          );
          await tester.pumpAndSettle();
          expect(find.text(extra).hitTestable(), findsOneWidget);
          expect(
            find.descendant(of: detail, matching: find.text(description)),
            findsOneWidget,
          );
          expect(find.text('Россия, 6 месяцев'), findsOneWidget);
          expect(
            find.text(language == 'ru' ? 'ДОПОЛНИТЕЛЬНО' : 'MORE'),
            findsOneWidget,
          );
          expect(service.sends, isEmpty);
        },
      );
    }
  }

  for (final width in [320.0, 390.0, 1440.0]) {
    testWidgets('filter loaded castings, clear, follow a link at $width', (
      tester,
    ) async {
      final service = _service();
      final router = await fixtures.showPage(tester, service, width: width);
      final field = find.byType(TextField);
      expect(find.text('Приглашение на пробы'), findsOneWidget);
      expect(find.textContaining('21 января 2027'), findsWidgets);
      await tester.enterText(field, '  КаЗань ');
      await tester.pumpAndSettle();
      expect(find.text('Весенняя кампания'), findsNothing);
      expect(find.text('Зимний лукбук'), findsWidgets);
      expect(find.text('Приглашение на пробы'), findsNothing);
      await tester.enterText(field, 'пермь');
      await tester.pumpAndSettle();
      expect(find.text('Кастинги не найдены'), findsOneWidget);
      expect(find.text('Добавить участника'), findsNothing);
      await tester.tap(find.text('Сбросить поиск'));
      await tester.pumpAndSettle();
      expect(find.text('Весенняя кампания'), findsWidgets);
      await tester.enterText(field, 'съемка');
      await tester.pumpAndSettle();
      expect(find.text('Зимний лукбук'), findsNothing);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Зимний лукбук'), findsWidgets);
      expect(service.reads, 1);
      await tester.enterText(field, 'Зимний');
      await tester.pumpAndSettle();
      router.go('/castings?casting=main&profile=b');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(find.text('В резерве'), findsOneWidget);
      expect(service.sends, isEmpty);
    });
  }

  testWidgets(
    'dark form: collapsed submissions reopen before explicit confirmation',
    (tester) async {
      final service = _service();
      await fixtures.showPage(tester, service, brightness: Brightness.dark);
      final summary = find.text('Подано 1 из 3');
      await tester.tap(summary);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Добавить участника').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Добавить участника').last);
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(AlertDialog))).brightness,
        Brightness.dark,
      );
      expect(find.widgetWithText(CheckboxListTile, 'Анна'), findsOneWidget);
      expect(find.widgetWithText(CheckboxListTile, 'Борис'), findsNothing);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(service.sends, isEmpty);
    },
  );

  testWidgets('free-form brief, multiple dates and long text at 150%', (
    tester,
  ) async {
    const text =
        'Ищем актёров для съёмки ролика в помещении.\nУсловия и расписание будут согласованы с каждым участником отдельно.';
    final service = fixtures.FakeService()
      ..items = [
        CastingModel.fromMap({
          'id': 'winter',
          'title': 'Новогодний рекламный ролик для телеканала',
          'description': text,
          'dates': ['2027-01-21', '2027-01-28'],
          'fee': 'По договорённости',
        }),
      ];
    await fixtures.showPage(
      tester,
      service,
      width: 320,
      scale: 1.5,
      brightness: Brightness.dark,
    );
    // The space before «г.» comes from the date data of the Flutter SDK:
    // a regular space up to 3.41, a narrow no-break space from 3.44.
    expect(
      find.textContaining(
        RegExp(
          r'21 января 2027[ \u00A0\u202F]г\. · 28 января 2027[ \u00A0\u202F]г\.',
        ),
      ),
      findsOneWidget,
    );
    expect(tester.widget<Text>(find.text(text)).maxLines, 2);
    await tester.tap(find.textContaining('Новогодний'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(text)).maxLines, isNull);
    expect(service.sends, isEmpty);
  });

  testWidgets('catalog: enlarged text, reset search and retry a failed load', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final catalog = _Catalog();
    final router = GoRouter(
      initialLocation: '/search',
      routes: [
        GoRoute(path: '/search', builder: (_, _) => const CatalogPage()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authSessionProvider.overrideWithValue(null),
          accountRoleProvider.overrideWith((_) async => AccountRole.user),
          accountEntitlementsProvider.overrideWith(
            (_) async => AccountEntitlements.free(AccountRole.user),
          ),
          catalogControllerProvider.overrideWith((_) => catalog),
          catalogSelectionAuthSyncProvider.overrideWith((_) {}),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('ru'),
          theme: buildModelAppTheme(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.5)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Александра'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Ольга');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Сбросить фильтры'));
    await tester.pumpAndSettle();
    expect(catalog.query, isEmpty);
    catalog.lastError = StateError('offline');
    catalog.touch();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.text('Александра'), findsOneWidget);
  });

  testWidgets('form buttons fill the form but fit beside a code field', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildModelAppTheme(),
        home: const Scaffold(
          body: SizedBox(
            width: 320,
            child: Column(
              children: [
                BrandPillButton(label: 'Войти', style: BrandPillStyle.dark),
                Row(
                  children: [
                    Expanded(child: TextField()),
                    BrandPillButton(label: 'Код', style: BrandPillStyle.light),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(FilledButton)).width, 320);
    expect(tester.getSize(find.byType(TextField)).width, greaterThan(0));
    expect(
      tester.getSize(find.byType(OutlinedButton)).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('empty result action stays reachable above the keyboard', (
    tester,
  ) async {
    var clicked = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildModelAppTheme(),
        home: Scaffold(
          body: SizedBox(
            width: 280,
            height: 110,
            child: StudioListMessage(
              title: 'Нет результатов',
              hint: 'Попробуйте другие параметры поиска',
              actionLabel: 'Сбросить фильтры',
              onAction: () => clicked = true,
            ),
          ),
        ),
      ),
    );
    final reset = find.text('Сбросить фильтры');
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    expect(clicked, isTrue);
  });
}
