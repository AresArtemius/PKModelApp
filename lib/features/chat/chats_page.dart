import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_error_mapper.dart';
import '../../core/router.dart';
import '../../core/tab_alerts.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/brand_pill_button.dart';
import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../../ui/brand/appearance_button.dart';
import '../../ui/brand/studio_theme.dart';
import '../notifications/app_notifications.dart';
import 'chat_models.dart';
import 'chat_page.dart';
import 'chat_providers.dart';

const double _chatsDesktopBreakpoint = 900;
const double _chatsDesktopMaxWidth = 1480;
const double _chatsDesktopListWidth = 430;

/// v2 (web): the chats page is a full-width two-column layout — the
/// conversation list on the left, the open conversation on the right —
/// with no cards, pills or empty side margins.
const bool _chatsV2 = uiV2;
const double _chatsV2ListWidth = 400;

enum _ChatRoleFilter {
  all,
  model,
  client,

  /// Step 35: direct chats started by strangers, not answered yet. Shown
  /// separately from the role filters.
  requests;

  String label(bool ru) {
    return switch (this) {
      _ChatRoleFilter.all => ru ? 'ВСЕ' : 'ALL',
      _ChatRoleFilter.model => ru ? 'КАК МОДЕЛЬ' : 'AS MODEL',
      _ChatRoleFilter.client => ru ? 'КАК ЗАКАЗЧИК' : 'AS CLIENT',
      _ChatRoleFilter.requests => ru ? 'ЗАПРОСЫ' : 'REQUESTS',
    };
  }

  String labelV2(bool ru) {
    return switch (this) {
      _ChatRoleFilter.all => ru ? 'Все' : 'All',
      _ChatRoleFilter.model => ru ? 'Как модель' : 'As model',
      _ChatRoleFilter.client => ru ? 'Как заказчик' : 'As client',
      _ChatRoleFilter.requests => ru ? 'Запросы' : 'Requests',
    };
  }

  bool matches(ChatListItem item) {
    return switch (this) {
      _ChatRoleFilter.all => !item.isRequest,
      _ChatRoleFilter.model =>
        !item.isRequest && item.participantRole == ChatParticipantRole.model,
      _ChatRoleFilter.client =>
        !item.isRequest && item.participantRole == ChatParticipantRole.client,
      _ChatRoleFilter.requests => item.isRequest,
    };
  }

  String emptyTitle(bool ru) {
    return switch (this) {
      _ChatRoleFilter.all => ru ? 'ЧАТОВ НЕТ' : 'NO CHATS',
      _ChatRoleFilter.model =>
        ru ? 'ЧАТОВ КАК МОДЕЛЬ НЕТ' : 'NO CHATS AS MODEL',
      _ChatRoleFilter.client =>
        ru ? 'ЧАТОВ КАК ЗАКАЗЧИК НЕТ' : 'NO CHATS AS CLIENT',
      _ChatRoleFilter.requests => ru ? 'ЗАПРОСОВ НЕТ' : 'NO REQUESTS',
    };
  }

  String emptyMessage(bool ru) {
    return switch (this) {
      _ChatRoleFilter.all =>
        ru
            ? 'Откройте приглашение или подборку, чтобы начать диалог.'
            : 'Open an invitation or selection to start a conversation.',
      _ChatRoleFilter.model =>
        ru
            ? 'Здесь будут диалоги, где пишут по вашим анкетам.'
            : 'Conversations about your profiles will appear here.',
      _ChatRoleFilter.client =>
        ru
            ? 'Здесь будут диалоги, которые вы начали как заказчик.'
            : 'Conversations you started as a client will appear here.',
      _ChatRoleFilter.requests =>
        ru
            ? 'Первые сообщения от незнакомых людей будут ждать здесь.'
            : 'First messages from people you do not know will wait here.',
    };
  }
}

enum _ChatContentFilter {
  all,
  unread,
  pinned,
  media,
  files,
  voice;

  String label(bool ru) {
    return switch (this) {
      _ChatContentFilter.all => ru ? 'ВСЕ СООБЩЕНИЯ' : 'ALL MESSAGES',
      _ChatContentFilter.unread => ru ? 'НОВЫЕ' : 'UNREAD',
      _ChatContentFilter.pinned => ru ? 'ЗАКРЕП' : 'PINNED',
      _ChatContentFilter.media => ru ? 'МЕДИА' : 'MEDIA',
      _ChatContentFilter.files => ru ? 'ФАЙЛЫ' : 'FILES',
      _ChatContentFilter.voice => ru ? 'ГОЛОСОВЫЕ' : 'VOICE',
    };
  }

  String labelV2(bool ru) {
    return switch (this) {
      _ChatContentFilter.all => ru ? 'Все сообщения' : 'All messages',
      _ChatContentFilter.unread => ru ? 'Непрочитанные' : 'Unread',
      _ChatContentFilter.pinned => ru ? 'Закреплённые' : 'Pinned',
      _ChatContentFilter.media => ru ? 'Медиа' : 'Media',
      _ChatContentFilter.files => ru ? 'Файлы' : 'Files',
      _ChatContentFilter.voice => ru ? 'Голосовые' : 'Voice',
    };
  }

  IconData get icon {
    return switch (this) {
      _ChatContentFilter.all => Icons.all_inbox_rounded,
      _ChatContentFilter.unread => Icons.mark_chat_unread_rounded,
      _ChatContentFilter.pinned => Icons.push_pin_rounded,
      _ChatContentFilter.media => Icons.photo_library_rounded,
      _ChatContentFilter.files => Icons.attach_file_rounded,
      _ChatContentFilter.voice => Icons.mic_rounded,
    };
  }

  bool matches(ChatListItem item) {
    return switch (this) {
      _ChatContentFilter.all => true,
      _ChatContentFilter.unread => item.unreadCount > 0,
      _ChatContentFilter.pinned => item.pinned || item.hasPinnedMessages,
      _ChatContentFilter.media => item.hasMediaMessages,
      _ChatContentFilter.files => item.hasFileMessages,
      _ChatContentFilter.voice => item.hasAudioMessages,
    };
  }
}

TextStyle _chatTitleStyle({
  Color color = kTextDark,
  double size = 18,
  double spacing = 1.4,
  FontWeight weight = FontWeight.w800,
}) {
  return BrandTheme.pillText.copyWith(
    color: color,
    fontSize: size,
    letterSpacing: spacing,
    fontWeight: weight,
  );
}

