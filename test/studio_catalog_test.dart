import 'dart:io';

import 'package:modelapp/core/appearance_provider.dart';
import 'package:modelapp/features/admin/catalog_admin_page.dart';
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/tab_alerts.dart';
import 'package:modelapp/features/castings/castings_provider.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/features/admin/selection_project_page.dart';
import 'package:modelapp/features/admin/selection_client_feedback.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/entitlements_provider.dart';
import 'package:modelapp/features/catalog/catalog_controller.dart';
import 'package:modelapp/features/catalog/catalog_page.dart';
import 'package:modelapp/features/catalog/catalog_providers.dart';
import 'package:modelapp/features/catalog/catalog_repository.dart';
import 'package:modelapp/features/catalog/model_data.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/brand_theme.dart';

import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:modelapp/features/catalog/agent_folders_page.dart';
import 'package:modelapp/features/catalog/agent_workspace.dart';
import 'package:modelapp/features/catalog/create_selection_dialog.dart';
import 'package:modelapp/features/selection/selection_create_service.dart';

const _photo = 'https://example.invalid/fixture.jpg';
const _portraits = String.fromEnvironment('STUDIO_PORTRAITS');
const _folders = [
  AgentFolder(id: 'spring', title: 'Весенняя кампания', containsProfile: false),
  AgentFolder(id: 'summer', title: 'Летняя коллекция', containsProfile: false),
  AgentFolder(id: 'other', title: 'Новые лица', containsProfile: false),
];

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
            photoUrls: [_photo],
          ),
          ModelVm(
            id: '2',
            fullName: 'Михаил',
            age: 26,
            height: 182,
            bust: 96,
            waist: 72,
            hips: 94,
            city: 'Казань',
            photoUrls: [if (_portraits != '') '$_photo?man'],
          ),
          ModelVm(
            id: '3',
            fullName: 'Елизавета Воронцова',
            age: 23,
            height: 172,
            bust: 87,
            waist: 60,
            hips: 90,
            city: 'Санкт-Петербург',
            photoUrls: [],
          ),
          ModelVm(
            id: '4',
            fullName: 'Анна',
            age: 28,
            height: 176,
            bust: 86,
            waist: 61,
            hips: 90,
            city: 'Москва',
            photoUrls: [],
          ),
        ]
      : const [];
}

class _Feedback extends Fake implements SelectionClientFeedbackService {
  final submissions = <(String, SelectionClientVote?, String)>[];
  bool offline = true;
  @override
  Future<void> saveFeedback({
    required String selectionId,
    required String profileId,
    required String clientKey,
    required String accessToken,
    SelectionClientVote? vote,
    String comment = '',
  }) async {
    submissions.add((profileId, vote, comment));
    if (offline) throw StateError('offline');
  }
}

/// Folder writes that either fail like a dropped connection or succeed
/// without touching any backend.
class _Workspace extends Fake implements AgentWorkspaceService {
  final calls = <String>[];
  bool offline = true;

  @override
  Future<AgentFolder?> findOrCreateFolder(String title) async {
    calls.add('create:$title');
    if (offline) throw StateError('offline');
    return AgentFolder(id: 'new', title: title, containsProfile: false);
  }

  @override
  Future<void> renameFolder(String folderId, String title) async {
    calls.add('rename:$folderId:$title');
    if (offline) throw StateError('offline');
  }

  @override
  Future<void> deleteFolder(String folderId) async {
    calls.add('delete:$folderId');
    if (offline) throw StateError('offline');
  }
}

/// Records every "create selection" request; the first [failures] of them
/// fail like a dropped connection.
class _Selections extends Fake implements SelectionCreateService {
  final requests = <(SelectionDraft, List<String>, String)>[];
  int failures = 1;

  @override
  Future<SelectionCreateResult> create({
    required SelectionDraft draft,
    required List<String> profileIds,
    required String requestId,
  }) async {
    requests.add((draft, profileIds, requestId));
    if (failures-- > 0) throw StateError('offline');
    return const SelectionCreateResult(
      selectionId: 'new',
      details: SelectionDetailsOutcome.saved,
    );
  }
}

