import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/features/catalog/model_data.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/features/profile/publication_service.dart';
import 'package:modelapp/features/profile/publications_page.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/app_theme.dart';

const project = ProjectDisclosure('project', 'Весенняя кампания');
const child = PublicationProfile(
  'child',
  'Анна Александрова-Кузнецова',
  true,
  [],
  [project],
);
const unknown = PublicationProfile(
  'unknown',
  'Борис',
  null,
  ['bad'],
  [project],
);

class FakePublisher implements PublicationService {
  PublicationOptions options = const PublicationOptions(
    [child, unknown],
    [project],
  );
  bool fail = false;
  final sent = <String>[];
  @override
  Future<PublicationOptions> load(String account) async {
    if (fail) throw StateError('service unavailable');
    return options;
  }

  @override
  Future<void> allow(
    String account,
    ProjectDisclosure item,
    bool enabled,
  ) async {
    sent.add('allow:${item.id}:$enabled');
  }

  @override
  Future<void> publish(
    String account,
    PublicationProfile profile, {
    String? photo,
    ProjectDisclosure? booking,
    required bool representative,
    required bool english,
  }) async {
    sent.add('$account:${profile.id}:${booking?.id ?? photo}:$representative');
  }
}

Future<void> show(
  WidgetTester tester,
  FakePublisher api, {
  bool wide = false,
}) async {
  tester.view.physicalSize = wide
      ? const Size(1440, 940)
      : const Size(320, 680);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserIdProvider.overrideWithValue('me'),
        publicationServiceProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        theme: buildModelAppTheme(),
        locale: Locale(wide ? 'en' : 'ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const PublicationsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('notifications cannot carry legacy publication consent', () {
    for (final value in [true, false, null]) {
      final row = NotificationPreferences.fromMap({
        'autopost_enabled': value,
        'feed_enabled': false,
      }).copyWith(pushEnabled: false).toMap('me');
      expect(row.containsKey('autopost_enabled'), isFalse);
      expect(row['feed_enabled'], false);
    }
  });

  test('catalogue repost requires birth date, not cached age', () {
    for (final (dob, allowed) in [
      (null, false),
      ('2018-03-01', false),
      ('1990-01-02', true),
    ]) {
      final model = ModelVm.fromMap({'id': 'p', 'birth_date': dob, 'age': 31});
      expect(model.canRepostToFeed, allowed);
    }
  });

  test('a child profile is shared only by its owner or the agency', () {
    for (final dob in [null, '2018-03-01']) {
      final model = ModelVm.fromMap({
        'id': 'p',
        'user_id': 'parent',
        'birth_date': dob,
      });
      expect(model.canRepostAs('stranger'), isFalse);
      expect(model.canRepostAs(null), isFalse);
      expect(model.canRepostAs('parent'), isTrue);
      expect(model.canRepostAs('stranger', admin: true), isTrue);
    }
  });

  testWidgets(
    'a guardian reviews one post; cancel clears consent on a narrow phone',
    (tester) async {
      final api = FakePublisher();
      await show(tester, api);
      expect(find.textContaining('дату рождения'), findsOneWidget);
      final open = find.text(project.title).first;
      final publish = find.widgetWithText(FilledButton, 'Опубликовать');
      for (final cancel in [true, false]) {
        await tester.ensureVisible(open);
        await tester.pumpAndSettle();
        await tester.tap(open);
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(publish).onPressed, isNull);
        await tester.ensureVisible(find.byType(Checkbox));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(Checkbox));
        await tester.pumpAndSettle();
        expect(api.sent, isEmpty);
        expect(tester.widget<FilledButton>(publish).onPressed, isNotNull);
        await tester.tap(cancel ? find.text('Отмена') : publish);
        await tester.pumpAndSettle();
      }
      expect(api.sent, ['me:child:project:true']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'allowing an announcement needs owner confirmation and posts nothing',
    (tester) async {
      final api = FakePublisher();
      await show(tester, api, wide: true);
      for (final answer in ['Cancel', 'Allow']) {
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(api.sent, isEmpty);
        await tester.tap(find.text(answer));
        await tester.pumpAndSettle();
      }
      expect(api.sent, ['allow:project:true']);
    },
  );

  testWidgets('unknown server settings do not imply autoposts are disabled', (
    tester,
  ) async {
    final api = FakePublisher()..fail = true;
    await show(tester, api);
    expect(find.textContaining('Автопубликации выключены'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    api.fail = false;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Автопубликации выключены'), findsOneWidget);
  });

  testWidgets('a failed photo preview cannot be posted', (tester) async {
    final api = FakePublisher()
      ..options = const PublicationOptions([
        PublicationProfile('a', 'Аня', false, [
          'https://example.invalid/photo',
        ], []),
      ], []);
    await show(tester, api);
    final preview = find.bySemanticsLabel('Фото 1, предпросмотр');
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.textContaining('Фото не загрузилось'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Опубликовать'),
          )
          .onPressed,
      isNull,
    );
    expect(api.sent, isEmpty);
  });
}
