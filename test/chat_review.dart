// Explicit, offline UI review. No playback, push registration or message writes.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/entitlements_provider.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/push_notifications_service.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/chat/chat_models.dart';
import 'package:modelapp/features/chat/chat_page.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/chat/chats_page.dart';
import 'package:modelapp/features/chat/invitations_page.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/features/notifications/notifications_page.dart';
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;
import 'release_ui_test.dart' show FakeChatService;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _thread = '${Routes.chatPrefix}spring';
const _project = 'Весенний лукбук';

class _LocalChat extends FakeChatService {
  _LocalChat([this.search]);

  /// What the server finds in messages; a test may make it fail.
  final Future<Set<String>> Function(String query)? search;

  @override
  Future<Set<String>> searchMyChatIds({
    required String query,
    int limit = 100,
  }) async => await search?.call(query) ?? {};
}

ChatListItem _row(
  String id,
  String name,
  String project, {
  bool voice = false,
  bool request = false,
}) => ChatListItem(
  id: id,
  // Match ChatService: the account is the title, the casting is context.
  selectionTitle: name,
  profileName: '',
  photoUrl: id == 'anna' ? 'https://example.invalid/portrait-0' : '',
  accountTag: id,
  contextLabel: project.isEmpty
      ? ''
      : 'Анкета: Анна Орлова • Кастинг: $project',
  participantRole: id == 'anna'
      ? ChatParticipantRole.client
      : ChatParticipantRole.model,
  lastMessage: voice
      ? ''
      : id == 'forma'
      ? 'Бриф съёмки.pdf'
      : id == 'kira'
      ? 'Спасибо, до встречи!'
      : 'Во сколько начало съёмки?',
  lastMessageMediaType: voice
      ? 'audio'
      : id == 'forma'
      ? 'file'
      : 'text',
  lastMessageMetadata: const {'duration_ms': 13000},
  lastMessageListenedAt: null,
  lastMessageAt: DateTime.now().subtract(
    Duration(
      minutes: switch (id) {
        'spring' => 1,
        'anna' => 17,
        'forma' => 28,
        _ => 40,
      },
    ),
  ),
  unreadCount: id == 'spring' ? 2 : 0,
  pinned: false,
  archived: false,
  hasMediaMessages: false,
  hasFileMessages: voice || id == 'forma',
  hasAudioMessages: voice,
  hasPinnedMessages: false,
  isDirect: project.isEmpty,
  isRequest: request,
);

