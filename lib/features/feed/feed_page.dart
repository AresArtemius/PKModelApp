import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/analytics_goals.dart';
import '../../core/auth_providers.dart';
import '../../core/roles_provider.dart';
import '../../core/public_links.dart';
import '../../core/router.dart';
import '../../core/storage_image_variant.dart';
import '../../ui/brand/appearance_button.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../castings/casting_dates.dart';
import '../castings/casting_model.dart';
import '../castings/castings_provider.dart';
import '../catalog/agent_workspace.dart';
import '../safety/block_user_dialog.dart';
import 'edit_text_dialog.dart';
import 'feed_album.dart';
import 'feed_models.dart';
import 'feed_service.dart';
import 'feed_sidebar.dart';
import 'post_comments.dart';
import 'post_composer.dart';
import 'repost_dialog.dart';

/// Studio feed and saved posts.
class FeedPage extends ConsumerStatefulWidget {
  const FeedPage({super.key, this.scope = 'home'});

  final String scope;

  @override
  ConsumerState<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends ConsumerState<FeedPage> {
  static const double _columnWidth = 600;
  static const double _asideWidth = 320;
  static const double _twoColumnBreakpoint = 1100;

  final _scroll = ScrollController();

  /// Step 49: `home` | `saved`, switched by the tabs above the column.
  late String _scope = widget.scope;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    reachGoal(Goals.feedVisit);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.pixels >= pos.maxScrollExtent - 800) {
      ref.read(feedControllerProvider(_scope).notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final feed = ref.watch(feedControllerProvider(_scope));
    final controller = ref.read(feedControllerProvider(_scope).notifier);
    final width = MediaQuery.sizeOf(context).width;
    final twoColumns = width >= _twoColumnBreakpoint;
    final showTabs = ref.watch(isAuthenticatedProvider);
    final offset = showTabs ? 1 : 0;

    final column = RefreshIndicator(
      onRefresh: controller.refresh,
      color: context.studio.accent,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(
          top: twoColumns ? Tokens.s24 : Tokens.s8,
          bottom: Tokens.s48,
        ),
        itemCount: _itemCount(feed) + offset,
        itemBuilder: (context, rawIndex) {
          if (showTabs && rawIndex == 0) {
            return _FeedHeader(
              desktop: width >= 900,
              scope: _scope,
              ru: ru,
              onChanged: (v) => setState(() => _scope = v),
            );
          }
          final index = rawIndex - offset;
          if (feed.loading) return const _PostSkeleton();
          if (feed.error != null && feed.posts.isEmpty) {
            return _FeedMessage(
              icon: Icons.cloud_off_rounded,
              title: ru
                  ? 'Не удалось загрузить ленту'
                  : 'Could not load the feed',
              action: TextButton(
                onPressed: controller.refresh,
                child: Text(ru ? 'Повторить' : 'Retry'),
              ),
            );
          }
          if (feed.posts.isEmpty) {
            return _scope == 'saved'
                ? _FeedMessage(
                    icon: Icons.bookmark_border_rounded,
                    title: ru ? 'Сохранённых постов нет' : 'Nothing saved yet',
                    subtitle: ru
                        ? 'Нажмите закладку под постом — он появится здесь.'
                        : 'Tap the bookmark under a post to keep it here.',
                  )
                : _EmptyFeed(ru: ru);
          }
          if (index < feed.posts.length) {
            return FeedPostCard(
              key: ValueKey(feed.posts[index].id),
              post: feed.posts[index],
              last: index == feed.posts.length - 1 && !feed.hasMore,
            );
          }
          // Tail: spinner while the next page loads, or a quiet end mark.
          if (feed.loadingMore) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: Tokens.s24),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          if (feed.error != null) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: Tokens.s16),
              child: Center(
                child: TextButton(
                  onPressed: controller.loadMore,
                  child: Text(
                    ru ? 'Ошибка загрузки — повторить' : 'Load failed — retry',
                  ),
                ),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: Tokens.s24),
            child: Center(
              child: Text(
                ru ? 'Это всё' : 'That is all',
                style: AppText.caption.copyWith(color: context.studio.muted),
              ),
            ),
          );
        },
      ),
    );

    if (!twoColumns) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _columnWidth),
          child: column,
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: _columnWidth + Tokens.s48 + _asideWidth,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: _columnWidth, child: column),
            const SizedBox(width: Tokens.s48),
            SizedBox(
              width: _asideWidth,
              child: ListView(
                padding: const EdgeInsets.only(
                  top: Tokens.s24,
                  bottom: Tokens.s48,
                ),
                children: const [
                  // Step 49: recommendations first, open castings below.
                  WhoToFollowAside(),
                  SizedBox(height: Tokens.s32),
                  _OpenCastingsAside(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _itemCount(FeedState feed) {
    if (feed.loading) return 4;
    if (feed.posts.isEmpty) return 1;
    return feed.posts.length + 1;
  }
}

class _FeedHeader extends StatelessWidget {
  const _FeedHeader({
    required this.scope,
    required this.ru,
    required this.onChanged,
    required this.desktop,
  });
  final String scope;
  final bool ru, desktop;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final compact =
        MediaQuery.sizeOf(context).width < 400 &&
        MediaQuery.textScalerOf(context).scale(14) > 16;
    Widget tab(String value, String label) {
      final active = scope == value;
      return Semantics(
        selected: active,
        button: true,
        child: InkWell(
          onTap: active ? null : () => onChanged(value),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: active ? c.accent : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Text(
              label,
              style: AppText.smallStrong.copyWith(
                color: active ? c.accent : c.muted,
              ),
              softWrap: true,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Text(
                      ru ? 'Лента' : 'Feed',
                      maxLines: 1,
                      style: AppText.h1.copyWith(
                        color: c.ink,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1.15,
                      ),
                    ),
                  ),
                ),
              ),
              if (!desktop) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: compact ? 30 : 129,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'PK',
                            style: TextStyle(
                              color: c.accent,
                              letterSpacing: -1.6,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (!compact) const TextSpan(text: '  MANAGEMENT'),
                        ],
                      ),
                      textScaler: TextScaler.noScaling,
                      style: AppText.label.copyWith(
                        color: c.ink,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.45,
                      ),
                    ),
                  ),
                ),
                const AppearanceButton(),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 18,
                  children: [
                    tab(
                      'home',
                      compact
                          ? (ru ? 'Все' : 'All')
                          : (ru ? 'Все публикации' : 'All posts'),
                    ),
                    tab('saved', ru ? 'Сохранённое' : 'Saved'),
                  ],
                ),
              ),
              IconButton(
                tooltip: ru ? 'Новая публикация' : 'New post',
                onPressed: () => showPostComposer(context),
                icon: CircleAvatar(
                  radius: 17,
                  backgroundColor: c.accent,
                  child: Icon(Icons.add_rounded, size: 22, color: c.paper),
                ),
              ),
            ],
          ),
          Divider(color: c.line, height: 1),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Post card
