// Offline inspection of the account's people lists and publishing decisions.
// Run explicitly; screenshots are opt-in. No write operation reaches Supabase.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/feed/follow_service.dart';
import 'package:modelapp/features/profile/publication_service.dart';
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _photo = 'https://example.invalid/portrait-';
const _project = ProjectDisclosure('agency', 'Кампания FORMA');
const _booking = ProjectDisclosure('booking', 'Весенний лукбук');
const _profiles = [
  PublicationProfile(
    'anna',
    'Анна Орлова',
    false,
    ['${_photo}0', '${_photo}1', '${_photo}2'],
    [_booking],
  ),
  PublicationProfile('minor', 'Мария Александрова-Кузнецова', true, [], [
    ProjectDisclosure('two', 'Летняя коллекция'),
  ]),
  PublicationProfile('unknown', 'София Орлова', null, [], []),
];

class _Publisher extends PublicationService {
  _Publisher() : super(fixture.sb);
  bool fail = false;
  bool empty = false;
  @override
  Future<PublicationOptions> load(String account) async {
    if (fail) throw StateError('offline');
    return empty
        ? const PublicationOptions([], [])
        : const PublicationOptions(_profiles, [_project]);
  }

  @override
  Future<void> allow(
    String account,
    ProjectDisclosure item,
    bool enabled,
  ) async => failUnexpectedWrite();
  @override
  Future<void> publish(
    String account,
    PublicationProfile p, {
    String? photo,
    ProjectDisclosure? booking,
    required bool representative,
    required bool english,
  }) async => failUnexpectedWrite();
}

Never failUnexpectedWrite() => fail('Unexpected write during preview');

class _People extends FollowService {
  _People() : super(fixture.sb);
  static const rows = [
    ('Анна Орлова', 'anna.orlova', 'user', true),
    ('FORMA Studio', 'forma', 'brand_client', true),
    (
      'Екатерина Александрова-Кузнецова',
      'ekaterina.alexandrova',
      'casting_director',
      true,
    ),
    ('', 'north.pro', 'production_agency', true),
    ('', '', 'agency', true),
    ('Кира Власова', 'kira.v', 'photo_video', false),
  ];
  final requests = <String>[];
  int size = rows.length;
  bool offline = false;
  bool empty = false;
  Completer<void>? wait;
  @override
  Future<List<FollowAccount>> list({
    String direction = 'following',
    String? userId,
  }) async {
    if (offline) throw StateError('offline');
    if (empty) return [];
    return [
      for (var i = 0; i < size; i++)
        if (direction == 'followers' || rows[i % rows.length].$4)
          FollowAccount(
            userId: '$i',
            name: rows[i % rows.length].$1,
            avatarUrl: i == 0 ? '${_photo}0' : '',
            accountTag: rows[i % rows.length].$2,
            accountType: rows[i % rows.length].$3,
            iFollow: rows[i % rows.length].$4,
          ),
    ];
  }

  @override
  Future<FollowCounts> counts(String userId) async {
    requests.add(userId);
    if (wait != null) await wait!.future;
    return FollowCounts(
      followers: 6,
      following: 5,
      iFollow: userId != 'viewer' && rows[int.parse(userId) % rows.length].$4,
    );
  }

  @override
  Future<void> follow(String id) async => failUnexpectedWrite();
  @override
  Future<void> unfollow(String id) async => failUnexpectedWrite();
}

Future<void> _save(WidgetTester t, String file) async {
  await t.pumpAndSettle();
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('feed-review')),
  );
  final image = await screen.toImage();
  try {
    await expectLater(
      image,
      matchesGoldenFile('$_dir/Audience-After/$file.png'),
    );
  } finally {
    image.dispose();
  }
}

