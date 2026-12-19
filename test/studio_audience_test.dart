import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/feed/follow_service.dart';
import 'package:modelapp/features/profile/audience_frame.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

class _FollowApi extends FollowService {
  _FollowApi() : super(fixture.sb);

  bool offline = false;
  bool following = true;
  final actions = <String>[];

  @override
  Future<List<FollowAccount>> list({
    String direction = 'following',
    String? userId,
  }) async {
    if (offline) throw StateError('offline');
    return [
      if (following || direction == 'followers')
        FollowAccount(
          userId: 'artist',
          name: 'Анна Орлова',
          avatarUrl: '',
          accountTag: 'anna.orlova',
          accountType: 'user',
          iFollow: following,
        ),
      const FollowAccount(
        userId: 'north',
        name: '',
        avatarUrl: '',
        accountTag: 'north.pro',
        accountType: 'agency',
        iFollow: true,
      ),
    ];
  }

  @override
  Future<FollowCounts> counts(String userId) async => FollowCounts(
    followers: 0,
    following: 0,
    iFollow: userId == 'north' || following,
  );

  @override
  Future<void> follow(String userId) async {
    actions.add('follow:$userId');
    following = true;
  }

  @override
  Future<void> unfollow(String userId) async {
    actions.add('unfollow:$userId');
    following = false;
  }
}

void main() {
  fixture.setupAccounts();
  testWidgets(
    'Pushed account links share tabs and return to the original page',
    (t) async {
      await mountFeed(t, path: Routes.me, follows: _FollowApi(), dark: true);
      final router = GoRouter.of(t.element(find.text('My account fixture')));
      router.push(Routes.publications);
      await t.pumpAndSettle();
      expect(find.text('Автопубликации выключены'), findsOneWidget);
      final frame = find.byType(AudienceFrame);
      expect(
        Theme.of(t.element(frame)).extension<StudioPalette>()?.dark,
        isTrue,
      );
      for (final tab in [
        AudienceTab.followers,
        AudienceTab.following,
        AudienceTab.publications,
      ]) {
        await t.tap(find.text(tab.ru));
        await t.pumpAndSettle();
        expect(t.widget<AudienceFrame>(frame).tab, tab);
      }
      await t.tap(find.byIcon(Icons.arrow_back_rounded));
      await t.pumpAndSettle();
      expect(find.text('My account fixture'), findsOneWidget);
    },
  );

  testWidgets(
    'Row opens public account, returns to followers; no duplicate tag',
    (t) async {
      final api = _FollowApi();
      await mountFeed(
        t,
        path: AudienceTab.followers.location,
        follows: api,
        width: 320,
        scale: 1.5,
      );
      expect(find.text('@north.pro'), findsOneWidget);
      await t.tap(find.text('Анна Орлова'));
      await t.pumpAndSettle();
      expect(find.text('Public account fixture'), findsOneWidget);
      GoRouter.of(t.element(find.text('Public account fixture'))).pop();
      await t.pumpAndSettle();
      expect(
        t.widget<AudienceFrame>(find.byType(AudienceFrame)).tab,
        AudienceTab.followers,
      );
      expect(api.actions, isEmpty);
    },
  );

  testWidgets(
    'Unfollow needs confirmation; following back updates both lists',
    (t) async {
      final api = _FollowApi();
      await mountFeed(t, path: Routes.following, follows: api);
      for (final choice in ['Отмена', 'Отписаться']) {
        await t.tap(find.byTooltip('Отписаться · Анна Орлова'));
        await t.pumpAndSettle();
        expect(api.actions, isEmpty);
        await t.tap(find.text(choice));
        await t.pumpAndSettle();
      }
      expect(api.actions, ['unfollow:artist']);
      expect(find.text('Анна Орлова'), findsNothing);
      await t.tap(find.text('Подписчики'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Подписаться · Анна Орлова'));
      await t.pumpAndSettle();
      expect(api.actions, ['unfollow:artist', 'follow:artist']);
      expect(find.byTooltip('Отписаться · Анна Орлова'), findsOneWidget);
      await t.tap(find.text('Подписки'));
      await t.pumpAndSettle();
      expect(find.text('Анна Орлова'), findsOneWidget);
    },
  );

  testWidgets('List retry reloads people without a follow action', (t) async {
    final api = _FollowApi()..offline = true;
    await mountFeed(t, path: Routes.following, follows: api);
    expect(find.text('Не удалось загрузить список'), findsOneWidget);
    api.offline = false;
    await t.tap(find.text('Повторить'));
    await t.pumpAndSettle();
    expect(find.text('Анна Орлова'), findsOneWidget);
    expect(api.actions, isEmpty);
  });
}