// ---------------------------------------------------------------------------

/// One post of the feed; also used on the author's public page (step 56).
class FeedPostCard extends StatefulWidget {
  const FeedPostCard({
    super.key,
    required this.post,
    required this.last,
    this.openComments = false,
    this.onAccount = false,
  });

  final FeedPost post;
  final bool last;
  final bool onAccount;

  /// Post page: comments are open from the start.
  final bool openComments;

  @override
  State<FeedPostCard> createState() => _PostCardState();
}

class _PostCardState extends State<FeedPostCard> {
  late bool _commentsOpen = widget.openComments;

  FeedPost get post => widget.post;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final last = widget.last;
    final album =
        post.media.isNotEmpty &&
        (post.kind == FeedPostKind.media || post.kind == FeedPostKind.text);
    final caption = Text(
      post.body.trim(),
      style: AppText.body.copyWith(
        color: context.studio.ink,
        fontSize: 15,
        height: 1.45,
      ),
    );
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: widget.onAccount ? 0 : Tokens.s16,
        vertical: Tokens.s12,
      ),
      decoration: BoxDecoration(
        border: Border(
          bottom: last
              ? BorderSide.none
              : BorderSide(color: context.studio.line),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PostHeader(post: post, ru: ru),
          if (album) ...[
            const SizedBox(height: 10),
            FeedAlbum(media: post.media, author: post.displayAuthor(ru)),
          ] else ...[
            if (post.body.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              caption,
            ],
            ..._kindContent(context, ru),
          ],
          const SizedBox(height: 4),
          _PostFooter(
            post: post,
            ru: ru,
            commentsOpen: _commentsOpen,
            onToggleComments: () =>
                setState(() => _commentsOpen = !_commentsOpen),
          ),
          if (album && post.body.trim().isNotEmpty) ...[
            caption,
            const SizedBox(height: 4),
          ],
          if (album && post.profileId != null)
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: context.studio.accent,
                padding: const EdgeInsets.symmetric(horizontal: 2),
              ),
              onPressed: () => _openProfile(context),
              icon: const Icon(Icons.person_outline_rounded, size: 19),
              label: Text(ru ? 'Открыть анкету' : 'View profile'),
            ),
          if (_commentsOpen) PostCommentsSection(post: post),
        ],
      ),
    );
  }

  List<Widget> _kindContent(BuildContext context, bool ru) {
    switch (post.kind) {
      case FeedPostKind.media:
      case FeedPostKind.text:
        return const [];
      case FeedPostKind.casting:
        return [
          const SizedBox(height: Tokens.s12),
          _CastingBlock(post: post, ru: ru),
        ];
      case FeedPostKind.booked:
        return [
          const SizedBox(height: Tokens.s12),
          _BookedBlock(
            post: post,
            ru: ru,
            onOpenProfile: () => _openProfile(context),
          ),
        ];
      case FeedPostKind.repost:
        // A repost points at a post, a profile or a casting.
        if (post.repostOf != null) {
          if (post.repostBody.trim().isEmpty && post.repostAuthorName.isEmpty) {
            return const [];
          }
          return [
            const SizedBox(height: Tokens.s12),
            _QuoteBlock(author: post.repostAuthorName, body: post.repostBody),
          ];
        }
        if (post.castingId != null) {
          return [
            const SizedBox(height: Tokens.s12),
            _CastingBlock(post: post, ru: ru),
          ];
        }
        if (post.profileId != null) {
          return [
            const SizedBox(height: Tokens.s12),
            _ProfileBlock(
              post: post,
              ru: ru,
              onOpen: () => _openProfile(context),
            ),
          ];
        }
        return const [];
    }
  }

  void _openProfile(BuildContext context) {
    final id = post.profileId;
    if (id == null) return;
    context.push('${Routes.modelPrefix}$id');
  }
}