Future<void> mountChats(
  WidgetTester t,
  String path, {
  int width = 390,
  bool dark = false,
  String lang = 'ru',
  bool offline = false,
  bool request = true,
  // So many more incoming requests and invitations, for the counters.
  int crowd = 0,
  Future<Set<String>> Function(String query)? search,
  // Invitations and notifications answer only after this: the frames of a
  // slow load can be looked at. The mount does not wait for them.
  Future<void>? gate,
  // Invitations and notifications answer with nothing.
  bool none = false,
  // Every answer of invitations and notifications fails while this says so.
  bool Function()? down,
  // The same for the list of chats.
  bool Function()? chatsDown,
}) async {
  final now = DateTime.now();
  final messages = [
    for (final (i, kind, body) in [
      (0, 'text', 'Анна, добрый день! Съёмка 21 января.'),
      (1, 'text', 'Спасибо! Пришлите, пожалуйста, бриф.'),
      (2, 'file', ''),
      (3, 'audio', ''),
    ])
      ChatMessage.fromMap({
        'id': 'm$i',
        'chat_id': 'spring',
        'sender_id': i == 1 ? 'viewer' : 'brand',
        'created_at': now.subtract(Duration(minutes: 4 - i)).toIso8601String(),
        'read_at': now.toIso8601String(),
        'body': body,
        'media_type': kind,
        if (kind != 'text') 'media_url': 'https://example.invalid/$i',
        if (kind == 'file') 'file_name': 'Бриф_Весенний_лукбук_январь.pdf',
        'file_size': 481200,
        'metadata': {'duration_ms': 13000},
      }),
  ];
  await mountFeed(
    t,
    path: path,
    width: width.toDouble(),
    dark: dark,
    lang: lang,
    scale: width == 320 ? 1.5 : 1,
    settle: gate == null,
    shellRoutes: [
      GoRoute(
        path: Routes.chats,
        builder: (_, _) => ChatsPage(chatId: width >= 1200 ? 'spring' : null),
      ),
      GoRoute(
        path: Routes.invitations,
        builder: (_, _) => const InvitationsPage(),
      ),
      GoRoute(
        path: Routes.notifications,
        builder: (_, _) => const NotificationsPage(),
      ),
    ],
    outsideRoutes: [
      GoRoute(
        path: Routes.chat,
        builder: (_, s) => ChatPage(chatId: s.pathParameters['id']!),
      ),
    ],
    extra: [
      accountEntitlementsProvider.overrideWith(
        (_) async => AccountEntitlements.fromPlan(
          plan: BillingPlan.agencyAdmin,
          role: AccountRole.admin,
          isPaidActive: true,
        ),
      ),
      chatServiceProvider.overrideWithValue(_LocalChat(search)),
      chatMessagesProvider.overrideWith((ref, id) => Stream.value(messages)),
      chatMediaProvider.overrideWith(
        (ref, id) async =>
            messages.where((m) => m.mediaType != 'text').toList(),
      ),
      pinnedChatMessagesProvider.overrideWith((ref, id) async => []),
      chatReactionsProvider.overrideWith((ref, id) => Stream.value([])),
      chatTypingStatesProvider.overrideWith((ref, id) => Stream.value([])),
      userPresenceProvider.overrideWith((ref, id) => Stream.value(null)),
      chatSummaryProvider.overrideWith(
        (ref, id) async => ChatSummary(
          id: id,
          selectionId: 'spring',
          profileId: 'a',
          modelUserId: 'viewer',
          agentUserId: 'brand',
          selectionTitle: _project,
          profileName: 'Анна Орлова',
          accountTitle: 'FORMA Studio',
          accountAvatarUrl: '',
          contextLabel: 'Кастинг: $_project',
          selectionIsPublic: true,
        ),
      ),
      chatContextsProvider.overrideWith((ref, id) async => []),
      chatParticipantAvatarsProvider.overrideWith((ref, id) async => {}),
      chatMentionTargetsProvider.overrideWith((ref, id) async => []),
      myChatsProvider.overrideWith((ref, archived) async {
        if (chatsDown?.call() ?? false) throw StateError('offline');
        return archived
            ? []
            : [
                _row('spring', 'FORMA Studio', _project, voice: true),
                _row('anna', 'Анна Орлова', 'Зимняя кампания'),
                _row('forma', 'BUREAU 21', 'Съёмка каталога'),
                _row('kira', 'Кира Власова', ''),
                if (request) _row('max', 'Максим Власов', '', request: true),
                for (var i = 0; i < crowd; i++)
                  _row('request$i', 'Запрос $i', '', request: true),
              ];
      }),
      myInvitationsProvider.overrideWith((_) async {
        await gate;
        if (offline || (down?.call() ?? false)) throw StateError('offline');
        if (none) return [];
        return [
                for (var i = 0; i <= crowd; i++)
                  CastingInvitation(
                    selectionId: i == 0 ? 'spring' : 'spring$i',
                    profileId: 'a',
                    modelUserId: 'viewer',
                    selectionTitle: _project,
                    requestVideoIntro: true,
                    videoIntroRequirements:
                        'Представьтесь и расскажите о себе за 30 секунд.',
                    profileName: 'Анна Орлова',
                    photoUrl: '',
                    accountUserId: 'brand',
                    accountName: 'FORMA Studio',
                    accountAvatarUrl: '',
                    contextLabel: 'Кастинг: $_project',
                    createdAt: now,
                  ),
              ];
      }),
      appNotificationsProvider.overrideWith((_) async {
        await gate;
        if (offline || (down?.call() ?? false)) throw StateError('offline');
        if (none) return [];
        return [
                AppNotification(
                  id: '1',
                  title: 'Приглашение на кастинг',
                  body: 'FORMA Studio · $_project',
                  route: Routes.invitations,
                  createdAt: now,
                  readAt: null,
                ),
                AppNotification(
                  id: '2',
                  title: 'Новое сообщение',
                  body: 'Анна Орлова: Во сколько начало съёмки?',
                  route: Routes.chats,
                  createdAt: now,
                  readAt: now,
                ),
              ];
      }),
      notificationPreferencesProvider.overrideWith(
        (_) async => NotificationPreferences.defaults,
      ),
      pushDeviceStatusProvider.overrideWith(
        (_) async => const PushDeviceStatus(
          state: PushPermissionState.enabled,
          platform: 'ios',
          canRequestPermission: false,
          canDisable: true,
        ),
      ),
    ],
  );
}