String _formatVoicePreviewDuration(Duration? duration) {
  final value = duration ?? Duration.zero;
  final totalSeconds = value.inSeconds.clamp(0, 24 * 60 * 60);
  final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

class ChatsPage extends ConsumerStatefulWidget {
  const ChatsPage({super.key, this.chatId});

  /// Step 28 (web): the conversation from the URL (`/chats/:id`).
  final String? chatId;

  @override
  ConsumerState<ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends ConsumerState<ChatsPage> {
  final _searchController = TextEditingController();
  Timer? _searchDebounceTimer;
  String _query = '';
  String _serverSearchQuery = '';
  Set<String> _serverSearchChatIds = const <String>{};
  bool _serverSearchLoading = false;
  // The search in messages did not answer: what is shown comes from the
  // chat list alone and must not be read as "nothing found".
  bool _serverSearchFailed = false;
  String? _selectedChatId;
  String? _lastQueryChatId;
  bool _archived = false;
  _ChatRoleFilter _roleFilter = _ChatRoleFilter.all;
  _ChatContentFilter _contentFilter = _ChatContentFilter.all;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      final value = _searchController.text;
      // The controller also reports a moved cursor: the same text is not a
      // new search and must not wipe the outcome of the last one.
      if (value == _query) return;
      setState(() => _query = value);
      _scheduleServerChatSearch(value);
    });
  }

  @override
  void dispose() {
    _searchDebounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _scheduleServerChatSearch(String value) {
    _searchDebounceTimer?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _serverSearchQuery = '';
        _serverSearchChatIds = const <String>{};
        _serverSearchLoading = false;
        _serverSearchFailed = false;
      });
      return;
    }
    setState(() {
      _serverSearchLoading = true;
      _serverSearchFailed = false;
    });
    _searchDebounceTimer = Timer(const Duration(milliseconds: 320), () {
      unawaited(_runServerChatSearch(query));
    });
  }

  /// Asks the server again for the query that is in the field now.
  void _retryServerChatSearch() {
    final query = _query.trim();
    if (query.isEmpty || _serverSearchLoading) return;
    _searchDebounceTimer?.cancel();
    setState(() {
      _serverSearchLoading = true;
      _serverSearchFailed = false;
    });
    unawaited(_runServerChatSearch(query));
  }

  Future<void> _runServerChatSearch(String query) async {
    try {
      final ids = await ref
          .read(chatServiceProvider)
          .searchMyChatIds(query: query);
      if (!mounted || _query.trim() != query) return;
      setState(() {
        _serverSearchQuery = query;
        _serverSearchChatIds = ids;
        _serverSearchLoading = false;
        _serverSearchFailed = false;
      });
    } catch (_) {
      if (!mounted || _query.trim() != query) return;
      setState(() {
        _serverSearchQuery = query;
        _serverSearchChatIds = const <String>{};
        _serverSearchLoading = false;
        _serverSearchFailed = true;
      });
    }
  }

  Future<void> _setPinned(ChatListItem item, bool value) async {
    await ref
        .read(chatServiceProvider)
        .setChatPinned(chatId: item.id, pinned: value);
    ref.invalidate(myChatsProvider(_archived));
  }

  Future<void> _setArchived(ChatListItem item, bool value) async {
    await ref
        .read(chatServiceProvider)
        .setChatArchived(chatId: item.id, archived: value);
    if (_activeChatId == item.id) _selectChat(null);
    ref.invalidate(myChatsProvider(_archived));
    ref.invalidate(myChatsProvider(!_archived));
  }

  /// The open conversation: on the web it is the route (`/chats/:id`), so
  /// F5 and shared links keep it; native keeps it in state.
  String? get _activeChatId => _chatsV2 ? widget.chatId : _selectedChatId;

  void _selectChat(String? chatId) {
    final id = chatId?.trim() ?? '';
    if (_chatsV2) {
      final target = id.isEmpty ? Routes.chats : Routes.chatsLocation(id);
      if (GoRouterState.of(context).uri.path != target) context.go(target);
      return;
    }
    setState(() => _selectedChatId = id.isEmpty ? null : id);
  }

  List<ChatListItem> _visibleItems(List<ChatListItem> items) {
    final query = _query.trim();
    return items
        .where((item) {
          final localMatch = item.matches(query);
          final serverMatch =
              _serverSearchQuery == query &&
              _serverSearchChatIds.contains(item.id);
          return (localMatch || serverMatch) &&
              _roleFilter.matches(item) &&
              _contentFilter.matches(item);
        })
        .toList(growable: false);
  }

  /// `/chats?chat=<id>` opens that conversation: inside the two-column
  /// layout on wide screens, as its own page on narrow ones.
  void _syncQueryChat(BuildContext context, bool isDesktop) {
    final queryChat = GoRouterState.of(
      context,
    ).uri.queryParameters[Routes.chatsChatParam]?.trim();
    if (_chatsV2) {
      // Old `?chat=` links become `/chats/:id`; on a narrow screen the
      // conversation opens as its own page over the list.
      final routeChat = widget.chatId?.trim() ?? '';
      final wanted = routeChat.isNotEmpty ? routeChat : (queryChat ?? '');
      if (wanted.isEmpty || wanted == _lastQueryChatId) return;
      _lastQueryChatId = wanted;
      if (isDesktop && routeChat.isNotEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (isDesktop) {
          context.go(Routes.chatsLocation(wanted));
        } else {
          context.go(Routes.chats);
          context.push('${Routes.chatPrefix}$wanted');
        }
      });
      return;
    }
    if (queryChat == null || queryChat.isEmpty) return;
    if (queryChat == _lastQueryChatId) return;
    _lastQueryChatId = queryChat;
    if (isDesktop) {
      _selectedChatId = queryChat;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.push('${Routes.chatPrefix}$queryChat');
    });
  }

  Widget _buildV2(
    BuildContext context, {
    required AppLocalizations t,
    required bool ru,
    required AsyncValue<List<ChatListItem>> chats,
    required bool isDesktop,
  }) {
    final selectedId = _activeChatId;
    final c = context.studio;
    final gutter = isDesktop ? 20.0 : 16.0;
    final inbox = ref.watch(myInvitationsProvider);
    final alerts = isDesktop
        ? 0
        : ref.watch(unreadNotificationsCountProvider).valueOrNull ?? 0;
    final requests = chats.valueOrNull?.where((i) => i.isRequest).length;
    final showRequests = _roleFilter == _ChatRoleFilter.requests;
    final filtered =
        _query.trim().isNotEmpty || _contentFilter != _ChatContentFilter.all;
    // Messages could not be searched for the query in the field.
    final searchIncomplete =
        _serverSearchFailed &&
        !_serverSearchLoading &&
        _query.trim().isNotEmpty;
    final someShown = _visibleItems(
      chats.valueOrNull ?? const <ChatListItem>[],
    ).isNotEmpty;
    final listColumn = CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              gutter,
              isDesktop ? 20 : 10,
              gutter,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        ru
                            ? (_archived ? 'Архив' : 'Чаты')
                            : (_archived ? 'Archive' : 'Chats'),
                        style: AppText.h1.copyWith(
                          color: c.ink,
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                    _V2IconButton(
                      icon: _archived
                          ? Icons.inbox_outlined
                          : Icons.archive_outlined,
                      tooltip: _archived
                          ? (ru ? 'К диалогам' : 'Back to chats')
                          : (ru ? 'Архив' : 'Archive'),
                      active: _archived,
                      onTap: () {
                        setState(() {
                          _archived = !_archived;
                          if (showRequests) _roleFilter = _ChatRoleFilter.all;
                        });
                        _selectChat(null);
                      },
                    ),
                    if (!isDesktop)
                      IconButton(
                        tooltip: ru ? 'Уведомления' : 'Notifications',
                        onPressed: () => context.push(Routes.notifications),
                        icon: Badge(
                          isLabelVisible: alerts > 0,
                          backgroundColor: c.accent,
                          child: Icon(
                            Icons.notifications_none_rounded,
                            color: c.ink,
                          ),
                        ),
                      ),
                    if (!isDesktop) const AppearanceButton(),
                  ],
                ),
                const SizedBox(height: 10),
                StudioSearchField(
                  controller: _searchController,
                  loading: _serverSearchLoading,
                  hint: ru ? 'Поиск по чатам' : 'Search chats',
                  trailing: _V2ContentFilterMenu(
                    value: _contentFilter,
                    onChanged: (value) =>
                        setState(() => _contentFilter = value),
                  ),
                ),
                const SizedBox(height: 12),
                _ChatShortcuts(
                  invitations: inbox.hasError
                      ? null
                      : inbox.valueOrNull?.length,
                  requests: requests,
                  selected: showRequests,
                  onRequests: () => setState(
                    () => _roleFilter = showRequests
                        ? _ChatRoleFilter.all
                        : _ChatRoleFilter.requests,
                  ),
                ),
                const SizedBox(height: 4),
                if (!showRequests)
                  _V2RoleTabs(
                    value: _roleFilter,
                    onChanged: (value) => setState(() => _roleFilter = value),
                  )
                else
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () =>
                          setState(() => _roleFilter = _ChatRoleFilter.all),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: Text(ru ? 'К диалогам' : 'Back to chats'),
                    ),
                  ),
                if (_contentFilter != _ChatContentFilter.all)
                  Row(
                    children: [
                      Icon(_contentFilter.icon, size: 16, color: c.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _contentFilter.labelV2(ru),
                          style: AppText.small.copyWith(color: c.ink),
                        ),
                      ),
                      IconButton(
                        tooltip: ru ? 'Сбросить фильтр' : 'Reset filter',
                        onPressed: () => setState(
                          () => _contentFilter = _ChatContentFilter.all,
                        ),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                // What is listed matched by the chat list alone; the empty
                // result has its own words below.
                if (searchIncomplete && someShown)
                  Row(
                    key: const ValueKey('chat-search-incomplete'),
                    children: [
                      Icon(Icons.cloud_off_rounded, size: 16, color: c.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ru
                              ? 'Поиск по сообщениям не выполнен. Показаны совпадения по списку чатов.'
                              : 'Message search failed. Showing matches from the chat list.',
                          style: AppText.small.copyWith(color: c.ink),
                        ),
                      ),
                      TextButton(
                        onPressed: _retryServerChatSearch,
                        child: Text(ru ? 'Повторить' : 'Retry'),
                      ),
                    ],
                  ),
                Divider(height: 1, color: c.line),
              ],
            ),
          ),
        ),
        chats.when(
          loading: () => const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: SkeletonList(rows: 7, shrinkWrap: true),
            ),
          ),
          error: (e, _) => SliverFillRemaining(
            hasScrollBody: false,
            child: _V2EmptyState(
              title: t.errorUpper,
              message: AppErrorMapper.message(e, t),
              // While the answer is on its way the button says so: the old
              // failure stays on screen until then.
              action: TextButton(
                key: const ValueKey('chats-retry'),
                onPressed: chats.isLoading
                    ? null
                    : () => ref.invalidate(myChatsProvider(_archived)),
                child: Text(
                  chats.isLoading
                      ? (ru ? 'Загружаем…' : 'Loading…')
                      : (ru ? 'Повторить' : 'Retry'),
                ),
              ),
            ),
          ),
          data: (items) {
            final visible = _visibleItems(items);
            if (visible.isEmpty) {
              final emptyArchive =
                  _archived && !filtered && !showRequests && items.isEmpty;
              return SliverFillRemaining(
                hasScrollBody: false,
                child: _V2EmptyState(
                  // A search that did not finish is not "nothing found".
                  title: searchIncomplete
                      ? (ru ? 'Поиск не завершён' : 'Search incomplete')
                      : filtered
                      ? (_serverSearchLoading
                            ? (ru ? 'Идёт поиск' : 'Searching')
                            : (ru ? 'Ничего не найдено' : 'Nothing found'))
                      : emptyArchive
                      ? (ru ? 'Архив пуст' : 'Archive is empty')
                      : _roleFilter.emptyTitle(ru),
                  message: searchIncomplete
                      ? (ru
                            ? 'В списке чатов совпадений нет, а сообщения проверить не удалось. Проверьте соединение и повторите.'
                            : 'No matches in the chat list, and messages could not be searched. Check your connection and try again.')
                      : filtered
                      ? (ru
                            ? 'Измените запрос или фильтр.'
                            : 'Try another search or filter.')
                      : emptyArchive
                      ? (ru
                            ? 'Архивированные диалоги появятся здесь.'
                            : 'Archived conversations will appear here.')
                      : _roleFilter.emptyMessage(ru),
                  action: filtered
                      ? Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            if (searchIncomplete)
                              TextButton(
                                key: const ValueKey('chat-search-retry'),
                                onPressed: _retryServerChatSearch,
                                child: Text(ru ? 'Повторить' : 'Retry'),
                              ),
                            TextButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(
                                  () =>
                                      _contentFilter = _ChatContentFilter.all,
                                );
                              },
                              child: Text(
                                ru ? 'Сбросить поиск' : 'Clear search',
                              ),
                            ),
                          ],
                        )
                      : null,
                ),
              );
            }
            return SliverPadding(
              padding: const EdgeInsets.only(bottom: 24),
              sliver: SliverList.separated(
                itemCount: visible.length,
                separatorBuilder: (_, _) => Divider(
                  indent: gutter + 60,
                  endIndent: gutter,
                  height: 1,
                  color: c.line,
                ),
                itemBuilder: (context, index) {
                  final item = visible[index];
                  return _ChatRowV2(
                    key: ValueKey(item.id),
                    gutter: gutter,
                    item: item,
                    selected: isDesktop && item.id == selectedId,
                    archived: _archived,
                    onTap: isDesktop
                        ? () {
                            unawaited(
                              ref
                                  .read(tabAlertsProvider)
                                  .requestNotificationPermission(),
                            );
                            _selectChat(item.id);
                          }
                        : () => context.push('${Routes.chatPrefix}${item.id}'),
                    onPin: () => _setPinned(item, !item.pinned),
                    onArchive: () => _setArchived(item, !_archived),
                  );
                },
              ),
            );
          },
        ),
      ],
    );
    if (!isDesktop) {
      // Phone-width web: the list fills the screen, a chat opens as its
      // own page (/chat/:id) with a back arrow.
      return Scaffold(backgroundColor: context.studio.canvas, body: listColumn);
    }

    return Scaffold(
      backgroundColor: context.studio.canvas,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: _chatsV2ListWidth, child: listColumn),
          VerticalDivider(width: 1, thickness: 1, color: context.studio.line),
          Expanded(
            child: selectedId == null || selectedId.isEmpty
                ? _V2NoChatSelected(ru: ru)
                : ChatPage(
                    key: ValueKey(selectedId),
                    chatId: selectedId,
                    embedded: true,
                    onClose: () => _selectChat(null),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final chats = ref.watch(myChatsProvider(_archived));
    final isDesktop =
        MediaQuery.sizeOf(context).width >= _chatsDesktopBreakpoint;
    _syncQueryChat(context, isDesktop);
    if (_chatsV2) {
      return _buildV2(
        context,
        t: t,
        ru: ru,
        chats: chats,
        isDesktop: isDesktop,
      );
    }
    final pagePadding = isDesktop
        ? const EdgeInsets.fromLTRB(32, 24, 32, 28)
        : const EdgeInsets.fromLTRB(16, 18, 16, 24);

    return Scaffold(
      body: Stack(
        children: [
          const BrandBackground(),
          SafeArea(
            child: Padding(
              padding: pagePadding,
              child: Column(
                children: [
                  _ChatsHeader(
                    archived: _archived,
                    onArchivedChanged: (value) {
                      setState(() {
                        _archived = value;
                        _selectedChatId = null;
                      });
                    },
                    onInvitations: () => context.go(Routes.invitations),
                  ),
                  const SizedBox(height: 14),
                  _ChatsSearch(
                    controller: _searchController,
                    loading: _serverSearchLoading,
                  ),
                  const SizedBox(height: 14),
                  _ChatRoleSegments(
                    value: _roleFilter,
                    onChanged: (value) {
                      setState(() {
                        _roleFilter = value;
                        _selectedChatId = null;
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  _ChatContentSegments(
                    value: _contentFilter,
                    onChanged: (value) {
                      setState(() {
                        _contentFilter = value;
                        _selectedChatId = null;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: chats.when(
                      loading: () => const SkeletonList(rows: 7),
                      error: (e, _) => _ChatsEmptyState(
                        title: t.errorUpper,
                        message: AppErrorMapper.message(e, t),
                      ),
                      data: (items) {
                        final visible = _visibleItems(items);
                        if (visible.isEmpty) {
                          return _ChatsEmptyState(
                            title: _archived
                                ? (ru ? 'АРХИВ ПУСТ' : 'ARCHIVE IS EMPTY')
                                : _contentFilter == _ChatContentFilter.all
                                ? _roleFilter.emptyTitle(ru)
                                : (ru ? 'НИЧЕГО НЕ НАЙДЕНО' : 'NOTHING FOUND'),
                            message: _archived
                                ? (ru
                                      ? 'Архивированные диалоги появятся здесь.'
                                      : 'Archived conversations will appear here.')
                                : _contentFilter != _ChatContentFilter.all
                                ? (ru
                                      ? 'Попробуйте другой фильтр или очистите поиск.'
                                      : 'Try another filter or clear the search.')
                                : _roleFilter.emptyMessage(ru),
                          );
                        }
                        if (isDesktop) {
                          final active = visible.firstWhere(
                            (item) => item.id == _selectedChatId,
                            orElse: () => visible.first,
                          );
                          return _ChatsDesktopLayout(
                            items: visible,
                            selectedChatId: active.id,
                            archived: _archived,
                            onSelect: (item) {
                              // A click is the user gesture the browser
                              // wants before asking about notifications.
                              unawaited(
                                ref
                                    .read(tabAlertsProvider)
                                    .requestNotificationPermission(),
                              );
                              setState(() => _selectedChatId = item.id);
                            },
                            onPin: _setPinned,
                            onArchive: _setArchived,
                          );
                        }
                        return RefreshIndicator(
                          color: Colors.black,
                          backgroundColor: Colors.white,
                          onRefresh: () async =>
                              ref.invalidate(myChatsProvider(_archived)),
                          child: ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            itemCount: visible.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final item = visible[index];
                              return _ChatListTile(
                                item: item,
                                selected: false,
                                archived: _archived,
                                onTap: () => context.push(
                                  '${Routes.chatPrefix}${item.id}',
                                ),
                                onPin: () => _setPinned(item, !item.pinned),
                                onArchive: () => _setArchived(item, !_archived),
                              );
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _sentenceCaseChats(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return trimmed;
  final lower = trimmed.toLowerCase();
  return lower[0].toUpperCase() + lower.substring(1);
}

class _V2IconButton extends StatelessWidget {
  const _V2IconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: 22,
      style: IconButton.styleFrom(
        foregroundColor: active ? context.studio.accent : context.studio.ink,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.radiusMd),
        ),
      ),
      icon: Icon(icon),
    );
  }
}

class _V2ContentFilterMenu extends StatelessWidget {
  const _V2ContentFilterMenu({required this.value, required this.onChanged});

  final _ChatContentFilter value;
  final ValueChanged<_ChatContentFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final active = value != _ChatContentFilter.all;
    return PopupMenuButton<_ChatContentFilter>(
      tooltip: ru ? 'Фильтр' : 'Filter',
      onSelected: onChanged,
      color: context.studio.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tokens.radiusMd),
        side: BorderSide(color: context.studio.line),
      ),
      itemBuilder: (context) => [
        for (final filter in _ChatContentFilter.values)
          PopupMenuItem<_ChatContentFilter>(
            value: filter,
            height: 40,
            child: Row(
              children: [
                Icon(
                  filter.icon,
                  size: 18,
                  color: filter == value
                      ? context.studio.ink
                      : context.studio.muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    filter.labelV2(ru),
                    style:
                        (filter == value ? AppText.smallStrong : AppText.small)
                            .copyWith(color: context.studio.ink),
                  ),
                ),
                if (filter == value)
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: context.studio.ink,
                  ),
              ],
            ),
          ),
      ],
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        child: Icon(
          Icons.tune_rounded,
          size: 20,
          color: active ? context.studio.accent : context.studio.muted,
        ),
      ),
    );
  }
}

class _ChatShortcuts extends StatelessWidget {
  const _ChatShortcuts({
    required this.invitations,
    required this.requests,
    required this.selected,
    required this.onRequests,
  });
  final int? invitations, requests;
  final bool selected;
  final VoidCallback onRequests;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return LayoutBuilder(
      builder: (context, box) {
        final wide =
            box.maxWidth >= MediaQuery.textScalerOf(context).scale(13) * 25;
        final compact = box.maxWidth < 340;
        Widget shortcut(
          String text,
          IconData icon,
          int? count,
          bool active,
          VoidCallback onTap,
        ) {
          final radius = BorderRadius.circular(15);
          return Material(
            color: active
                ? Color.alphaBlend(
                    c.accent.withValues(alpha: c.dark ? .15 : .09),
                    c.canvas,
                  )
                : c.paper,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: active ? Colors.transparent : c.line),
            ),
            child: InkWell(
              onTap: onTap,
              borderRadius: radius,
              child: Container(
                constraints: const BoxConstraints(minHeight: 50),
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    if (!wide || !compact) ...[
                      Icon(icon, color: c.accent, size: 18),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        text,
                        style: AppText.smallStrong.copyWith(
                          fontSize: 13,
                          color: active ? c.accent : c.ink,
                          letterSpacing: -.25,
                        ),
                      ),
                    ),
                    if (count != null && count > 0) ...[
                      const SizedBox(width: 4),
                      _ConversationCount(count),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        final invites = shortcut(
          ru ? 'Приглашения' : 'Invitations',
          Icons.mail_outline_rounded,
          invitations,
          !selected,
          () => context.push(Routes.invitations),
        );
        final incoming = Semantics(
          selected: selected,
          child: shortcut(
            ru ? 'Запросы' : 'Requests',
            Icons.mark_unread_chat_alt_outlined,
            requests,
            selected,
            onRequests,
          ),
        );
        if (!wide) {
          return Column(
            children: [invites, const SizedBox(height: 6), incoming],
          );
        }
        return Row(
          children: [
            Expanded(flex: 5, child: invites),
            const SizedBox(width: 8),
            Expanded(flex: 4, child: incoming),
          ],
        );
      },
    );
  }
}

class _ConversationCount extends StatelessWidget {
  const _ConversationCount(this.value);
  final int value;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Container(
      constraints: const BoxConstraints(minWidth: 21, minHeight: 21),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: c.accent,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        value > 99 ? '99+' : '$value',
        textAlign: TextAlign.center,
        style: AppText.caption.copyWith(
          color: c.paper,
          height: 1.2,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _V2RoleTabs extends StatelessWidget {
  const _V2RoleTabs({required this.value, required this.onChanged});
  final _ChatRoleFilter value;
  final ValueChanged<_ChatRoleFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return Wrap(
      spacing: 16,
      children: [
        for (final filter in _ChatRoleFilter.values.where(
          (e) => e != _ChatRoleFilter.requests,
        ))
          Semantics(
            selected: value == filter,
            button: true,
            child: InkWell(
              onTap: () => onChanged(filter),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 40),
                padding: const EdgeInsets.only(top: 12, bottom: 9),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: filter == value ? c.accent : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  filter.labelV2(ru),
                  style: AppText.smallStrong.copyWith(
                    fontSize: 13.5,
                    color: value == filter ? c.accent : c.muted,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _OnlineBadge extends ConsumerWidget {
  const _OnlineBadge({required this.userId, required this.child});

  final String userId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online =
        userId.isNotEmpty &&
        (ref.watch(onlineUsersProvider).valueOrNull?.contains(userId) ?? false);
    if (!online) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: context.studio.success,
              shape: BoxShape.circle,
              border: Border.all(color: context.studio.canvas, width: 2.5),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChatRowV2 extends StatefulWidget {
  const _ChatRowV2({
    super.key,
    required this.item,
    required this.selected,
    required this.archived,
    required this.onTap,
    required this.onPin,
    required this.onArchive,
    this.gutter = 24,
  });

  final double gutter;
  final ChatListItem item;
  final bool selected;
  final bool archived;
  final VoidCallback onTap;
  final VoidCallback onPin;
  final VoidCallback onArchive;

  @override
  State<_ChatRowV2> createState() => _ChatRowV2State();
}

class _ChatRowV2State extends State<_ChatRowV2> {
  bool _hovered = false;

  String _contextLine(bool ru) {
    final item = widget.item;
    final parts = item.contextLabel.split('•').map((e) => e.trim());
    return [
          ...parts.where((s) => s.startsWith('Кастинг:')),
          ...parts.where((s) => !s.startsWith('Кастинг:')),
        ]
        .map((s) => s.replaceFirst(RegExp(r'^(Анкета|Кастинг):\s*'), ''))
        .where((s) => s.isNotEmpty && s != item.title && s != 'Личный диалог')
        .map((s) => _localizedContextChunk(s, ru))
        .toSet()
        .join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final unread = item.unreadCount > 0;
    final contextLine = _contextLine(ru);
    final hasLast = item.lastMessage.trim().isNotEmpty;
    final preview = hasLast
        ? _localizedPreview(item.lastMessage.trim(), ru)
        : (ru ? 'Нет сообщений' : 'No messages');

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: widget.selected
            ? context.studio.veil
            : _hovered
            ? context.studio.paper
            : Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.gutter,
                  13,
                  widget.gutter,
                  13,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _OnlineBadge(
                      userId: item.otherUserId,
                      child: _V2Avatar(
                        url: item.photoUrl,
                        size: 48,
                        name: item.title,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (item.pinned) ...[
                                Icon(
                                  Icons.push_pin_rounded,
                                  size: 14,
                                  color: context.studio.muted,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Expanded(
                                child: Text(
                                  _localizedChatTitle(item.title, ru),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.smallStrong.copyWith(
                                    fontSize: 15,
                                    height: 1.3,
                                    color: context.studio.ink,
                                    fontWeight: unread
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (item.lastMessageAt != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  _formatChatTime(item.lastMessageAt!),
                                  style: AppText.caption.copyWith(
                                    color: unread
                                        ? context.studio.ink
                                        : context.studio.muted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (contextLine.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              contextLine,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: context.studio.accent,
                              ),
                            ),
                          ],
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              if (hasLast && item.lastMessageMine) ...[
                                Icon(
                                  item.lastMessageDelivered
                                      ? Icons.done_all_rounded
                                      : Icons.done_rounded,
                                  size: 15,
                                  color: item.lastMessageRead
                                      ? context.studio.accent
                                      : context.studio.muted,
                                ),
                                const SizedBox(width: 4),
                              ],
                              if (item.lastMessageMediaType == 'file') ...[
                                Icon(
                                  Icons.description_outlined,
                                  size: 16,
                                  color: context.studio.muted,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Expanded(
                                child: item.lastMessageIsAudio
                                    ? _ChatVoicePreview(item: item)
                                    : Text(
                                        preview,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppText.small.copyWith(
                                          color: !hasLast
                                              ? context.studio.muted
                                              : unread
                                              ? context.studio.ink
                                              : context.studio.muted,
                                          fontWeight: unread
                                              ? FontWeight.w500
                                              : FontWeight.w400,
                                        ),
                                      ),
                              ),
                              if (unread) ...[
                                const SizedBox(width: 8),
                                _ConversationCount(item.unreadCount),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.selected)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: SizedBox(
                    width: 3,
                    child: ColoredBox(color: context.studio.accent),
                  ),
                ),
              if (_hovered)
                Positioned(
                  right: 10,
                  bottom: 8,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _V2RowAction(
                        icon: item.pinned
                            ? Icons.push_pin_rounded
                            : Icons.push_pin_outlined,
                        tooltip: item.pinned
                            ? (ru ? 'Открепить' : 'Unpin')
                            : (ru ? 'Закрепить' : 'Pin'),
                        onTap: widget.onPin,
                      ),
                      const SizedBox(width: 4),
                      _V2RowAction(
                        icon: widget.archived
                            ? Icons.unarchive_outlined
                            : Icons.archive_outlined,
                        tooltip: widget.archived
                            ? (ru ? 'Вернуть из архива' : 'Unarchive')
                            : (ru ? 'В архив' : 'Archive'),
                        onTap: widget.onArchive,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _V2RowAction extends StatelessWidget {
  const _V2RowAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: context.studio.canvas,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.radiusSm),
          side: BorderSide(color: context.studio.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Tokens.radiusSm),
          onTap: onTap,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(icon, size: 16, color: context.studio.ink),
          ),
        ),
      ),
    );
  }
}

class _V2Avatar extends StatelessWidget {
  const _V2Avatar({required this.url, required this.size, required this.name});
  final String url, name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final initial = name.trim().characters.take(1).toString().toUpperCase();
    final fallback = ColoredBox(
      color: c.veil,
      child: Center(
        child: Text(initial, style: AppText.h2.copyWith(color: c.ink)),
      ),
    );
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: url.trim().isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: url.trim(),
                fit: BoxFit.cover,
                alignment: const Alignment(0, -.6),
                memCacheWidth: 180,
                maxWidthDiskCache: 400,
                placeholder: (_, _) => fallback,
                errorWidget: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

class _V2EmptyState extends StatelessWidget {
  const _V2EmptyState({
    required this.title,
    required this.message,
    this.action,
  });
  final Widget? action;

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _sentenceCaseChats(title),
              textAlign: TextAlign.center,
              style: AppText.h2.copyWith(color: context.studio.ink),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppText.small.copyWith(color: context.studio.muted),
            ),
            if (action != null) action!,
          ],
        ),
      ),
    );
  }
}

class _V2NoChatSelected extends StatelessWidget {
  const _V2NoChatSelected({required this.ru});

  final bool ru;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            ru ? 'Выберите диалог' : 'Select a conversation',
            style: AppText.h2.copyWith(color: context.studio.muted),
          ),
          const SizedBox(height: 6),
          Text(
            ru
                ? 'Переписка откроется здесь.'
                : 'The conversation will open here.',
            style: AppText.small.copyWith(color: context.studio.muted),
          ),
        ],
      ),
    );
  }
}

class _ChatsHeader extends StatelessWidget {
  const _ChatsHeader({
    required this.archived,
    required this.onArchivedChanged,
    required this.onInvitations,
  });

  final bool archived;
  final ValueChanged<bool> onArchivedChanged;
  final VoidCallback onInvitations;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return Row(
      children: [
        Expanded(
          child: Text(
            ru ? 'ЧАТЫ' : 'CHATS',
            style: _chatTitleStyle(size: 24, spacing: 4),
          ),
        ),
        SizedBox(
          height: 44,
          child: BrandPillButton(
            label: ru ? 'ПРИГЛАШЕНИЯ' : 'INVITATIONS',
            style: BrandPillStyle.light,
            onTap: onInvitations,
          ),
        ),
        const SizedBox(width: 10),
        _ArchiveToggle(archived: archived, onChanged: onArchivedChanged),
      ],
    );
  }
}

class _ArchiveToggle extends StatelessWidget {
  const _ArchiveToggle({required this.archived, required this.onChanged});

  final bool archived;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => onChanged(!archived),
        child: Container(
          width: 46,
          height: 44,
          alignment: Alignment.center,
          decoration: pillDecoration(isDark: archived, radius: 18),
          child: Icon(
            archived ? Icons.markunread_mailbox_rounded : Icons.archive_rounded,
            color: archived ? Colors.white : kTextDark,
            size: 21,
          ),
        ),
      ),
    );
  }
}

class _ChatsSearch extends StatelessWidget {
  const _ChatsSearch({required this.controller, required this.loading});

  final TextEditingController controller;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: catalogSearchDecoration(radius: 22),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, color: kTextMuted),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              textCapitalization: TextCapitalization.sentences,
              controller: controller,
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: ru ? 'Поиск по чатам' : 'Search chats',
              ),
            ),
          ),
          if (loading)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: kTextMuted,
              ),
            ),
        ],
      ),
    );
  }
}

class _ChatsDesktopLayout extends StatelessWidget {
  const _ChatsDesktopLayout({
    required this.items,
    required this.selectedChatId,
    required this.archived,
    required this.onSelect,
    required this.onPin,
    required this.onArchive,
  });

  final List<ChatListItem> items;
  final String selectedChatId;
  final bool archived;
  final ValueChanged<ChatListItem> onSelect;
  final Future<void> Function(ChatListItem item, bool value) onPin;
  final Future<void> Function(ChatListItem item, bool value) onArchive;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _chatsDesktopMaxWidth),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: _chatsDesktopListWidth,
              decoration: catalogCardDecoration(),
              clipBehavior: Clip.antiAlias,
              child: ListView.separated(
                padding: const EdgeInsets.all(14),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return _ChatListTile(
                    item: item,
                    selected: item.id == selectedChatId,
                    archived: archived,
                    onTap: () => onSelect(item),
                    onPin: () => onPin(item, !item.pinned),
                    onArchive: () => onArchive(item, !archived),
                  );
                },
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Container(
                decoration: catalogCardDecoration(),
                clipBehavior: Clip.antiAlias,
                child: ChatPage(
                  key: ValueKey(selectedChatId),
                  chatId: selectedChatId,
                  embedded: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatRoleSegments extends StatelessWidget {
  const _ChatRoleSegments({required this.value, required this.onChanged});

  final _ChatRoleFilter value;
  final ValueChanged<_ChatRoleFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _ChatRoleFilter.values
            .map((filter) {
              final selected = filter == value;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => onChanged(filter),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      height: 40,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: pillDecoration(isDark: selected, radius: 999),
                      child: Text(
                        filter.label(ru),
                        style: _chatTitleStyle(
                          color: selected ? Colors.white : kTextMuted,
                          size: 11,
                          spacing: 1,
                          weight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }
}

class _ChatContentSegments extends StatelessWidget {
  const _ChatContentSegments({required this.value, required this.onChanged});

  final _ChatContentFilter value;
  final ValueChanged<_ChatContentFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _ChatContentFilter.values
            .map((filter) {
              final selected = filter == value;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => onChanged(filter),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      height: 38,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      decoration: BoxDecoration(
                        color: selected
                            ? kTextDark
                            : Colors.white.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: selected
                              ? kTextDark
                              : kBorderColor.withValues(alpha: 0.82),
                        ),
                        boxShadow: selected
                            ? BrandTheme.basePillShadow(isDark: true)
                            : const [],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            filter.icon,
                            size: 15,
                            color: selected ? Colors.white : kTextMuted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            filter.label(ru),
                            style: _chatTitleStyle(
                              color: selected ? Colors.white : kTextMuted,
                              size: 10,
                              spacing: 0.8,
                              weight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }
}

class _ChatListTile extends StatelessWidget {
  const _ChatListTile({
    required this.item,
    required this.selected,
    required this.archived,
    required this.onTap,
    required this.onPin,
    required this.onArchive,
  });

  final ChatListItem item;
  final bool selected;
  final bool archived;
  final VoidCallback onTap;
  final VoidCallback onPin;
  final VoidCallback onArchive;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(kCardRadius),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          decoration: catalogCardDecoration().copyWith(
            border: Border.all(
              color: selected
                  ? BrandTheme.redTop.withValues(alpha: 0.58)
                  : Colors.white.withValues(alpha: 0.78),
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              _ChatAvatarPreview(url: item.photoUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (item.pinned) ...[
                          const Icon(
                            Icons.push_pin_rounded,
                            size: 15,
                            color: BrandTheme.redTop,
                          ),
                          const SizedBox(width: 5),
                        ],
                        Expanded(
                          child: Text(
                            _localizedChatTitle(item.title, ru),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _chatTitleStyle(
                              size: 15,
                              spacing: 0.2,
                              weight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (item.lastMessageAt != null)
                          Text(
                            _formatChatTime(item.lastMessageAt!),
                            style: const TextStyle(
                              color: kTextMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _ChatContextSummary(item: item),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: item.lastMessageIsAudio
                              ? _ChatVoicePreview(item: item)
                              : Text(
                                  item.lastMessage.isEmpty
                                      ? (ru ? 'Диалог создан' : 'Chat created')
                                      : _localizedPreview(item.lastMessage, ru),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: item.unreadCount > 0
                                        ? kTextDark
                                        : kTextMuted,
                                    fontSize: 13,
                                    fontWeight: item.unreadCount > 0
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                        ),
                        if (item.unreadCount > 0) ...[
                          const SizedBox(width: 8),
                          Container(
                            constraints: const BoxConstraints(minWidth: 24),
                            height: 24,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            decoration: pillDecoration(
                              isDark: true,
                              radius: 999,
                            ),
                            child: Text(
                              item.unreadCount > 99
                                  ? '99+'
                                  : '${item.unreadCount}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                children: [
                  _ChatTileIconButton(
                    icon: item.pinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    onTap: onPin,
                  ),
                  const SizedBox(height: 8),
                  _ChatTileIconButton(
                    icon: archived
                        ? Icons.unarchive_rounded
                        : Icons.archive_rounded,
                    onTap: onArchive,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatVoicePreview extends StatelessWidget {
  const _ChatVoicePreview({required this.item});

  final ChatListItem item;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final unread = item.unreadCount > 0;
    final listened = item.lastMessageAudioListened;
    final duration = _formatVoicePreviewDuration(item.lastMessageAudioDuration);
    final color = unread ? context.studio.accent : context.studio.muted;
    final voice = ru ? 'Голосовое' : 'Voice';
    return Semantics(
      label: listened ? (ru ? 'Прослушано' : 'Listened') : voice,
      child: Row(
        children: [
          Icon(
            listened ? Icons.done_rounded : Icons.mic_rounded,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 86),
              child: SizedBox(
                height: 20,
                child: CustomPaint(
                  size: const Size(86, 20),
                  painter: _ChatVoicePreviewPainter(
                    seed: item.id,
                    color: color,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              duration == '00:00' ? voice : duration,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatVoicePreviewPainter extends CustomPainter {
  const _ChatVoicePreviewPainter({required this.seed, required this.color});

  final String seed;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final hash = seed.hashCode.abs();
    final bars = math.max(12, (size.width / 5).floor());
    final step = size.width / bars;
    final barWidth = math.min(2.4, step * 0.52);
    final paint = Paint()
      ..color = color.withValues(alpha: 0.74)
      ..style = PaintingStyle.fill;
    final radius = Radius.circular(barWidth);

    for (var i = 0; i < bars; i++) {
      final wave =
          0.28 +
          0.72 * ((math.sin((i + 2) * ((hash % 13) + 5) * 0.61) + 1) / 2);
      final height = math.max(4.0, size.height * wave);
      final x = i * step + (step - barWidth) / 2;
      final y = (size.height - height) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, barWidth, height), radius),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ChatVoicePreviewPainter oldDelegate) {
    return oldDelegate.seed != seed || oldDelegate.color != color;
  }
}

/// Chat list items come from the service with Russian placeholder texts
/// (media previews, direct-chat label). Map them for non-Russian locales.
String _localizedPreview(String text, bool ru) {
  if (ru) return text;
  final t = text.trim();
  if (t == 'Фото') return 'Photo';
  if (t == 'Видео') return 'Video';
  if (t == 'Файл') return 'File';
  if (t == 'Переслано') return 'Forwarded';
  if (t == 'Голосовое сообщение') return 'Voice message';
  if (t.startsWith('Голосовое')) return t.replaceFirst('Голосовое', 'Voice');
  return text;
}

String _localizedChatTitle(String title, bool ru) {
  if (ru) return title;
  final t = title.trim();
  if (t == 'Чат') return 'Chat';
  if (t == 'Аккаунт') return 'Account';
  return title;
}

String _localizedContextChunk(String chunk, bool ru) {
  if (!ru && chunk.trim() == 'Личный диалог') return 'Direct chat';
  return chunk;
}

class _ChatContextSummary extends StatelessWidget {
  const _ChatContextSummary({required this.item});

  final ChatListItem item;

  List<({String label, IconData icon})> _contextParts(bool ru) {
    final chunks = item.contextLabel
        .split('•')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    final parts = <({String label, IconData icon})>[];
    for (final chunk in chunks) {
      final lower = chunk.toLowerCase();
      if (lower.startsWith('анкета:')) {
        parts.add((
          label: chunk.replaceFirst(RegExp('Анкета:\\s*'), '').trim(),
          icon: Icons.badge_rounded,
        ));
      } else if (lower.startsWith('кастинг:')) {
        parts.add((
          label: chunk.replaceFirst(RegExp('Кастинг:\\s*'), '').trim(),
          icon: Icons.videocam_rounded,
        ));
      } else {
        parts.add((
          label: _localizedContextChunk(chunk, ru),
          icon: Icons.link_rounded,
        ));
      }
    }
    return parts;
  }

  @override
  Widget build(BuildContext context) {
    final isClient = item.participantRole == ChatParticipantRole.client;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final intent = isClient
        ? (ru
              ? 'Ваш запрос по анкете / кастингу'
              : 'Your profile / casting request')
        : (ru ? 'Пишут по вашей анкете' : 'A message about your profile');
    final parts = _contextParts(ru);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Wrap(
          spacing: 7,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _ChatRoleBadge(role: item.participantRole),
            Text(
              intent,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kTextMuted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
        if (parts.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final part in parts)
                _ChatContextChip(icon: part.icon, label: part.label),
            ],
          ),
        ],
      ],
    );
  }
}

class _ChatRoleBadge extends StatelessWidget {
  const _ChatRoleBadge({required this.role});

  final ChatParticipantRole role;

  @override
  Widget build(BuildContext context) {
    final isClient = role == ChatParticipantRole.client;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: pillDecoration(isDark: isClient, radius: 999),
      child: Text(
        role.label(ru),
        style: _chatTitleStyle(
          color: isClient ? Colors.white : kTextMuted,
          size: 9,
          spacing: 0.8,
          weight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _ChatContextChip extends StatelessWidget {
  const _ChatContextChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final clean = label.trim();
    if (clean.isEmpty) return const SizedBox.shrink();
    return Container(
      constraints: const BoxConstraints(maxWidth: 230),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: catalogSearchDecoration(radius: 999),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: kTextMuted),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              clean,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kTextMuted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatAvatarPreview extends StatelessWidget {
  const _ChatAvatarPreview({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 58,
        height: 58,
        child: url.trim().isEmpty
            ? Container(
                decoration: catalogPhotoPlaceholderDecoration(),
                child: Icon(
                  Icons.chat_bubble_rounded,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              )
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                memCacheWidth: 160,
                maxWidthDiskCache: 320,
                placeholder: (_, _) =>
                    Container(decoration: catalogPhotoPlaceholderDecoration()),
                errorWidget: (_, _, _) => Container(
                  decoration: catalogPhotoPlaceholderDecoration(),
                  child: Icon(
                    Icons.broken_image_rounded,
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
              ),
      ),
    );
  }
}

class _ChatTileIconButton extends StatelessWidget {
  const _ChatTileIconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: catalogSearchDecoration(radius: 14),
          child: Icon(icon, color: kTextDark, size: 18),
        ),
      ),
    );
  }
}

class _ChatsEmptyState extends StatelessWidget {
  const _ChatsEmptyState({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
        decoration: catalogCardDecoration(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: _chatTitleStyle(color: kTextMuted, size: 18, spacing: 2.4),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kTextMuted,
                fontSize: 15,
                height: 1.32,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatChatTime(DateTime value) {
  final local = value.toLocal();
  final now = DateTime.now();
  final sameDay =
      local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  if (sameDay) {
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
  return '${local.day.toString().padLeft(2, '0')}.${local.month.toString().padLeft(2, '0')}';
}