class _PostHeader extends StatelessWidget {
  const _PostHeader({required this.post, required this.ru});

  final FeedPost post;
  final bool ru;

  @override
  Widget build(BuildContext context) {
    final canOpen = post.authorTag.isNotEmpty || post.authorId.isNotEmpty;
    final meta = <String>[
      if (post.authorTag.isNotEmpty) '@${post.authorTag}',
      feedRelativeTime(post.createdAt, ru),
      if (post.auto) (ru ? 'авто' : 'auto'),
    ].join(' · ');

    return InkWell(
      onTap: canOpen
          ? () => context.push(
              Routes.accountLocation(
                tag: post.authorTag,
                userId: post.authorId,
              ),
            )
          : null,
      borderRadius: BorderRadius.circular(Tokens.radiusSm),
      child: Row(
        children: [
          _Avatar(url: post.authorAvatarUrl, size: 40),
          const SizedBox(width: Tokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  post.displayAuthor(ru),
                  style: AppText.bodyStrong.copyWith(color: context.studio.ink),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  meta,
                  style: AppText.small.copyWith(color: context.studio.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          _KindLabel(kind: post.kind, ru: ru),
          const SizedBox(width: Tokens.s4),
          _PostMenu(post: post, ru: ru),
        ],
      ),
    );
  }
}

/// «⋯»: report, or delete when the post is mine (admins can delete any).
class _PostMenu extends ConsumerWidget {
  const _PostMenu({required this.post, required this.ru});

  final FeedPost post;
  final bool ru;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserIdProvider);
    final isAdmin = ref
        .watch(isAdminProvider)
        .maybeWhen(data: (v) => v, orElse: () => false);
    if (me == null) return const SizedBox.shrink();
    final mine = post.authorId == me;

    void toast(String text) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }

    return PopupMenuButton<String>(
      tooltip: ru ? 'Ещё' : 'More',
      icon: Icon(
        Icons.more_horiz_rounded,
        size: 20,
        color: context.studio.muted,
      ),
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tokens.radiusMd),
      ),
      color: context.studio.paper,
      surfaceTintColor: Colors.transparent,
      onSelected: (value) async {
        switch (value) {
          case 'report':
            final sent = await showReportPostDialog(context, post);
            if (sent && context.mounted) {
              toast(
                ru
                    ? 'Жалоба отправлена. Модераторы рассмотрят её в течение 24 часов.'
                    : 'Report sent. Our moderators will review it within 24 hours.',
              );
            }
          case 'block':
            await blockUserWithConfirm(
              context,
              ref,
              userId: post.authorId,
              displayName: post.authorName,
            );
          case 'edit':
            final text = await showEditTextDialog(
              context,
              title: ru ? 'Редактировать пост' : 'Edit post',
              initial: post.body,
              maxLength: 4000,
            );
            if (text == null || !context.mounted) return;
            try {
              await ref.read(feedActionsProvider).editPost(post.id, text);
            } catch (e) {
              if (context.mounted) {
                toast(
                  e is PostgrestException && e.message == 'reviewed_post_locked'
                      ? (ru
                            ? 'Подтверждённую публикацию можно только удалить.'
                            : 'Confirmed posts can only be deleted.')
                      : (ru ? 'Не получилось' : 'Failed'),
                );
              }
            }
          case 'delete':
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(ru ? 'Удалить пост?' : 'Delete post?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(ru ? 'Отмена' : 'Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text(ru ? 'Удалить' : 'Delete'),
                  ),
                ],
              ),
            );
            if (ok != true) return;
            try {
              await ref.read(feedActionsProvider).deletePost(post.id);
              if (context.mounted) toast(ru ? 'Пост удалён' : 'Post deleted');
            } catch (_) {
              if (context.mounted) toast(ru ? 'Не получилось' : 'Failed');
            }
        }
      },
      itemBuilder: (_) => [
        if (mine &&
            post.kind != FeedPostKind.casting &&
            post.kind != FeedPostKind.booked)
          PopupMenuItem(
            value: 'edit',
            child: Text(
              ru ? 'Редактировать' : 'Edit',
              style: AppText.body.copyWith(color: context.studio.ink),
            ),
          ),
        if (!mine)
          PopupMenuItem(
            value: 'report',
            child: Text(
              ru ? 'Пожаловаться' : 'Report',
              style: AppText.body.copyWith(color: context.studio.ink),
            ),
          ),
        if (!mine)
          PopupMenuItem(
            value: 'block',
            child: Text(
              ru ? 'Заблокировать автора' : 'Block author',
              style: AppText.body.copyWith(color: context.studio.accent),
            ),
          ),
        if (mine || isAdmin)
          PopupMenuItem(
            value: 'delete',
            child: Text(
              ru ? 'Удалить' : 'Delete',
              style: AppText.body.copyWith(color: context.studio.accent),
            ),
          ),
      ],
    );
  }
}

