import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth_providers.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../feed/feed_service.dart'
    show feedControllerProvider, postCommentsProvider;
import '../feed/post_comments.dart' show showReportReasonsDialog;
import '../safety/block_user_dialog.dart';
import '../safety/safety_service.dart';

/// «⋯» on a public account page: report the account, block / unblock.
/// Shown only to signed-in visitors looking at someone else's account.
class AccountActionsMenu extends ConsumerWidget {
  const AccountActionsMenu({
    super.key,
    required this.userId,
    required this.displayName,
  });

  final String userId;
  final String displayName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserIdProvider);
    if (me == null || me == userId) return const SizedBox.shrink();
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final blocked = ref
        .watch(blockedByMeProvider(userId))
        .maybeWhen(data: (v) => v, orElse: () => false);

    void toast(String text) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }

    Future<void> report() async {
      final sent = await showReportReasonsDialog(
        context,
        title: ru ? 'Пожаловаться на аккаунт' : 'Report account',
        onSubmit: (r, reason, note) async {
          final safety = r.read(safetyServiceProvider);
          // The report is about the account itself, with or without
          // profiles. A server that does not know this kind yet gets it the
          // old way, as a report on the account's latest profile.
          final filed = await safety.reportAccount(
            userId: userId,
            reason: reason,
            comment: note,
          );
          if (filed == true) return;
          if (filed == null) {
            final profileId = await safety.firstProfileIdOf(userId);
            if (profileId != null &&
                await safety.reportProfile(
                  profileId: profileId,
                  reason: reason,
                  comment: note,
                )) {
              return;
            }
          }
          throw StateError('report failed');
        },
      );
      if (sent && context.mounted) {
        toast(ru ? 'Жалоба отправлена' : 'Report sent');
      }
    }

    Future<void> toggleBlock() async {
      final safety = ref.read(safetyServiceProvider);
      if (blocked) {
        await safety.unblockUser(userId);
        ref.invalidate(blockedByMeProvider(userId));
        ref.invalidate(feedControllerProvider);
        ref.invalidate(postCommentsProvider);
        if (context.mounted) toast(ru ? 'Разблокировано' : 'Unblocked');
        return;
      }
      await blockUserWithConfirm(
        context,
        ref,
        userId: userId,
        displayName: displayName,
      );
    }

    return PopupMenuButton<String>(
      tooltip: ru ? 'Ещё' : 'More',
      icon: const Icon(Icons.more_horiz_rounded, color: Colors.white),
      color: context.studio.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tokens.radiusMd),
        side: BorderSide(color: context.studio.line),
      ),
      onSelected: (v) {
        switch (v) {
          case 'report':
            report();
          case 'block':
            toggleBlock();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'report',
          child: Text(
            ru ? 'Пожаловаться' : 'Report',
            style: AppText.body.copyWith(color: context.studio.ink),
          ),
        ),
        PopupMenuItem(
          value: 'block',
          child: Text(
            blocked
                ? (ru ? 'Разблокировать' : 'Unblock')
                : (ru ? 'Заблокировать' : 'Block'),
            style: AppText.body.copyWith(
              color: blocked ? context.studio.ink : context.studio.accent,
            ),
          ),
        ),
      ],
    );
  }
}
