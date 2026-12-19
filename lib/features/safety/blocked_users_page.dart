import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../feed/feed_service.dart'
    show feedControllerProvider, postCommentsProvider;
import 'safety_service.dart';

/// My account → Blocked users: the list with «Unblock» on every row.
class BlockedUsersPage extends ConsumerWidget {
  const BlockedUsersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final list = ref.watch(blockedUsersProvider);

    Future<void> unblock(BlockedAccount a) async {
      await ref.read(safetyServiceProvider).unblockUser(a.userId);
      ref.invalidate(blockedUsersProvider);
      ref.invalidate(blockedByMeProvider(a.userId));
      ref.invalidate(feedControllerProvider);
      ref.invalidate(postCommentsProvider);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(ru ? 'Разблокировано' : 'Unblocked')),
        );
    }

    return SettingsPageV2(
      title: ru ? 'Блокировки' : 'Blocked users',
      subtitle: ru
          ? 'Публикации и сообщения заблокированных пользователей скрыты.'
          : 'Their posts and messages are hidden from you. You can unblock at any time.',
      backLabel: ru ? 'Аккаунт' : 'Account',
      onBack: () => context.go(Routes.me),
      children: [
        list.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => SettingsLoadError(
            text: ru
                ? 'Не удалось загрузить список'
                : 'Could not load the list',
            onRetry: () => ref.invalidate(blockedUsersProvider),
          ),
          data: (items) => items.isEmpty
              ? SettingsCard(
                  child: SettingsNote(
                    text: ru
                        ? 'Список пуст. Заблокировать можно из меню «⋯» поста или на странице аккаунта.'
                        : 'Nobody. You can block from a post\'s «⋯» menu or on an account page.',
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: SettingsCard(
                          child: SettingsListRow(
                            leading: _Avatar(url: items[i].avatarUrl),
                            title: items[i].name.isEmpty
                                ? (items[i].accountTag.isEmpty
                                      ? (ru ? 'Аккаунт' : 'Account')
                                      : '@${items[i].accountTag}')
                                : items[i].name,
                            subtitle:
                                items[i].accountTag.isEmpty ||
                                    items[i].name.isEmpty
                                ? ''
                                : '@${items[i].accountTag}',
                            onTap: () => context.push(
                              Routes.accountLocation(
                                tag: items[i].accountTag,
                                userId: items[i].userId,
                              ),
                            ),
                            trailing: OutlinedButton(
                              onPressed: () => unblock(items[i]),
                              child: Text(ru ? 'Разблокировать' : 'Unblock'),
                            ),
                            last: true,
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(Tokens.radiusSm),
      child: SizedBox(
        width: 36,
        height: 36,
        child: url.trim().isEmpty
            ? ColoredBox(
                color: context.studio.veil,
                child: Icon(
                  Icons.person_outline_rounded,
                  size: 20,
                  color: context.studio.muted,
                ),
              )
            : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover),
      ),
    );
  }
}