Future<void> _save(WidgetTester t, String file) async {
  await t.pumpAndSettle();
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('feed-review')),
  );
  final image = await screen.toImage();
  try {
    await expectLater(image, matchesGoldenFile('$_dir/Chats-After/$file.png'));
  } finally {
    image.dispose();
  }
}

// A single unbounded viewport can produce hundreds of cascading exceptions.
// Keep the first cause in the report, still fail the scenario after capture.
void _review(String label, WidgetTesterCallback check) {
  testWidgets(label, (t) async {
    final previous = FlutterError.onError;
    FlutterErrorDetails? first;
    FlutterError.onError = (error) => first ??= error;
    try {
      await check(t);
    } finally {
      FlutterError.onError = previous;
    }
    if (first != null) {
      fail('$label: ${first!.exceptionAsString().split('\n').first}');
    }
  });
}

void main() {
  fixture.setupAccounts();
  for (final (w, dark, lang) in [
    (390, false, 'ru'),
    (390, true, 'ru'),
    (1440, true, 'ru'),
    (768, false, 'en'),
    (320, true, 'ru'),
  ]) {
    final suffix = '$w-$lang-${dark ? 'dark' : 'light'}';
    for (final (name, path) in [
      ('list', Routes.chats),
      ('thread', _thread),
      ('invites', Routes.invitations),
      ('alerts', Routes.notifications),
    ]) {
      _review('$name-$suffix', (t) async {
        await mountChats(t, path, width: w, dark: dark, lang: lang);
        await _save(t, '$name-$suffix');
        if (path == Routes.invitations && w < 960) {
          await t.tap(find.text('FORMA Studio').first);
          await _save(t, 'detail-$suffix');
          expect(find.textContaining('30 секунд'), findsWidgets);
        }
        if (path == Routes.chats && w == 390) {
          await t.tap(find.textContaining('Запросы').first);
          await _save(t, 'requests-$suffix');
          expect(find.textContaining('Максим'), findsWidgets);
        }
        if (path == _thread && w == 320) {
          await t.tap(
            find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  w.semanticsLabel == 'Бриф_Весенний_лукбук_январь.pdf',
            ),
          );
          await _save(t, 'file-$suffix');
          expect(find.byType(Dialog), findsOneWidget);
          await t.tap(find.byTooltip('Закрыть'));
          await t.pumpAndSettle();
          await t.tap(find.byTooltip('Прикрепить'));
          await _save(t, 'attach-$suffix');
          expect(find.text('Камера'), findsOneWidget);
        }
        if (path == _thread && w == 390) {
          t.view.viewInsets = const FakeViewPadding(bottom: 270);
          await _save(t, 'keyboard-$suffix');
        }
      });
    }
  }
  for (final path in [Routes.notifications, Routes.invitations]) {
    _review('offline $path', (t) async {
      await mountChats(t, path, offline: true);
      await _save(t, 'offline-${path.substring(1)}');
    });
  }
  _review('unmatched chat query', (t) async {
    await mountChats(t, Routes.chats, request: false);
    await t.enterText(find.byType(EditableText).first, 'Киностудия');
    await t.pump(const Duration(milliseconds: 500));
    await _save(t, 'no-match');
  });
  _review('archive', (t) async {
    await mountChats(t, Routes.chats, request: false);
    await t.tap(find.byTooltip('Архив'));
    await _save(t, 'archive');
    expect(find.text('Архив пуст'), findsOneWidget);
  });
  for (final (label, file) in [('Голосовые', 'voice'), ('Файлы', 'files')]) {
    _review('filter $file', (t) async {
      await mountChats(t, Routes.chats, request: false);
      await t.tap(find.byTooltip('Фильтр'));
      await t.pumpAndSettle();
      await t.tap(find.text(label).first);
      await _save(t, 'filter-$file');
      expect(find.textContaining('FORMA'), findsWidgets);
      expect(find.textContaining('Кира'), findsNothing);
    });
  }
}