/// Small text marker on the right of the header: what kind of event this is.
class _KindLabel extends StatelessWidget {
  const _KindLabel({required this.kind, required this.ru});

  final FeedPostKind kind;
  final bool ru;

  @override
  Widget build(BuildContext context) {
    final (IconData, String)? spec = switch (kind) {
      // Media posts carry no marker — the photos speak for themselves.
      FeedPostKind.media => null,
      FeedPostKind.casting => null, // Labelled inside the linked card.
      FeedPostKind.booked => (
        Icons.check_circle_outline_rounded,
        ru ? 'Утверждение' : 'Booked',
      ),
      FeedPostKind.repost => (
        Icons.repeat_rounded,
        ru ? 'Поделился' : 'Shared',
      ),
      FeedPostKind.text => null,
    };
    if (spec == null) return const SizedBox.shrink();
    if (MediaQuery.sizeOf(context).width < 380 ||
        MediaQuery.textScalerOf(context).scale(12) > 16) {
      return Tooltip(
        message: spec.$2,
        child: Icon(spec.$1, size: 18, color: context.studio.muted),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(spec.$1, size: 16, color: context.studio.muted),
        const SizedBox(width: 6),
        Text(
          spec.$2,
          style: AppText.caption.copyWith(color: context.studio.muted),
        ),
      ],
    );
  }
}

class _PostFooter extends ConsumerWidget {
  const _PostFooter({
    required this.post,
    required this.ru,
    required this.commentsOpen,
    required this.onToggleComments,
  });

  final FeedPost post;
  final bool ru;
  final bool commentsOpen;
  final VoidCallback onToggleComments;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(isAuthenticatedProvider);
    final actions = ref.read(feedActionsProvider);

    void requireSignIn() => context.go(
      Routes.authRequiredReturning(GoRouterState.of(context).uri.toString()),
    );

    Future<void> onLike() async {
      if (!signedIn) {
        requireSignIn();
        return;
      }
      final ok = await actions.toggleLike(post);
      if (!ok && context.mounted) {
        _toast(context, ru ? 'Не получилось' : 'Failed');
      }
    }

    Future<void> onSave() async {
      if (!signedIn) {
        requireSignIn();
        return;
      }
      final ok = await actions.toggleSave(post);
      if (!context.mounted) return;
      if (!ok) {
        _toast(context, ru ? 'Не получилось' : 'Failed');
        return;
      }
      if (!post.saved) {
        // Step 49: for an agent, saving a post about a profile also files
        // the profile into one of their folders.
        final profileId = post.profileId;
        final isAgent = ref
            .read(canCreateSelectionsProvider)
            .maybeWhen(data: (v) => v, orElse: () => false);
        if (profileId != null && isAgent) {
          await showAgentFolderPicker(context, profileId: profileId);
          return;
        }
        _toast(context, ru ? 'Сохранено' : 'Saved');
      }
    }

    Future<void> onRepost() async {
      if (!signedIn) {
        requireSignIn();
        return;
      }
      // Reposting a repost shares the original.
      final target = post.kind == FeedPostKind.repost && post.repostOf != null
          ? post.repostOf!
          : post.id;
      final title = post.body.trim().isNotEmpty
          ? post.body.trim()
          : post.castingTitle.isNotEmpty
          ? post.castingTitle
          : post.profileName.isNotEmpty
          ? post.profileName
          : post.displayAuthor(ru);
      final done = await showRepostDialog(
        context,
        title: title,
        repostOf: target,
      );
      if (done && context.mounted) showRepostDone(context);
    }

    Future<void> onShare() async {
      final link = _shareLink(post);
      if (link == null) return;
      await Clipboard.setData(ClipboardData(text: link));
      if (context.mounted) {
        _toast(context, ru ? 'Ссылка скопирована' : 'Link copied');
      }
    }

