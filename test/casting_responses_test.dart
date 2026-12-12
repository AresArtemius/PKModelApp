import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/features/castings/casting_links.dart';
import 'package:modelapp/features/castings/casting_model.dart';
import 'package:modelapp/features/castings/casting_page.dart';
import 'package:modelapp/features/castings/casting_participation.dart';
import 'package:modelapp/features/castings/casting_response_status.dart';
import 'package:modelapp/features/castings/castings_provider.dart';
import 'package:modelapp/features/castings/castings_service.dart';
import 'package:modelapp/features/profile/profile_model.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

MyProfileState profile(String id, String name, {String owner = 'me'}) =>
    MyProfileState.blank(userId: owner).copyWith(id: id, fullName: name);

final family = [
  profile('a', 'Анна'),
  profile('b', 'Борис'),
  profile('c', 'София'),
];

CastingModel casting({
  String id = 'main',
  String stage = 'accepting_applications',
}) => CastingModel.fromMap({
  'id': id,
  'title': id == 'main' ? 'Весенняя кампания' : 'Другой кастинг',
  'project_stage': stage,
  'casting_requirements': [],
  'requirements_version': 'revision',
  'description': 'Москва · Съёмка для каталога',
  'dates': ['2027-01-21'],
  'fee': '25 000 ₽',
});

class FakeService implements CastingsService {
  List<CastingModel> items = [casting()];
  CastingStatuses statuses = {};
  List<List<String>> sends = [];
  Map<String, String> sentRoles = {};
  int reads = 0;
  bool fail = false;
  Completer<void>? wait;

  @override
  Future<List<CastingModel>> fetchCastings({String? castingId}) async => items;

  @override
  Future<CastingStatuses> fetchMyCastingStatuses({
    required String userId,
    required List<String> castingIds,
  }) async {
    reads++;
    if (fail) throw StateError('offline');
    return statuses;
  }

