import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/app_top_bar.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/core/tab_alerts.dart';
import 'package:modelapp/features/castings/castings_provider.dart';
import 'package:modelapp/features/chat/chat_actions_menu.dart';
import 'package:modelapp/features/chat/chat_models.dart';
import 'package:modelapp/features/chat/chat_page.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/chat/chat_service.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/app_theme.dart';

class FakeChatService implements ChatService {
  final deleted = <String>[];
  @override
  Future<void> deleteChatForEveryone(String chatId) async =>
      deleted.add(chatId);
  @override
  Future<void> markChatRead(String chatId) async {}
  @override
  Future<void> setTyping({
    required String chatId,
    required bool isTyping,
  }) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ProviderContainer> showUi(
  WidgetTester tester, {
  required Widget child,
  required bool ru,
  Size size = const Size(375, 667),
  StateProvider<String?>? session,
  List<Override> extra = const [],
  double scale = 1.5,
  bool admin = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...extra,
        currentUserIdProvider.overrideWith(
          (ref) => session == null ? 'me' : ref.watch(session),
        ),
        currentUserProvider.overrideWithValue(null),
        appNotificationsRealtimeProvider.overrideWith((ref) {}),
        presenceHeartbeatProvider.overrideWith((ref) {}),
        onlineUsersProvider.overrideWith((ref) => Stream.value(<String>{})),
        chatListRealtimeProvider.overrideWith((ref) {}),
        tabAlertsSyncProvider.overrideWith((ref) {}),
        isAdminProvider.overrideWith((ref) async => admin),
        unreadChatCountProvider.overrideWith((ref) async => 123),
        unreadNotificationsCountProvider.overrideWithValue(const AsyncData(2)),
        adminDashboardCountsProvider.overrideWith(
          (ref) async => const AdminDashboardCounts(safety: 1),
        ),
        actionableCastingsCountProvider.overrideWith((ref) async => 3),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildModelAppTheme(),
        locale: Locale(ru ? 'ru' : 'en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).first),
    listen: false,
  );
}

List<Override> chatOverrides(FakeChatService service) => [
  chatServiceProvider.overrideWithValue(service),
  chatMessagesProvider.overrideWith((ref, id) => Stream.value([])),
  pinnedChatMessagesProvider.overrideWith((ref, id) async => []),
  chatReactionsProvider.overrideWith((ref, id) => Stream.value([])),
  chatTypingStatesProvider.overrideWith((ref, id) => Stream.value([])),
  chatSummaryProvider.overrideWith(
    (ref, id) async => ChatSummary(
      id: id,
      selectionId: 'spring',
      profileId: 'a',
      modelUserId: 'me',
      agentUserId: '',
      selectionTitle: 'Весенняя кампания',
      profileName: 'Анна',
      accountTitle: 'Студия «Весна»',
      accountAvatarUrl: '',
      contextLabel: 'Кастинг: Весенняя кампания',
      selectionIsPublic: true,
    ),
  ),
  chatContextsProvider.overrideWith((ref, id) async => []),
  chatParticipantAvatarsProvider.overrideWith((ref, id) async => {}),
  chatMentionTargetsProvider.overrideWith((ref, id) async => []),
];

void main() {
  testWidgets(
    'chat header hides destructive action and targets the visible chat',
    (tester) async {
      final service = FakeChatService();
      var closed = false;
      await showUi(
        tester,
        ru: true,
        extra: chatOverrides(service),
        child: ChatPage(
          chatId: 'spring',
          embedded: true,
          onClose: () => closed = true,
        ),
      );
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      await tester.tap(find.byTooltip('Ещё действия с чатом'));
      await tester.pumpAndSettle();
      expect(find.text('Открыть анкету'), findsOneWidget);
      expect(find.text('Открыть кастинг'), findsOneWidget);
      await tester.tap(find.text('Удалить чат у обоих'));
      await tester.pumpAndSettle();
      expect(service.deleted, isEmpty);
      await tester.tap(find.text('Удалить чат у обоих'));
      await tester.pumpAndSettle();
      expect(service.deleted, ['spring']);
      expect(closed, isTrue);
    },
  );
  for (final ru in [true, false]) {
    final more = ru ? 'Ещё действия с чатом' : 'More chat actions';
    final delete = ru ? 'Удалить чат у обоих' : 'Delete chat for both';
    final chats = ru ? 'Чаты' : 'Chats';
    final profile = ru ? 'Мой аккаунт' : 'My account';
    for (final size in [
      const Size(320, 568),
      const Size(375, 667),
      const Size(430, 932),
    ]) {
      testWidgets('all six tabs fit $size with 150% text, ru=$ru', (
        tester,
      ) async {
        await showUi(
          tester,
          child: const AppBottomNav(currentIndex: 3),
          ru: ru,
          size: size,
        );
        for (final tab in [
          profile,
          chats,
          ru ? 'Кастинги' : 'Castings',
          ru ? 'Лента' : 'Feed',
          ru ? 'Админ' : 'Admin',
          ru ? 'Каталог' : 'Catalog',
        ]) {
          final button = find.bySemanticsLabel(tab);
          expect(button, findsOneWidget);
          expect(tester.getSemantics(button).label, tab);
          expect(tester.getSize(button).width, greaterThanOrEqualTo(44));
          expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
          expect(find.byTooltip(tab), findsOneWidget);
          expect(
            find.text(tab),
            tab == profile ? findsOneWidget : findsNothing,
          );
        }
        expect(
          tester
              .renderObject<RenderParagraph>(find.text(profile))
              .didExceedMaxLines,
          isFalse,
        );
        expect(tester.getSemantics(find.bySemanticsLabel(chats)).value, '123');
        expect(find.text('99+'), findsOneWidget);
        expect(
          tester.getSemantics(find.text(profile)),
          matchesSemantics(
            label: profile,
            value: '2',
            isButton: true,
            hasTapAction: true,
            isSelected: true,
            hasSelectedState: true,
          ),
        );
      });
    }
    testWidgets(
      'desktop sections do not cover account actions at 900px ru=$ru',
      (tester) async {
        await showUi(
          tester,
          child: const AppTopBar(currentIndex: 2),
          ru: ru,
          size: const Size(900, 760),
        );
        expect(find.text(chats).hitTestable(), findsOneWidget);
        expect(
          find
              .byTooltip(ru ? 'Включить тёмную тему' : 'Switch to dark mode')
              .hitTestable(),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.search_rounded).hitTestable(), findsOneWidget);
        expect(
          tester.getTopRight(find.text(chats)).dx,
          lessThan(tester.getTopLeft(find.byIcon(Icons.search_rounded)).dx),
        );
      },
    );
    testWidgets(
      'menu preserves shortcuts; only explicit confirmation deletes once, ru=$ru',
      (tester) async {
        var profileOpens = 0, castingOpens = 0, deletes = 0;
        final done = Completer<void>();
        await showUi(
          tester,
          ru: ru,
          child: ChatActionsMenu(
            title: 'Анна',
            onOpenProfile: () => profileOpens++,
            onOpenCasting: () => castingOpens++,
            onDeleteChat: () async {
              deletes++;
              await done.future;
            },
          ),
        );
        Future<void> choose(String label) async {
          await tester.tap(find.byTooltip(more));
          await tester.pumpAndSettle();
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }

        expect(find.text(delete), findsNothing);
        await choose(ru ? 'Открыть анкету' : 'Open profile');
        await choose(ru ? 'Открыть кастинг' : 'Open casting');
        expect((profileOpens, castingOpens), (1, 1));
        await choose(delete);
        expect(find.text('Анна'), findsOneWidget);
        expect(find.text('$delete?'), findsOneWidget);
        expect(
          find.textContaining(ru ? 'Восстановить' : 'undo'),
          findsOneWidget,
        );
        await tester.tap(find.text(ru ? 'Отмена' : 'Cancel'));
        await tester.pumpAndSettle();
        expect(deletes, 0);
        await choose(delete);
        final pos = tester.getCenter(find.text(delete));
        await tester.tapAt(pos);
        await tester.tapAt(pos);
        await tester.pumpAndSettle();
        expect(deletes, 1);
        expect(find.byType(AlertDialog), findsNothing);
        done.complete();
        await tester.pumpAndSettle();
        expect(find.byTooltip(more), findsOneWidget);
      },
    );
  }

  testWidgets('switching accounts dismisses deletion without invoking it', (
    tester,
  ) async {
    final session = StateProvider<String?>((ref) => 'me');
    var deletes = 0;
    final scope = await showUi(
      tester,
      ru: false,
      session: session,
      child: ChatActionsMenu(
        title: 'Demo',
        onDeleteChat: () async {
          deletes++;
        },
      ),
    );
    await tester.tap(find.byTooltip('More chat actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete chat for both'));
    await tester.pumpAndSettle();
    expect(find.text('Demo'), findsOneWidget);
    scope.read(session.notifier).state = 'other';
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(deletes, 0);
  });
}