    final reactions = <Widget>[
      _FooterAction(
        icon: post.liked
            ? Icons.favorite_rounded
            : Icons.favorite_border_rounded,
        value: post.likeCount,
        active: post.liked,
        activeColor: context.studio.accent,
        tooltip: ru ? 'Нравится' : 'Like',
        onTap: onLike,
      ),
      _FooterAction(
        icon: commentsOpen
            ? Icons.mode_comment_rounded
            : Icons.mode_comment_outlined,
        value: post.commentCount,
        active: commentsOpen,
        activeColor: context.studio.ink,
        tooltip: ru ? 'Комментарии' : 'Comments',
        onTap: onToggleComments,
      ),
      if (post.visibility == 'public' &&
          (post.repostOf == null ||
              post.repostBody.trim().isNotEmpty ||
              post.repostAuthorName.isNotEmpty)) ...[
        _FooterAction(
          icon: Icons.repeat_rounded,
          value: post.repostCount,
          active: false,
          tooltip: ru ? 'Поделиться в ленту' : 'Repost',
          onTap: onRepost,
        ),
      ],
    ];
    final tools = <Widget>[
      if (_shareLink(post) != null)
        _FooterAction(
          icon: Icons.link_rounded,
          value: 0,
          active: false,
          tooltip: ru ? 'Скопировать ссылку' : 'Copy link',
          onTap: onShare,
        ),
      _FooterAction(
        icon: post.saved
            ? Icons.bookmark_rounded
            : Icons.bookmark_border_rounded,
        value: 0,
        active: post.saved,
        activeColor: context.studio.accent,
        tooltip: ru ? 'Сохранить' : 'Save',
        onTap: onSave,
      ),
    ];
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(spacing: 6, children: reactions),
          Wrap(children: tools),
        ],
      ),
    );
  }

  /// The post's own page (/post/:id); from there the author's account.
  static String? _shareLink(FeedPost post) {
    if (post.id.isEmpty) return null;
    return publicPostLink(post.id);
  }

  static void _toast(BuildContext context, String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
      );
  }
}

class _FooterAction extends StatelessWidget {
  const _FooterAction({
    required this.icon,
    required this.value,
    required this.active,
    required this.tooltip,
    required this.onTap,
    this.activeColor = Tokens.accent,
  });

  final IconData icon;
  final int value;
  final bool active;
  final String tooltip;
  final VoidCallback? onTap;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final color = active ? activeColor : context.studio.muted;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Tokens.radiusSm),
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 21, color: color),
              if (value > 0) ...[
                const SizedBox(width: 6),
                Text(
                  '$value',
                  style: AppText.small.copyWith(
                    color: color,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Kind-specific blocks
// ---------------------------------------------------------------------------

String _castingMeta(
  BuildContext context,
  CastingModel? casting, {
  String city = '',
}) => [
  if (city.trim().isNotEmpty) city.trim(),
  if (casting != null && casting.datesText.trim().isNotEmpty)
    formatCastingDates(context, casting.datesText.trim()),
  if (casting != null && casting.fee.trim().isNotEmpty)
    casting.fee.trim().replaceAllMapped(
      RegExp(r'(\d) (?=\d|₽|€|\$)'),
      (m) => '${m[1]}\u00a0',
    ),
].join(' · ');

class _CastingBlock extends ConsumerWidget {
  const _CastingBlock({required this.post, required this.ru});

  final FeedPost post;
  final bool ru;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = post.castingId;
    // Share the navigation/sidebar list. Never fetch a missing casting
    // individually or infer its stage from the original publication.
    final casting = id != null && ref.watch(isAuthenticatedProvider)
        ? ref.watch(
            castingsProvider.select(
              (state) => state.asData?.value
                  .where((item) => item.id == id)
                  .firstOrNull,
            ),
          )
        : null;
    final meta = _castingMeta(context, casting, city: post.city);
    final title = post.castingTitle.isNotEmpty
        ? post.castingTitle
        : (ru ? 'Кастинг' : 'Casting');
    return _Framed(
      onTap: id == null
          ? null
          : () {
              reachGoal(Goals.feedCastingOpen, {'casting_id': id});
              context.go('${Routes.castings}?casting=$id&from=feed');
            },
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: context.studio.highlight,
              borderRadius: BorderRadius.circular(Tokens.radiusSm),
            ),
            child: Icon(
              Icons.movie_creation_outlined,
              color: context.studio.accent,
            ),
          ),
          const SizedBox(width: Tokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (post.castingTitle.isNotEmpty)
                  Text(
                    ru ? 'КАСТИНГ' : 'CASTING',
                    style: AppText.label.copyWith(
                      color: context.studio.accent,
                      letterSpacing: 1,
                    ),
                  ),
                Text(
                  title,
                  style: AppText.bodyStrong.copyWith(color: context.studio.ink),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: AppText.small.copyWith(
                      color: context.studio.muted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (id != null)
            Icon(Icons.chevron_right_rounded, color: context.studio.muted),
        ],
      ),
    );
  }
}

class _BookedBlock extends StatelessWidget {
  const _BookedBlock({
    required this.post,
    required this.ru,
    required this.onOpenProfile,
  });

  final FeedPost post;
  final bool ru;
  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final name = post.profileName.isNotEmpty
        ? post.profileName
        : (ru ? 'Анкета' : 'Profile');
    final casting = post.castingTitle.isNotEmpty
        ? '«${post.castingTitle}»'
        : (ru ? 'кастинг' : 'the casting');
    return _Framed(
      onTap: post.profileId == null ? null : onOpenProfile,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Tokens.radiusSm),
            child: SizedBox(
              width: 56,
              height: 70,
              child: post.profilePhotoUrl.isEmpty
                  ? ColoredBox(
                      color: context.studio.veil,
                      child: Icon(
                        Icons.person_outline_rounded,
                        color: context.studio.muted,
                      ),
                    )
                  : CachedNetworkImage(
                      imageUrl: storageImageVariant(
                        post.profilePhotoUrl,
                        width: 160,
                      ),
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => CachedNetworkImage(
                        imageUrl: post.profilePhotoUrl,
                        fit: BoxFit.cover,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: Tokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: AppText.bodyStrong.copyWith(color: context.studio.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  ru ? 'утверждена на $casting' : 'booked for $casting',
                  style: AppText.small.copyWith(color: context.studio.muted),
                ),
              ],
            ),
          ),
          Icon(Icons.check_circle_rounded, color: context.studio.success),
        ],
      ),
    );
  }
}