  @override
  Future<int> respondMany({
    required String castingId,
    required List<String> profileIds,
    required String userId,
    Map<String, String> roles = const {},
    String? requirementsVersion,
  }) async {
    sentRoles = roles;
    sends.add(profileIds);
    await wait?.future;
    for (final id in profileIds) {
      (statuses[castingId] ??= {})[id] = CastingResponseStatus.submitted;
    }
    return profileIds.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<GoRouter> showPage(
  WidgetTester tester,
  FakeService service, {
  List<MyProfileState>? profiles,
  String? user = 'me',
  double width = 390,
  String route = '/castings',
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: route,
    routes: [
      GoRoute(path: '/castings', builder: (_, _) => const CastingPage()),
      GoRoute(
        path: '/login',
        builder: (_, _) => const Scaffold(body: Text('login')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserIdProvider.overrideWithValue(user),
        isAdminProvider.overrideWith((ref) async => false),
        castingsServiceProvider.overrideWithValue(service),
        castingProfilesProvider.overrideWith(
          (ref) => AsyncData(profiles ?? family),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: buildModelAppTheme(),
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  test('only own unique profiles contribute to the summary', () {
    final result = CastingParticipation.forUser(
      'me',
      [
        ...family,
        family.first,
        profile('', 'Empty'),
        profile('x', 'Чужая', owner: 'other'),
      ],
      {
        'a': CastingResponseStatus.rejected,
        'b': CastingResponseStatus.callback,
        'x': CastingResponseStatus.approved,
      },
    );
    expect(result.summary(true), 'Подано 2 из 3');
    expect(result.available.single.id, 'c');
    expect(result.entries.first.status, CastingResponseStatus.rejected);
    expect(result.entries[1].status, CastingResponseStatus.callback);
  });

  test('private notification links never redirect other routes', () {
    final data = {'casting_id': 'main', 'profile_id': 'b', 'status': 'invited'};
    expect(
      castingNotificationRoute('/castings', data),
      '/castings?casting=main&profile=b',
    );
    expect(castingNotificationRoute('/invitations', data), '/invitations');
    expect(isCastingRoute('https://example.com/castings'), isFalse);
    expect(isCastingRoute('//example.com/castings'), isFalse);
    expect(isCastingActionNotice({'route': '/castings', 'data': data}), isTrue);
    expect(
      isCastingActionNotice({
        'route': '/castings',
        'type': 'casting_published',
      }),
      isFalse,
    );
  });

  test(
    'scoped, paginated reads keep the profile even on legacy schemas',
    () async {
      var calls = 0;
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((req) async {
          calls++;
          expect(req.url.queryParameters['user_id'], 'eq.me');
          expect(req.url.queryParameters['casting_id'], contains('main'));
          if (calls == 1) {
            return http.Response(
              '{"code":"42703","message":"column status does not exist"}',
              400,
              request: req,
            );
          }
          expect(req.url.queryParameters['select'], 'casting_id,profile_id');
          final offset = int.parse(req.url.queryParameters['offset']!);
          final data = List.generate(
            offset == 0 ? 500 : 1,
            (i) => {'casting_id': 'main', 'profile_id': 'p${i + offset}'},
          );
          return http.Response(jsonEncode(data), 200, request: req);
        }),
      );
      addTearDown(client.dispose);
      final data = await CastingsService(
        client,
      ).fetchMyCastingStatuses(userId: 'me', castingIds: ['main']);
      expect(data['main']!.length, 501);
      expect(data['main']!['p500'], CastingResponseStatus.submitted);
      expect(calls, 3);
    },
  );

  test(
    'a casting closed at confirmation is not written, even without reference_media',
    () async {
      final requests = <String>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((req) async {
          requests.add(req.method);
          if (req.url.path.endsWith('/profiles')) {
            return http.Response('[{"id":"a"}]', 200, request: req);
          }
          if (req.url.queryParameters['select']!.contains('reference_media')) {
            return http.Response(
              '{"code":"42703","message":"column reference_media does not exist"}',
              400,
              request: req,
            );
          }
          expect(req.url.queryParameters['select'], contains('project_stage'));
          return http.Response(
            '[{"id":"main","project_stage":"shortlist"}]',
            200,
            request: req,
          );
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        CastingsService(
          client,
        ).respondMany(castingId: 'main', profileIds: ['a'], userId: 'me'),
        throwsA(
          isA<ResponseUnavailable>().having((e) => e.closed, 'closed', true),
        ),
      );
      expect(requests, ['GET', 'GET', 'GET']);
    },
  );

  test(
    'changed conditions and changed measurements stop the entire request before the write',
    () async {
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((req) async {
          expect(req.method, 'GET');
          final profiles = req.url.path.endsWith('/profiles');
          return http.Response(
            jsonEncode(
              profiles
                  ? [
                      {'id': 'a', 'height': 171},
                      {'id': 'b', 'height': 168},
                    ]
                  : [
                      {
                        'id': 'main',
                        'project_stage': 'accepting_applications',
                        'requirements_version': 'new',
                        'casting_requirements': [
                          {
                            'name': 'A',
                            'rules': [
                              {
                                'field': 'height',
                                'min': 170,
                                'max': 175,
                                'preferred': false,
                                'values': [],
                              },
                            ],
                          },
                        ],
                      },
                    ],
            ),
            200,
            request: req,
          );
        }),
      );
      addTearDown(client.dispose);
      for (final version in ['old', 'new']) {
        await expectLater(
          CastingsService(client).respondMany(
            castingId: 'main',
            profileIds: version == 'old' ? ['a'] : ['a', 'b'],
            userId: 'me',
            roles: const {'a': 'A', 'b': 'A'},
            requirementsVersion: version,
          ),
          throwsA(
            isA<ResponseUnavailable>().having(
              (e) => e.requirementsChanged,
              'changed',
              true,
            ),
          ),
        );
      }
    },
  );

  testWidgets('one profile still requires an explicit confirmation', (
    tester,
  ) async {
    final service = FakeService();
    await showPage(tester, service, profiles: [family.first]);
    await tester.tap(find.text('Откликнуться · Анна'));
    await tester.pumpAndSettle();
    expect(service.sends, isEmpty);
    expect(find.text('Отправить отклик?'), findsOneWidget);
    await tester.tap(find.text('Отправить'));
    await tester.pumpAndSettle();
    expect(service.sends, [
      ['a'],
    ]);
    expect(find.text('Отправлено'), findsOneWidget);
    expect(find.text('Добавить участника'), findsNothing);
  });

  for (final width in [320.0, 1440.0]) {
    testWidgets('separate decisions and final participant on width $width', (
      tester,
    ) async {
      final service = FakeService()
        ..statuses = {
          'main': {
            'a': CastingResponseStatus.callback,
            'b': CastingResponseStatus.rejected,
          },
        };
      await showPage(tester, service, width: width);
      await tester.tap(find.text('Подано 2 из 3').last);
      await tester.pumpAndSettle();
      expect(find.text('Приглашение на пробы'), findsOneWidget);
      expect(find.text('Отказ'), findsOneWidget);
      expect(find.text('Нет отклика'), findsOneWidget);
      await tester.tap(find.text('Добавить участника'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('София'),
        ),
        findsOneWidget,
      );
      expect(service.sends, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(service.sends, isEmpty);
      expect(service.reads, 1);
    });
  }
  testWidgets('multiple profiles send only the selected names once', (
    tester,
  ) async {
    final service = FakeService()..wait = Completer<void>();
    await showPage(tester, service);
    await tester.tap(find.text('Выбрать участников'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Отправить (0)'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Анна'));
    await tester.pump();
    await tester.tap(find.text('София'));
    await tester.pump();
    await tester.tap(find.text('Отправить (2)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.sends, [
      ['a', 'c'],
    ]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    service.wait!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Подано 2 из 3'), findsOneWidget);
    expect(service.sends.length, 1);
  });

  testWidgets('closed casting linked to a profile opens with its decisions', (
    tester,
  ) async {
    final service = FakeService()
      ..items = [casting(id: 'another'), casting(stage: 'completed')]
      ..statuses = {
        'main': {
          'a': CastingResponseStatus.approved,
          'b': CastingResponseStatus.reserve,
        },
      };
    await showPage(tester, service, route: '/castings?casting=main&profile=b');
    expect(
      tester.getTopLeft(find.text('Весенняя кампания')).dy,
      lessThan(tester.getTopLeft(find.text('Другой кастинг')).dy),
    );
    expect(find.text('Приём завершён'), findsOneWidget);
    expect(find.text('В резерве'), findsOneWidget);
    expect(find.text('Утверждено'), findsOneWidget);
    expect(find.text('Добавить участника'), findsNothing);
    expect(service.reads, 1);
  });

  testWidgets(
    'guest returns to the requested casting and no profile data is fetched',
    (tester) async {
      final service = FakeService();
      final router = await showPage(tester, service, user: null);
      await tester.tap(find.text('Войти для отклика'));
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.queryParameters['next'],
        '/castings?casting=main',
      );
      expect(service.reads, 0);
    },
  );

  testWidgets('retry is the only action after a status failure', (
    tester,
  ) async {
    final service = FakeService()..fail = true;
    await showPage(tester, service);
    expect(find.text('Выбрать участников'), findsNothing);
    service.fail = false;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.text('Выбрать участников'), findsOneWidget);
    expect(service.reads, 2);
    expect(service.sends, isEmpty);
  });

  testWidgets('missing response never exposes a foreign name', (tester) async {
    final service = FakeService()
      ..statuses = {
        'main': {'x': CastingResponseStatus.invited},
      };
    await showPage(
      tester,
      service,
      profiles: [profile('x', 'Чужая', owner: 'other')],
      route: '/castings?casting=main&profile=x',
    );
    expect(find.text('Чужая'), findsNothing);
    expect(find.textContaining('Отклик недоступен'), findsOneWidget);
    expect(find.text('Создать анкету'), findsOneWidget);
  });
}
