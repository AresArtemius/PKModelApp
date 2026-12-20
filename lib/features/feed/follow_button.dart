import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth_providers.dart';
import '../../core/router.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../profile/audience_frame.dart';
import 'follow_service.dart';

/// Step 42: «Подписаться / Вы подписаны» for an account, with the follower
/// count next to it. Hidden for one's own account and when the id is empty.
class FollowButton extends ConsumerStatefulWidget {
  const FollowButton({
    super.key,
    required this.userId,
    this.showCount = true,
    this.compact = false,
    this.onCover = false,
    this.listName,
  });

  final String userId;
  final bool showCount;

  /// Smaller control for lists and tight headers.
  final bool compact;

  /// Secondary action beneath the public account cover.
  final bool onCover;

  /// Icon-only action in the audience list with an explicit unfollow step.
  final String? listName;

  @override
  ConsumerState<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<FollowButton> {
  bool? _optimistic;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final me = ref.watch(currentUserIdProvider) ?? '';
    final id = widget.userId.trim();
    if (id.isEmpty || id == me) return const SizedBox.shrink();

    final countsAsync = ref.watch(followCountsProvider(id));
    final counts = countsAsync.valueOrNull ?? FollowCounts.empty;
    // Keep the optimistic state until fresh data agrees with it.
    if (_optimistic != null &&
        !_busy &&
        countsAsync.hasValue &&
        !countsAsync.isRefreshing &&
        counts.iFollow == _optimistic) {
      _optimistic = null;
    }
    final following = _optimistic ?? counts.iFollow;
    final followers =
        counts.followers +
        (_optimistic == null || _optimistic == counts.iFollow
            ? 0
            : (_optimistic! ? 1 : -1));

    Future<void> toggle() async {
      if (me.isEmpty) {
        // Come back to this account after signing in. Nothing is followed
        // on the person's behalf: they press the button again themselves.
        this.context.go(
          Routes.authRequiredReturning(
            GoRouterState.of(this.context).uri.toString(),
          ),
        );
        return;
      }
      if (_busy) return;
      if (following && widget.listName != null) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AudienceDialog(
            title: widget.listName!,
            action: ru ? 'Отписаться' : 'Unfollow',
            child: Text(
              ru ? 'Вы подписаны на этот аккаунт.' : 'You follow this account.',
            ),
          ),
        );
        if (!mounted ||
            ok != true ||
            _busy ||
            ref.read(currentUserIdProvider) != me ||
            widget.userId.trim() != id) {
          return;
        }
      }
      setState(() {
        _busy = true;
        _optimistic = !following;
      });
      final ok = await ref
          .read(followActionsProvider)
          .toggle(id, currentlyFollowing: following);
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (!ok) _optimistic = null;
      });
      if (!ok && mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              following
                  ? (ru ? 'Не удалось отписаться' : 'Could not unfollow')
                  : (ru
                        ? 'Не удалось подписаться. Возможно, один из вас заблокировал другого.'
                        : 'Could not follow. One of you may have blocked the other.'),
            ),
          ),
        );
      }
    }

    final label = following
        ? (ru ? 'Вы подписаны' : 'Following')
        : (ru ? 'Подписаться' : 'Follow');
    if (widget.listName != null) {
      final c = context.studio;
      if (!countsAsync.hasValue) {
        final failed = countsAsync.hasError;
        return IconButton(
          tooltip: failed
              ? (ru ? 'Проверить подписку ещё раз' : 'Retry follow status')
              : (ru ? 'Проверяем подписку' : 'Checking follow status'),
          onPressed: failed
              ? () => ref.invalidate(followCountsProvider(id))
              : null,
          icon: Icon(
            failed ? Icons.refresh_rounded : Icons.more_horiz,
            color: c.muted,
          ),
        );
      }
      final action = following ? (ru ? 'Отписаться' : 'Unfollow') : label;
      return IconButton(
        tooltip: '$action · ${widget.listName}',
        onPressed: _busy ? null : toggle,
        icon: DecoratedBox(
          decoration: ShapeDecoration(
            color: following ? c.veil : c.accent,
            shape: const StadiumBorder(),
          ),
          child: SizedBox(
            width: 46,
            height: 34,
            child: Icon(
              following
                  ? Icons.how_to_reg_outlined
                  : Icons.person_add_alt_outlined,
              color: following ? c.ink : c.paper,
              size: 20,
            ),
          ),
        ),
        padding: EdgeInsets.zero,
      );
    }
    if (widget.onCover) {
      final c = context.studio;
      return FilledButton(
        onPressed: toggle,
        style: FilledButton.styleFrom(
          foregroundColor: following ? c.accent : c.ink,
          backgroundColor: c.veil,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Text(label, textAlign: TextAlign.center),
      );
    }
    final height = widget.compact ? 36.0 : Tokens.controlHeight;
    final padding = EdgeInsets.symmetric(horizontal: widget.compact ? 14 : 20);
    final icon = Icon(
      following ? Icons.check_rounded : Icons.person_add_alt_1_outlined,
      size: 18,
    );
    final button = following
        ? OutlinedButton.icon(
            onPressed: toggle,
            style: OutlinedButton.styleFrom(
              minimumSize: Size(0, height),
              padding: padding,
            ),
            icon: icon,
            label: Text(label),
          )
        : FilledButton.icon(
            onPressed: toggle,
            style: FilledButton.styleFrom(
              minimumSize: Size(0, height),
              padding: padding,
            ),
            icon: icon,
            label: Text(label),
          );

    if (!widget.showCount) return button;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        const SizedBox(width: 10),
        Text(
          _followersLabel(followers.clamp(0, 1 << 30), ru),
          style: AppText.caption.copyWith(fontSize: 13),
        ),
      ],
    );
  }

  static String _followersLabel(int n, bool ru) {
    if (!ru) return '$n ${n == 1 ? 'follower' : 'followers'}';
    final m10 = n % 10;
    final m100 = n % 100;
    final word = m10 == 1 && m100 != 11
        ? 'подписчик'
        : m10 >= 2 && m10 <= 4 && (m100 < 10 || m100 >= 20)
        ? 'подписчика'
        : 'подписчиков';
    return '$n $word';
  }
}