Future<GoRouter> _show(
  WidgetTester tester,
  Brightness brightness,
  double width, {
  String path = Routes.search,
  String lang = 'ru',
  double scale = 1,
  bool shell = false,
  _Catalog? controller,
  _Feedback? feedback,
  _Workspace? workspace,
  _Selections? selections,
  List<String>? privateReads,
  bool viewerSignedIn = false,
  SelectionManagerContact sharedContact = const SelectionManagerContact(),
  List<String>? contactReads,
}) async {
  tester.view.physicalSize = Size(width, width == 320 ? 640 : 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final catalog = controller ?? _Catalog();
  for (final (url, asset) in [
    (_photo, '03-woman.png'),
    if (_portraits.isNotEmpty) ('$_photo?man', '02-man.png'),
  ]) {
    final image = await tester.runAsync(() async {
      final bytes = _portraits.isEmpty
          ? (await rootBundle.load(
              'assets/images/auth-hero.jpg',
            )).buffer.asUint8List()
          : await File('$_portraits/$asset').readAsBytes();
      return decodeImageFromList(bytes);
    });
    if (image == null) fail('No studio fixture');
    addTearDown(image.dispose);
    for (final size in [240, 560, 600, 700, 1000]) {
      final provider = ResizeImage.resizeIfNeeded(
        size == 240 || size == 700 ? null : size,
        null,
        CachedNetworkImageProvider(url, maxWidth: size == 600 ? null : size),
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
        path: '/s/:id',
        builder: (_, state) => SelectionProjectPage(
          selectionId: state.pathParameters['id']!,
          isPublic: true,
          feedbackAccessToken: state.pathParameters['id'] == 'vote'
              ? 'test'
              : '',
        ),
      ),
      if (shell)
        ShellRoute(
          builder: (_, _, child) => AppShell(child: child),
          routes: [
            GoRoute(
              path: Routes.catalogAdmin,
              builder: (_, _) => const CatalogAdminPage(),
            ),
            GoRoute(
              path: Routes.admin,
              builder: (_, _) => const SizedBox.shrink(),
            ),
            GoRoute(
              path: Routes.search,
              builder: (_, _) => const CatalogPage(),
            ),
            GoRoute(
              path: Routes.agentFolders,
              builder: (_, _) => const AgentFoldersPage(),
            ),
          ],
        )
      else ...[
        GoRoute(path: Routes.search, builder: (_, _) => const CatalogPage()),
        GoRoute(
          path: Routes.agentFolders,
          builder: (_, _) => const AgentFoldersPage(),
        ),
      ],
      GoRoute(
        path: '/create',
        builder: (_, _) => const Scaffold(body: CreateSelectionDialog()),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (feedback != null)
          selectionClientFeedbackServiceProvider.overrideWithValue(feedback),
        if (workspace != null)
          agentWorkspaceServiceProvider.overrideWithValue(workspace),
        if (selections != null)
          selectionCreateServiceProvider.overrideWithValue(selections),
        selectionViewerSignedInProvider.overrideWithValue(viewerSignedIn),
        selectionManagerContactProvider.overrideWith((_, id) async {
          contactReads?.add(id);
          return sharedContact;
        }),
        // Would be shown if any page asked for it: the public page must not.
        selectionPrivateDetailsProvider.overrideWith((_, id) async {
          privateReads?.add(id);
          return const SelectionPrivateDetails(
            clientName: 'СЕКРЕТНЫЙ КЛИЕНТ',
            budget: 'СЕКРЕТНЫЙ БЮДЖЕТ',
          );
        }),
        currentUserProvider.overrideWithValue(null),
        if (path == Routes.catalogAdmin) ...[
          currentUserIdProvider.overrideWithValue('fixture-admin'),
          initialAppearanceProvider.overrideWithValue(
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
          ),
        ],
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

        selectionProjectProvider.overrideWith(
          (_, id) async => {
            'selection': {
              'title': 'Весенняя кампания',
              'is_public': id != 'hidden',
              'location': 'Москва',
              'project_dates': '21 января',
              'brand_name': 'Studio',
              // As returned by a server that still keeps them in the row.
              'client_name': 'СЕКРЕТНЫЙ КЛИЕНТ',
              'budget': 'СЕКРЕТНЫЙ БЮДЖЕТ',
            },
            'manager': {
              'full_name': 'Анна',
              'company_name': 'PK Management',
              // As the shared loader may return them; the page opened by
              // link must not show these on its own.
              'email': 'manager@example.invalid',
              'phone': '+70000000000',
            },
            'items': [
              for (final p in catalog.loaded)
                {
                  'profile': {
                    'id': p.id,
                    'full_name': p.fullName,
                    'age': p.age,
                    'height': p.height,
                    'city': p.city,
                    'photo_urls': p.photoUrls,
                  },
                },
            ],
            'exportItems': [],
          },
        ),
        selectionClientKeyProvider.overrideWith((_) async => 'demo'),
        selectionClientFeedbackProvider.overrideWith((_, request) async => {}),
        authSessionProvider.overrideWithValue(null),
        accountRoleProvider.overrideWith((_) async => AccountRole.admin),
        isAdminProvider.overrideWith((_) async => true),
        canCreateSelectionsProvider.overrideWith((_) async => true),
        accountEntitlementsProvider.overrideWith(
          (_) async => AccountEntitlements.fromPlan(
            plan: BillingPlan.agencyAdmin,
            role: AccountRole.admin,
            isPaidActive: true,
          ),
        ),
        catalogControllerProvider.overrideWith((_) => catalog),
        catalogSelectionAuthSyncProvider.overrideWith((_) {}),
        agentFoldersProvider.overrideWith((_) async => _folders),
        agentFolderDetailsProvider.overrideWith(
          (_, id) async => AgentFolderDetails(
            folder: _folders.firstWhere((f) => f.id == id),
            profiles: [
              for (final p in catalog.loaded.take(
                id == 'spring'
                    ? 4
                    : id == 'summer'
                    ? 1
                    : 0,
              ))
                AgentFolderProfile(
                  id: p.id,
                  fullName: p.fullName,
                  city: p.city,
                  age: p.age,
                  height: p.height,
                  photoUrl: p.photoUrls.isEmpty ? '' : p.photoUrls.first,
                ),
            ],
          ),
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
            key: const ValueKey('catalog-screen'),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _snapshot(WidgetTester tester, String name) async {
  const folder = String.fromEnvironment('STUDIO_PREVIEWS');
  if (folder.isEmpty) return;
  final screen = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('catalog-screen')),
  );
  final image = await screen.toImage(
    pixelRatio: screen.size.width < 900 ? 2 : 1,
  );
  try {
    await expectLater(
      image,
      matchesGoldenFile('$folder/Catalog-After/$name.png'),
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
  testWidgets('feedback failure restores choice, retry keeps comment', (
    tester,
  ) async {
    final service = _Feedback();
    await _show(
      tester,
      Brightness.dark,
      390,
      path: '/s/vote',
      feedback: service,
    );
    final reserve = find.widgetWithText(OutlinedButton, 'Резерв').first;
    final comment = find.byType(TextField).first;
    await tester.enterText(comment, 'Перезвоните');
    await _tap(tester, reserve);
    expect(find.text('Ответ сохранен'), findsNothing);
    expect(find.text('Перезвоните'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(reserve)
          .style!
          .backgroundColor!
          .resolve({}),
      StudioPalette.night.paper,
    );
    service.offline = false;
    await _tap(tester, reserve);
    expect(find.text('Ответ сохранен'), findsOneWidget);
    expect(service.submissions, [
      ('1', SelectionClientVote.reserve, 'Перезвоните'),
      ('1', SelectionClientVote.reserve, 'Перезвоните'),
    ]);
    expect(
      tester
          .widget<OutlinedButton>(reserve)
          .style!
          .backgroundColor!
          .resolve({}),
      StudioPalette.night.action,
    );
  });
  testWidgets('form returns complete draft before persistence', (tester) async {
    await _show(tester, Brightness.light, 390);
    final draft = showDialog<SelectionDraft>(
      context: tester.element(find.byType(CatalogPage)),
      builder: (_) => const CreateSelectionDialog(),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Запросить видео-визитку'));
    final fields = find.descendant(
      of: find.byType(CreateSelectionDialog),
      matching: find.byType(TextField),
    );
    final values = [
      'Весна',
      'Клиент',
      'Бренд',
      '25 000',
      'Москва',
      '21 января',
      'Модель',
      '30 секунд',
    ];
    expect(fields, findsNWidgets(values.length));
    for (var i = 0; i < values.length; i++) {
      await tester.enterText(fields.at(i), ' ${values[i]} ');
    }
    await _tap(tester, find.text('Сохранить'));
    final result = (await draft)!;
    expect(result.requestVideoIntro, isTrue);
    expect([
      result.title,
      result.clientName,
      result.brandName,
      result.budget,
      result.location,
      result.projectDates,
      result.projectRoles,
      result.videoIntroRequirements,
    ], values);
  });
  testWidgets('SEL-03: keyboard Next does not send, video off drops its text', (
    tester,
  ) async {
    await _show(tester, Brightness.light, 390);
    final draft = showDialog<SelectionDraft>(
      context: tester.element(find.byType(CatalogPage)),
      builder: (_) => const CreateSelectionDialog(),
    );
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(CreateSelectionDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.first, 'Весна');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(find.byType(CreateSelectionDialog), findsOneWidget);
    await _tap(tester, find.text('Запросить видео-визитку'));
    await tester.enterText(fields.last, '30 секунд');
    await _tap(tester, find.text('Запросить видео-визитку'));
    expect(fields, findsNWidgets(7));
    await _tap(tester, find.text('Сохранить'));
    final result = (await draft)!;
    expect(result.title, 'Весна');
    expect(result.requestVideoIntro, isFalse);
    expect(result.videoIntroRequirements, isEmpty);
  });
  testWidgets('SEL-02: a page opened by link never asks for client and budget', (
    tester,
  ) async {
    final privateReads = <String>[];
    final router = await _show(
      tester,
      Brightness.light,
      390,
      path: '/s/view',
      privateReads: privateReads,
    );
    expect(find.text('Весенняя кампания'), findsOneWidget);
    expect(find.textContaining('Studio', findRichText: true), findsWidgets);
    expect(find.textContaining('СЕКРЕТ', findRichText: true), findsNothing);
    router.go('/s/vote');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsWidgets);
    expect(find.textContaining('СЕКРЕТ', findRichText: true), findsNothing);
    expect(privateReads, isEmpty);
  });
  testWidgets('SEL-02: a guest never sees or asks for the manager contact', (
    tester,
  ) async {
    final contactReads = <String>[];
    await _show(
      tester,
      Brightness.light,
      390,
      path: '/s/view',
      contactReads: contactReads,
      sharedContact: const SelectionManagerContact(
        email: 'shared@example.invalid',
        phone: '+71111111111',
      ),
    );
    expect(find.text('Весенняя кампания'), findsOneWidget);
    expect(find.textContaining('Анна'), findsWidgets);
    expect(
      find.textContaining('example.invalid', findRichText: true),
      findsNothing,
    );
    expect(find.textContaining('+7', findRichText: true), findsNothing);
    expect(contactReads, isEmpty);
  });
  testWidgets('SEL-02: a signed-in viewer sees only the contact the server shares', (
    tester,
  ) async {
    await _show(
      tester,
      Brightness.light,
      390,
      path: '/s/view',
      viewerSignedIn: true,
      sharedContact: const SelectionManagerContact(
        email: 'shared@example.invalid',
        phone: '+71111111111',
      ),
    );
    expect(
      find.textContaining(
        'shared@example.invalid · +71111111111',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('manager@example.invalid', findRichText: true),
      findsNothing,
    );
  });
  testWidgets('SEL-02: signed in without mutual subscription: no contact', (
    tester,
  ) async {
    final contactReads = <String>[];
    await _show(
      tester,
      Brightness.light,
      390,
      path: '/s/view',
      viewerSignedIn: true,
      contactReads: contactReads,
    );
    expect(contactReads, ['view']);
    expect(
      find.textContaining('example.invalid', findRichText: true),
      findsNothing,
    );
    expect(find.textContaining('+7', findRichText: true), findsNothing);
  });
  testWidgets('SEL-01: a failed creation keeps the choice and repeats the request', (
    tester,
  ) async {
    final service = _Selections();
    await _show(tester, Brightness.light, 390, selections: service);
    await _tap(tester, find.byTooltip('Выбрать').first);
    await _tap(tester, find.byTooltip('Выбрать').first);
    await _tap(tester, find.text('Выбрать (2)'));
    final fields = find.descendant(
      of: find.byType(CreateSelectionDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), 'Кампания');
    await tester.enterText(fields.at(1), 'Клиент');
    await tester.enterText(fields.at(3), '25 000');
    await _tap(tester, find.text('Сохранить'));

    expect(find.text('Неизвестная ошибка'), findsOneWidget);
    expect(find.text('Выбрать (2)'), findsOneWidget);
    expect(service.requests, hasLength(1));

    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();

    expect(service.requests, hasLength(2));
    final (first, second) = (service.requests[0], service.requests[1]);
    expect(second.$3, first.$3);
    expect(second.$2, first.$2);
    expect(second.$2, hasLength(2));
    expect(second.$1.title, 'Кампания');
    expect(second.$1.clientName, 'Клиент');
    expect(second.$1.budget, '25 000');
    expect(find.text('Выбрать (2)'), findsNothing);
    expect(find.textContaining('Кампания'), findsOneWidget);
  });
  testWidgets('FOL-01: a failed folder action is shown and changes nothing', (
    tester,
  ) async {
    final service = _Workspace();
    await _show(
      tester,
      Brightness.light,
      1440,
      path: Routes.agentFolders,
      workspace: service,
    );
    const failed = 'Неизвестная ошибка';

    await _tap(tester, find.byTooltip('Новая папка'));
    await tester.enterText(find.byType(TextField), 'Осень');
    await _tap(tester, find.text('Сохранить'));
    expect(find.text(failed), findsOneWidget);

    await _tap(tester, find.byTooltip('Действия'));
    await _tap(tester, find.text('Переименовать'));
    await tester.enterText(find.byType(TextField), 'Весна');
    await _tap(tester, find.text('Сохранить'));
    expect(find.text(failed), findsOneWidget);
    expect(find.text('Весенняя кампания'), findsWidgets);

    await _tap(tester, find.byTooltip('Действия'));
    await _tap(tester, find.text('Удалить папку'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Удалить'));
    expect(find.text(failed), findsOneWidget);
    expect(find.text('Весенняя кампания'), findsWidgets);

    expect(service.calls, [
      'create:Осень',
      'rename:spring:Весна',
      'delete:spring',
    ]);
  });
  testWidgets('FOL-01: cancelling the folder name leaves no error behind', (
    tester,
  ) async {
    final service = _Workspace();
    await _show(
      tester,
      Brightness.dark,
      390,
      path: Routes.agentFolders,
      workspace: service,
    );
    await _tap(tester, find.byTooltip('Новая папка'));
    await tester.enterText(find.byType(TextField), 'Черновик');
    await _tap(tester, find.text('Отмена'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    expect(service.calls, isEmpty);
  });
  testWidgets('FOL-01: deleting an open folder on a phone returns to the list', (
    tester,
  ) async {
    final service = _Workspace()..offline = false;
    await _show(
      tester,
      Brightness.light,
      390,
      path: Routes.agentFolders,
      workspace: service,
    );
    await _tap(tester, find.text('Весенняя кампания'));
    expect(find.byTooltip('Действия'), findsOneWidget);
    await _tap(tester, find.byTooltip('Действия'));
    await _tap(tester, find.text('Удалить папку'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Удалить'));
    expect(service.calls, ['delete:spring']);
    expect(find.byTooltip('Действия'), findsNothing);
    expect(find.text('Мои папки'), findsOneWidget);
  });
  for (final brightness in Brightness.values) {
    for (final (width, lang) in [
      (320.0, 'ru'),
      (390.0, 'ru'),
      (768.0, 'en'),
      (900.0, 'en'),
      (1440.0, 'ru'),
    ]) {
      final name = 'admin-catalog-${width.toInt()}-$lang-${brightness.name}';
      testWidgets(name, (tester) async {
        final router = await _show(
          tester,
          brightness,
          width,
          shell: true,
          path: Routes.catalogAdmin,
          lang: lang,
          scale: width == 320 ? 1.5 : 1,
        );
        final label = lang == 'ru' ? 'В админку' : 'Back to admin';
        final desktop = width >= 900;
        final back = desktop ? find.text(label) : find.byTooltip(label);
        final title = find
            .descendant(
              of: find.byType(CatalogPage),
              matching: find.text(lang == 'ru' ? 'Каталог' : 'Catalog'),
            )
            .first;
        expect(back.hitTestable(), findsOneWidget);
        expect(find.text(label), desktop ? findsOneWidget : findsNothing);
        expect(find.text('Александра'), findsWidgets);
        final palette = tester.element(title).studio;
        expect(palette.dark, brightness == Brightness.dark);
        if (desktop) {
          expect(
            tester.getBottomLeft(back).dy,
            lessThan(tester.getTopLeft(title).dy),
          );
        } else {
          expect(
            tester.getCenter(back).dx,
            lessThan(tester.getTopLeft(title).dx),
          );
          expect(
            tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
            isFalse,
          );
          expect(tester.getRect(title).height, lessThanOrEqualTo(48));
          expect(
            tester.getRect(title).center.dy,
            closeTo(tester.getCenter(back).dy, 1),
          );
          expect(
            tester.widget<Icon>(find.byIcon(Icons.arrow_back_rounded)).color,
            palette.ink,
          );
        }
        await _snapshot(tester, name);
        await _tap(tester, back);
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          Routes.admin,
        );
        router.go(Routes.search);
        await tester.pumpAndSettle();
        expect(find.byType(CatalogPage), findsOneWidget);
        expect(find.text(label), findsNothing);
        expect(find.byTooltip(label), findsNothing);
      });
    }
    testWidgets('admin-catalog resize keeps filters ${brightness.name}', (
      tester,
    ) async {
      final catalog = _Catalog();
      final router = await _show(
        tester,
        brightness,
        899,
        shell: true,
        path: Routes.catalogAdmin,
        controller: catalog,
      );
      await _tap(tester, find.text('Модель').first);
      expect(catalog.hasActiveFilters, isTrue);
      expect(find.byTooltip('В админку'), findsOneWidget);
      tester.view.physicalSize = const Size(900, 844);
      await tester.pumpAndSettle();
      expect(find.text('В админку').hitTestable(), findsOneWidget);
      expect(find.byTooltip('В админку'), findsNothing);
      expect(catalog.hasActiveFilters, isTrue);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.text('В админку'), findsNothing);
      expect(find.byTooltip('В админку').hitTestable(), findsOneWidget);
      expect(catalog.hasActiveFilters, isTrue);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        Routes.catalogAdmin,
      );
    });
    testWidgets('catalog inherits shell theme ${brightness.name}', (
      tester,
    ) async {
      await _show(tester, brightness, 390, shell: true);
      expect(
        Theme.of(tester.element(find.byType(CatalogPage))).brightness,
        brightness,
      );
      await _snapshot(tester, 'navigation-${brightness.name}-390');
      await _tap(tester, find.byTooltip('Папки'));
      expect(
        Theme.of(tester.element(find.byType(AgentFoldersPage))).brightness,
        brightness,
      );
    });
    for (final width in [320.0, 390.0, 768.0, 1440.0]) {
      testWidgets('public selection ${brightness.name} $width', (tester) async {
        final router = await _show(
          tester,
          brightness,
          width,
          path: '/s/view',
          lang: width == 768 ? 'en' : 'ru',
          scale: width == 320 || width == 768 ? 1.5 : 1,
        );
        expect(find.text('Весенняя кампания'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        if (width == 390 || width == 1440) {
          await _snapshot(tester, 'public-${brightness.name}-${width.toInt()}');
        }
        router.go('/s/vote');
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsWidgets);
        if (width == 390 || width == 1440) {
          await _snapshot(tester, 'vote-${brightness.name}-${width.toInt()}');
        }
        if (width == 390) {
          await tester.drag(find.byType(ListView).first, const Offset(0, -320));
          await tester.pumpAndSettle();
          await _snapshot(tester, 'feedback-${brightness.name}-390');
        }
        router.go('/s/hidden');
        await tester.pumpAndSettle();
        expect(find.text('Весенняя кампания'), findsNothing);
        expect(find.text('Александра'), findsNothing);
        expect(find.byType(TextField), findsNothing);
      });
    }
    for (final (width, lang) in [
      (320.0, 'ru'),
      (320.0, 'en'),
      (768.0, 'en'),
      (900.0, 'ru'),
      (1440.0, 'en'),
    ]) {
      testWidgets('catalog and folders at 150% $lang $width', (tester) async {
        final catalog = _Catalog();
        final router = await _show(
          tester,
          brightness,
          width,
          scale: 1.5,
          lang: lang,
          controller: catalog,
        );
        final ru = lang == 'ru';
        if (width < 900) {
          await _tap(tester, find.byTooltip(ru ? 'Фильтры' : 'Filters'));
          expect(find.text(ru ? 'Сбросить' : 'Reset'), findsNothing);
          await _tap(tester, find.text(ru ? 'Модель' : 'Model').last);
          expect(catalog.hasActiveFilters, isTrue);
          await _tap(tester, find.text(ru ? 'Сбросить' : 'Reset'));
          expect(catalog.hasActiveFilters, isFalse);
          await _tap(tester, find.byIcon(Icons.close_rounded).last);
          await _tap(tester, find.byIcon(Icons.playlist_add_rounded).first);
          expect(find.text('Весенняя кампания'), findsOneWidget);
          await _tap(tester, find.text(ru ? 'Подборка' : 'Selection'));
          expect(find.byType(CreateSelectionDialog), findsOneWidget);
          await _tap(tester, find.text(ru ? 'Отмена' : 'Cancel'));
        } else {
          await _tap(tester, find.byTooltip(ru ? 'Сортировка' : 'Sort'));
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        router.go(Routes.agentFolders);
        await tester.pumpAndSettle();
        if (width < 900) await _tap(tester, find.text('Весенняя кампания'));
        await _tap(
          tester,
          find.byTooltip(ru ? 'Действия с анкетой' : 'Profile actions').first,
        );
        expect(
          find.text(ru ? 'Убрать из папки' : 'Remove from folder'),
          findsOneWidget,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      });
    }
    testWidgets(
      'selection preserves multiple choices on cancel ${brightness.name}',
      (tester) async {
        await _show(tester, brightness, 390);
        await _tap(tester, find.byTooltip('Выбрать').first);
        await _tap(tester, find.byTooltip('Выбрать').first);
        await _snapshot(tester, 'selected-${brightness.name}-390');
        await _tap(tester, find.text('Выбрать (2)'));
        await _tap(tester, find.text('Сохранить'));
        expect(find.text('Введите название проекта'), findsOneWidget);
        await tester.enterText(
          find
              .descendant(
                of: find.byType(CreateSelectionDialog),
                matching: find.byType(TextField),
              )
              .first,
          'Кампания',
        );
        await tester.pumpAndSettle();
        expect(find.text('Введите название проекта'), findsNothing);
        await _tap(tester, find.text('Запросить видео-визитку'));
        expect(find.text('Требования к видео-визитке'), findsOneWidget);
        await _tap(tester, find.text('Отмена'));
        expect(find.text('Выбрать (2)'), findsOneWidget);
        await _tap(tester, find.byTooltip('Выбрано').first);
        expect(find.text('Выбрать (1)'), findsOneWidget);
      },
    );
    for (final width in [390.0, 1440.0]) {
      final suffix = '${brightness.name}-${width.toInt()}';
      testWidgets('catalog $suffix', (tester) async {
        await _show(tester, brightness, width);
        expect(find.text('Александра'), findsWidgets);
        await _snapshot(tester, 'catalog-$suffix');
        if (width < 900) {
          await _tap(tester, find.byTooltip('Фильтры'));
          await _snapshot(tester, 'filters-$suffix');
        }
      });
      testWidgets('folders $suffix', (tester) async {
        await _show(tester, brightness, width, path: Routes.agentFolders);
        await _snapshot(tester, 'folders-$suffix');
        if (width < 900) {
          await _tap(tester, find.text('Весенняя кампания'));
          await _snapshot(tester, 'folder-$suffix');
        }
      });
      testWidgets('selection $suffix', (tester) async {
        await _show(tester, brightness, width, path: '/create');
        await _snapshot(tester, 'create-$suffix');
      });
    }
  }
}
