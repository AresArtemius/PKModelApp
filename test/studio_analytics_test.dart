import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/analytics/profile_analytics.dart';
import 'package:modelapp/features/analytics/profile_analytics_studio.dart';
import 'package:modelapp/features/profile/my_profile_page.dart';
import 'package:modelapp/ui/brand/appearance_button.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'analytics_review.dart' as review;
import 'editor_review.dart' as fixture;

final _total = find.byKey(const ValueKey('analytics-total'));
Future<void> _select(WidgetTester tester, String metric) async {
  final tab = find.byKey(ValueKey('analytics-$metric'));
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

void main() {
  fixture.setupEditor();
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'open analytics from account and return on $platform',
      (tester) async {
        await review.pumpAnalytics(tester, fromAccount: true);
        await tester.pumpAndSettle();
        final entry = find.byIcon(Icons.analytics_rounded);
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
        final account = tester.element(find.byType(MyProfilePage));
        final offset = tester.getTopLeft(entry);
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(_total).data, '1\u00a0842');
        expect(find.text('Анна Власова'), findsOneWidget);
        if (platform == TargetPlatform.android) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        }
        await tester.pumpAndSettle();
        expect(tester.element(find.byType(MyProfilePage)), same(account));
        expect(tester.getTopLeft(entry), offset);
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }

  testWidgets('switch metrics without refetch or reordering', (tester) async {
    var calls = 0;
    await review.pumpAnalytics(
      tester,
      load: () async {
        calls++;
        return review.analyticsExample;
      },
    );
    await tester.pumpAndSettle();
    final names = review.analyticsExample.profiles!.map((e) => e.name).toList();
    double y(String name) => tester.getTopLeft(find.text(name)).dy;
    final positions = names.map(y).toList();
    for (final (metric, total, counts) in [
      ('selections', '36', ['18', '11', '7']),
      ('chats', '8', ['5', '1', '2']),
      ('views', '1\u00a0842', ['1\u00a0024', '516', '302']),
    ]) {
      await _select(tester, metric);
      expect(tester.widget<Text>(_total).data, total);
      expect(names.map(y).toList(), positions);
      for (final (i, name) in names.indexed) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey(name)),
            matching: find.text(counts[i]),
          ),
          findsOneWidget,
        );
      }
    }
    expect(calls, 1);
  });
  testWidgets('selection persists through theme change and refresh', (
    tester,
  ) async {
    var calls = 0;
    await review.pumpAnalytics(
      tester,
      load: () async {
        calls++;
        return review.analyticsExample;
      },
    );
    await tester.pumpAndSettle();
    await _select(tester, 'chats');
    await tester.tap(find.byType(AppearanceButton));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(ProfileAnalyticsStudio));
    expect(context.studio.dark, isTrue);
    await tester.tap(find.byTooltip('Обновить'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(_total).data, '8');
    expect(calls, 2);
  });
  testWidgets('pending request then failure, retry and return', (tester) async {
    final pending = Completer<ProfileAnalyticsSummary>();
    int attempts = 0;
    final router = await review.pumpAnalytics(
      tester,
      load: () => ++attempts == 1
          ? pending.future
          : Future.value(review.analyticsExample),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
    pending.completeError(Exception('Failed host lookup'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SUPABASE_URL'), findsNothing);
    await tester.tap(find.text('Попробовать снова'));
    await tester.pumpAndSettle();
    expect(_total, findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, Routes.me);
  });
  testWidgets('guest does not request private statistics', (tester) async {
    var calls = 0;
    final router = await review.pumpAnalytics(
      tester,
      viewer: null,
      load: () {
        calls++;
        return review.analyticsExample;
      },
    );
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(_total, findsNothing);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, Routes.login);
  });
  testWidgets('empty owner can return to account', (tester) async {
    final router = await review.pumpAnalytics(
      tester,
      load: () => ProfileAnalyticsSummary.fromBreakdown({'profiles': []}),
    );
    await tester.pumpAndSettle();
    expect(_total, findsNothing);
    await tester.tap(find.text('В мой аккаунт'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, Routes.me);
  });

  for (final lang in ['ru', 'en']) {
    testWidgets('large text and counts 320 $lang', (tester) async {
      await review.pumpAnalytics(
        tester,
        width: 320,
        scale: 1.5,
        lang: lang,
        load: () => ProfileAnalyticsSummary.fromBreakdown({
          'profiles': [
            {
              'id': 'p1',
              'name': 'Александра Кузнецова-Смирнова',
              'views': 1234567,
              'selection_adds': 4010,
              'chats': 10,
            },
            {
              'id': 'p2',
              'name': '',
              'views': 0,
              'selection_adds': 0,
              'chats': 0,
            },
          ],
        }),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_total).data,
        lang == 'ru' ? '1\u00a0234\u00a0567' : '1,234,567',
      );
      expect(
        tester
            .getSize(find.text(lang == 'ru' ? 'Аналитика' : 'Analytics'))
            .height,
        lessThan(65),
      );
      await _select(tester, 'chats');
      await tester.ensureVisible(find.byKey(const ValueKey('p2')));
      await tester.pumpAndSettle();
      expect(find.text('0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('legacy totals do not impersonate a profile', (tester) async {
    await review.pumpAnalytics(
      tester,
      width: 1440,
      lang: 'en',
      load: () => const ProfileAnalyticsSummary(
        profileCount: 3,
        views: 1842,
        selectionAdds: 36,
        invitations: 8,
        lastEventAt: null,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Only combined'), findsOneWidget);
    await _select(tester, 'chats');
    expect(tester.widget<Text>(_total).data, '8');
    expect(find.text('Profile chats'), findsOneWidget);
    expect(find.text('Invitations'), findsNothing);
  });

  group('Supabase response contract', () {
    const row = {
      'id': 'p',
      'name': '  Анна  ',
      'views': 41,
      'selection_adds': 3,
      'chats': 2,
    };
    test(
      'malformed totals are not zero and duplicate IDs cannot inflate totals',
      () {
        for (final records in [
          [row, row],
          [
            {...row, 'views': null},
          ],
          [
            {...row, 'chats': -1},
          ],
          [
            {...row, 'id': ''},
          ],
        ]) {
          expect(
            () => ProfileAnalyticsSummary.fromBreakdown({'profiles': records}),
            throwsFormatException,
          );
        }
      },
    );
    for (final response in ['ok', 'PGRST202', '42501']) {
      test('breakdown: $response', () async {
        final requests = <String>[];
        final client = SupabaseClient(
          'https://example.invalid',
          'fixture',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((req) async {
            final rpc = req.url.pathSegments.last;
            requests.add(rpc);
            final legacy = rpc == 'get_my_profile_analytics';
            final error = !legacy && response != 'ok';
            final data = legacy
                ? [
                    {
                      'profile_count': 2,
                      'views': 80,
                      'selection_adds': 4,
                      'invitations': 5,
                    },
                  ]
                : error
                ? {
                    'code': response,
                    'message': 'get_my_profile_analytics_breakdown unavailable',
                  }
                : {
                    'profiles': [row],
                    'last_event_at': '2026-01-03T00:00:00Z',
                  };
            return http.Response.bytes(
              utf8.encode(jsonEncode(data)),
              error ? 400 : 200,
              headers: {'content-type': 'application/json; charset=utf-8'},
              request: req,
            );
          }),
        );
        addTearDown(client.dispose);
        await client.auth.recoverSession(
          jsonEncode({
            'access_token': 'fixture',
            'token_type': 'bearer',
            'user': {
              'id': 'owner',
              'aud': 'authenticated',
              'created_at': '2026-01-01T00:00:00Z',
            },
          }),
        );
        final pending = ProfileAnalyticsService(client).loadForCurrentUser();
        if (response == '42501') {
          await expectLater(pending, throwsA(isA<PostgrestException>()));
        } else {
          final result = await pending;
          if (response == 'ok') {
            expect(result.profiles!.single.name, 'Анна');
            expect(result.profileCount, 1);
            expect(result.views, 41);
            expect(result.selectionAdds, 3);
            expect(result.invitations, 2);
            expect(result.lastEventAt, DateTime.utc(2026, 1, 3));
          } else {
            expect(result.profiles, isNull);
            expect(result.views, 80);
            expect(result.profileCount, 2);
          }
        }
        expect(requests, [
          'get_my_profile_analytics_breakdown',
          if (response == 'PGRST202') 'get_my_profile_analytics',
        ]);
      });
    }
  });
}