/// A profile from the catalogue shared to the feed.
class _ProfileBlock extends StatelessWidget {
  const _ProfileBlock({
    required this.post,
    required this.ru,
    required this.onOpen,
  });

  final FeedPost post;
  final bool ru;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final name = post.profileName.isNotEmpty
        ? post.profileName
        : (ru ? 'Анкета' : 'Profile');
    return _Framed(
      onTap: onOpen,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Tokens.radiusSm),
            child: SizedBox(
              width: 56,
              height: 70,
              child: post.profilePhotoUrl.isEmpty
                  ? ColoredBox(
                      color: context.studio.veil,
                      child: Icon(
                        Icons.person_outline_rounded,
                        color: context.studio.muted,
                      ),
                    )
                  : CachedNetworkImage(
                      imageUrl: storageImageVariant(
                        post.profilePhotoUrl,
                        width: 160,
                      ),
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => CachedNetworkImage(
                        imageUrl: post.profilePhotoUrl,
                        fit: BoxFit.cover,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: Tokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: AppText.bodyStrong.copyWith(color: context.studio.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  ru ? 'Анкета в каталоге' : 'Catalogue profile',
                  style: AppText.small.copyWith(color: context.studio.muted),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: context.studio.muted),
        ],
      ),
    );
  }
}

class _QuoteBlock extends StatelessWidget {
  const _QuoteBlock({required this.author, required this.body});

  final String author;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Tokens.s12,
        Tokens.s8,
        Tokens.s12,
        Tokens.s8,
      ),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: context.studio.line, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (author.isNotEmpty)
            Text(
              author,
              style: AppText.smallStrong.copyWith(color: context.studio.ink),
            ),
          if (body.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              body.trim(),
              style: AppText.small.copyWith(color: context.studio.muted),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

/// Thin-bordered inset block (no grey plates — v2 standard).
class _Framed extends StatelessWidget {
  const _Framed({required this.child, required this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Tokens.radiusMd),
      child: Container(
        padding: const EdgeInsets.all(Tokens.s12),
        decoration: BoxDecoration(
          color: context.studio.dark
              ? context.studio.veil
              : context.studio.paper,
          border: Border.all(color: context.studio.line),
          borderRadius: BorderRadius.circular(Tokens.radiusMd),
        ),
        child: child,
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.size});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 2),
      child: SizedBox(
        width: size,
        height: size,
        child: url.isEmpty
            ? ColoredBox(
                color: context.studio.veil,
                child: Icon(
                  Icons.person_outline_rounded,
                  size: size * 0.5,
                  color: context.studio.muted,
                ),
              )
            : CachedNetworkImage(
                imageUrl: storageImageVariant(url, width: (size * 2).round()),
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) =>
                      ColoredBox(color: context.studio.veil),
                ),
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// States
// ---------------------------------------------------------------------------

class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed({required this.ru});

  final bool ru;

  @override
  Widget build(BuildContext context) {
    return _FeedMessage(
      icon: Icons.dynamic_feed_outlined,
      title: ru ? 'Лента пока пуста' : 'Your feed is empty',
      subtitle: ru
          ? 'Подпишитесь на модели, агентства и кастинг-директоров — их новые фото, кастинги и утверждения появятся здесь.'
          : 'Follow talent, agencies and casting directors — their new photos, castings and bookings will show up here.',
      action: Wrap(
        spacing: Tokens.s8,
        children: [
          FilledButton(
            onPressed: () => context.go(Routes.search),
            child: Text(ru ? 'Найти людей' : 'Find people'),
          ),
          OutlinedButton(
            onPressed: () => context.go(Routes.castings),
            child: Text(ru ? 'Кастинги' : 'Castings'),
          ),
        ],
      ),
    );
  }
}