void main() {
  fixture.setupAccounts();
  for (final (width, lang, dark, scale) in [
    (390, 'ru', false, 1.0),
    (390, 'ru', true, 1.0),
    (320, 'ru', false, 1.0),
    (768, 'en', false, 1.0),
    (1440, 'ru', true, 1.0),
    (320, 'ru', true, 1.5),
  ]) {
    final variant = '$width-$lang-${dark ? 'dark' : 'light'}';
    testWidgets('People $variant', (t) async {
      await mountFeed(
        t,
        path: Routes.following,
        follows: _People(),
        width: width.toDouble(),
        scale: scale,
        lang: lang,
        dark: dark,
      );
      expect(find.text('Анна Орлова'), findsOneWidget);
      await _save(t, 'following-$variant');
      await t.tap(find.text(lang == 'ru' ? 'Подписчики' : 'Followers'));
      await _save(t, 'followers-$variant');
      await t.scrollUntilVisible(
        find.text('Кира Власова'),
        150,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Кира Власова'), findsOneWidget);
    });
    testWidgets('Publishing $variant', (t) async {
      await mountFeed(
        t,
        path: Routes.publications,
        publisher: _Publisher(),
        width: width.toDouble(),
        scale: scale,
        lang: lang,
        dark: dark,
      );
      expect(find.text('Анна Орлова'), findsOneWidget);
      expect(
        find.textContaining(lang == 'ru' ? 'дату рождения' : 'birth date'),
        findsOneWidget,
      );
      await _save(t, 'posts-$variant');
      await t.ensureVisible(find.byType(Switch));
      await _save(t, 'permissions-$variant');
    });
  }
  testWidgets(
    'Photos, single approval and project disclosure do not post on preview',
    (t) async {
      await mountFeed(
        t,
        path: Routes.publications,
        publisher: _Publisher(),
        dark: true,
      );
      for (final (name, finder) in [
        ('photo', find.bySemanticsLabel('Фото 1, предпросмотр')),
        ('guardian', find.text('Летняя коллекция')),
        ('disclosure', find.byType(Switch)),
      ]) {
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await _save(t, name);
        if (name == 'guardian') {
          expect(
            t
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Опубликовать'),
                )
                .onPressed,
            isNull,
          );
        }
        await t.tap(find.text('Отмена'));
        await t.pumpAndSettle();
      }
    },
  );
  for (final error in [false, true]) {
    testWidgets('Empty or error $error', (t) async {
      await mountFeed(
        t,
        path: Routes.following,
        follows: _People()
          ..offline = error
          ..empty = !error,
      );
      await _save(t, error ? 'people-failed' : 'people-empty');
      expect(
        find.textContaining(
          error ? 'Не удалось загрузить список' : 'Пока никого',
        ),
        findsOneWidget,
      );
    });
    testWidgets('Publication state $error', (t) async {
      final api = _Publisher()
        ..fail = error
        ..empty = !error;
      await mountFeed(t, path: Routes.publications, publisher: api);
      await _save(t, error ? 'posts-failed' : 'posts-empty');
      if (error) {
        expect(find.byType(Switch), findsNothing);
        api.fail = false;
        await t.tap(find.text('Повторить'));
        await t.pumpAndSettle();
        expect(find.text('Анна Орлова'), findsOneWidget);
      }
    });
  }
  testWidgets('List response before counts return', (t) async {
    final api = _People()..wait = Completer<void>();
    await mountFeed(t, path: Routes.following, follows: api);
    await _save(t, 'counts-pending');
    expect(find.byTooltip('Проверяем подписку'), findsWidgets);
    expect(find.byIcon(Icons.person_add_alt_outlined), findsNothing);
    api.wait!.complete();
    await t.pumpAndSettle();
    expect(find.byTooltip('Отписаться · Анна Орлова'), findsOneWidget);
  });
  testWidgets('List query count with 60 people', (t) async {
    final api = _People()..size = 60;
    await mountFeed(t, path: Routes.following, follows: api);
    debugPrint('Initial counter requests for 50 rows: ${api.requests.length}');
    expect(api.requests.length, lessThan(50));
    expect(find.text('Анна Орлова'), findsWidgets);
  });
}