class _FeedMessage extends StatelessWidget {
  const _FeedMessage({
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Tokens.s24,
        Tokens.s48,
        Tokens.s24,
        Tokens.s24,
      ),
      child: Column(
        children: [
          Icon(icon, size: 40, color: context.studio.muted),
          const SizedBox(height: Tokens.s16),
          Text(
            title,
            style: AppText.h2.copyWith(color: context.studio.ink),
            textAlign: TextAlign.center,
          ),
          if (subtitle != null) ...[
            const SizedBox(height: Tokens.s8),
            Text(
              subtitle!,
              style: AppText.body.copyWith(color: context.studio.muted),
              textAlign: TextAlign.center,
            ),
          ],
          if (action != null) ...[const SizedBox(height: Tokens.s20), action!],
        ],
      ),
    );
  }
}

class _PostSkeleton extends StatelessWidget {
  const _PostSkeleton();

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      child: Container(
        padding: const EdgeInsets.all(Tokens.s16),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.studio.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Row(
              children: [
                SkeletonBox(width: 40, height: 40, radius: 20),
                SizedBox(width: Tokens.s12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: 160, height: 14),
                    SizedBox(height: 6),
                    SkeletonBox(width: 100, height: 12),
                  ],
                ),
              ],
            ),
            SizedBox(height: Tokens.s12),
            SkeletonBox(height: 14, width: 420),
            SizedBox(height: 6),
            SkeletonBox(height: 14, width: 300),
            SizedBox(height: Tokens.s12),
            SkeletonBox(aspectRatio: 1.4, radius: Tokens.radiusMd),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Right column: open castings
// ---------------------------------------------------------------------------

class _OpenCastingsAside extends ConsumerWidget {
  const _OpenCastingsAside();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final castings = ref.watch(castingsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ru ? 'Открытые кастинги' : 'Open castings',
          style: AppText.h2.copyWith(color: context.studio.ink),
        ),
        const SizedBox(height: Tokens.s12),
        castings.when(
          loading: () => const Skeleton(
            child: Column(
              children: [
                SkeletonBox(height: 56),
                SizedBox(height: Tokens.s8),
                SkeletonBox(height: 56),
                SizedBox(height: Tokens.s8),
                SkeletonBox(height: 56),
              ],
            ),
          ),
          error: (_, _) => Text(
            ru ? 'Не удалось загрузить' : 'Could not load',
            style: AppText.small.copyWith(color: context.studio.muted),
          ),
          data: (items) {
            final open = items
                .where((c) => c.acceptsResponses)
                .take(5)
                .toList();
            if (open.isEmpty) {
              return Text(
                ru
                    ? 'Сейчас открытых кастингов нет'
                    : 'No open castings right now',
                style: AppText.small.copyWith(color: context.studio.muted),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < open.length; i++)
                  _AsideCastingRow(
                    casting: open[i],
                    last: i == open.length - 1,
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: Tokens.s12),
        TextButton(
          onPressed: () => context.go(Routes.castings),
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          child: Text(ru ? 'Все кастинги →' : 'All castings →'),
        ),
      ],
    );
  }
}

class _AsideCastingRow extends StatelessWidget {
  const _AsideCastingRow({required this.casting, required this.last});

  final CastingModel casting;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final meta = _castingMeta(context, casting);
    return InkWell(
      onTap: () => context.go('${Routes.castings}?casting=${casting.id}'),
      borderRadius: BorderRadius.circular(Tokens.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Tokens.s12),
        decoration: BoxDecoration(
          border: Border(
            bottom: last
                ? BorderSide.none
                : BorderSide(color: context.studio.line),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              casting.title,
              style: AppText.bodyStrong.copyWith(color: context.studio.ink),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (meta.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                meta,
                style: AppText.small.copyWith(color: context.studio.muted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// «только что», «5 мин», «3 ч», «вчера», «12 окт», «12 окт 2025».
String feedRelativeTime(DateTime at, bool ru) {
  final now = DateTime.now();
  final diff = now.difference(at);
  if (diff.inMinutes < 1) return ru ? 'только что' : 'just now';
  if (diff.inHours < 1) {
    return ru ? '${diff.inMinutes} мин' : '${diff.inMinutes}m';
  }
  if (diff.inHours < 24 && at.day == now.day) {
    return ru ? '${diff.inHours} ч' : '${diff.inHours}h';
  }
  final yesterday = now.subtract(const Duration(days: 1));
  if (at.year == yesterday.year &&
      at.month == yesterday.month &&
      at.day == yesterday.day) {
    return ru ? 'вчера' : 'yesterday';
  }
  const ruMonths = [
    'янв',
    'фев',
    'мар',
    'апр',
    'мая',
    'июн',
    'июл',
    'авг',
    'сен',
    'окт',
    'ноя',
    'дек',
  ];
  const enMonths = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final month = (ru ? ruMonths : enMonths)[at.month - 1];
  final base = ru ? '${at.day} $month' : '$month ${at.day}';
  return at.year == now.year ? base : '$base ${at.year}';
}

// ---------------------------------------------------------------------------
// Step 49: agent folder picker
// ---------------------------------------------------------------------------

/// Checklist of the agent's folders for one profile; toggling writes at once.
Future<void> showAgentFolderPicker(
  BuildContext context, {
  required String profileId,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _AgentFolderPickerDialog(profileId: profileId),
  );
}

class _AgentFolderPickerDialog extends ConsumerStatefulWidget {
  const _AgentFolderPickerDialog({required this.profileId});

  final String profileId;

  @override
  ConsumerState<_AgentFolderPickerDialog> createState() =>
      _AgentFolderPickerDialogState();
}

class _AgentFolderPickerDialogState
    extends ConsumerState<_AgentFolderPickerDialog> {
  final _newFolder = TextEditingController();
  String? _busyId;

  @override
  void dispose() {
    _newFolder.dispose();
    super.dispose();
  }

  Future<void> _toggle(AgentFolder folder) async {
    setState(() => _busyId = folder.id);
    try {
      await ref
          .read(agentWorkspaceServiceProvider)
          .setProfileInFolder(
            folderId: folder.id,
            profileId: widget.profileId,
            selected: !folder.containsProfile,
          );
      ref.invalidate(agentFoldersForProfileProvider(widget.profileId));
      ref.invalidate(agentFoldersProvider);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _create() async {
    final title = _newFolder.text.trim();
    if (title.isEmpty) return;
    setState(() => _busyId = 'new');
    try {
      await ref
          .read(agentWorkspaceServiceProvider)
          .addProfileToNamedFolder(title: title, profileId: widget.profileId);
      _newFolder.clear();
      ref.invalidate(agentFoldersForProfileProvider(widget.profileId));
      ref.invalidate(agentFoldersProvider);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final folders = ref.watch(agentFoldersForProfileProvider(widget.profileId));
    return AlertDialog(
      backgroundColor: context.studio.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tokens.radiusLg),
      ),
      title: Text(
        ru ? 'В папку' : 'Add to folder',
        style: AppText.h2.copyWith(color: context.studio.ink),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            folders.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(Tokens.s16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (_, _) => Text(
                ru ? 'Не удалось загрузить папки' : 'Could not load folders',
                style: AppText.small.copyWith(color: context.studio.accent),
              ),
              data: (items) => items.isEmpty
                  ? Text(
                      ru
                          ? 'Папок пока нет — создайте первую.'
                          : 'No folders yet — create one.',
                      style: AppText.small.copyWith(
                        color: context.studio.muted,
                      ),
                    )
                  : Column(
                      children: [
                        for (final f in items)
                          CheckboxListTile(
                            value: f.containsProfile,
                            onChanged: _busyId != null
                                ? null
                                : (_) => _toggle(f),
                            title: Text(
                              f.title,
                              style: AppText.body.copyWith(
                                color: context.studio.ink,
                              ),
                            ),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: Tokens.s12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    textCapitalization: TextCapitalization.sentences,
                    controller: _newFolder,
                    enabled: _busyId == null,
                    onSubmitted: (_) => _create(),
                    decoration: InputDecoration(
                      hintText: ru ? 'Новая папка' : 'New folder',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: Tokens.s8),
                TextButton(
                  onPressed: _busyId == null ? _create : null,
                  child: Text(ru ? 'Создать' : 'Create'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(ru ? 'Готово' : 'Done'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Step 56: an author's posts on their public page (/@tag)
// ---------------------------------------------------------------------------

/// Posts of one account for the public page: the first page at once, a
/// «Показать ещё» button for the rest (the page has its own scroll).
class AuthorPostsSection extends ConsumerWidget {
  const AuthorPostsSection({super.key, required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final id = userId.trim();
    if (id.isEmpty) return const SizedBox.shrink();
    final scope = 'author:$id';
    final feed = ref.watch(feedControllerProvider(scope));
    final controller = ref.read(feedControllerProvider(scope).notifier);

    if (feed.loading) {
      return const Column(children: [_PostSkeleton(), _PostSkeleton()]);
    }
    if (feed.posts.isEmpty) {
      final failed = feed.error != null;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Tokens.s12),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Tokens.s8,
          children: [
            Text(
              failed
                  ? (ru ? 'Не удалось загрузить посты' : 'Could not load posts')
                  : (ru ? 'Постов пока нет' : 'No posts yet'),
              style: AppText.small.copyWith(color: context.studio.muted),
            ),
            // Only this block is asked again; the rest of the page stays.
            if (failed)
              TextButton(
                key: const ValueKey('author-posts-retry'),
                onPressed: controller.refresh,
                child: Text(ru ? 'Повторить' : 'Retry'),
              ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < feed.posts.length; i++)
          FeedPostCard(
            onAccount: true,
            post: feed.posts[i],
            last: i == feed.posts.length - 1,
          ),
        if (feed.hasMore)
          Padding(
            padding: const EdgeInsets.only(top: Tokens.s8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: feed.loadingMore ? null : controller.loadMore,
                child: Text(
                  feed.loadingMore
                      ? (ru ? 'Загружаем…' : 'Loading…')
                      : (ru ? 'Показать ещё' : 'Show more'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
