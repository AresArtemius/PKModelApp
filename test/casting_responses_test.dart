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
  bool dropAck = false;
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
    if (dropAck) throw StateError('lost acknowledgement');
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
  bool admin = false,
  double width = 390,
  double height = 844,
  double scale = 1,
  Brightness brightness = Brightness.light,
  String language = 'ru',
  StateProvider<String?>? session,
  String route = '/castings',
  List<Override> extra = const [],
  List<RouteBase>? routes,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: route,
    routes: routes ?? [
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
        ...extra,
        currentUserIdProvider.overrideWith(
          (ref) => session == null ? user : ref.watch(session),
        ),
        isAdminProvider.overrideWith((ref) async => admin),
        castingsServiceProvider.overrideWithValue(service),
        castingProfilesProvider.overrideWith(
          (ref) => AsyncData(profiles ?? family),
        ),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        theme: buildModelAppTheme(),
        locale: Locale(language),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            platformBrightness: brightness,
          ),
          child: RepaintBoundary(
            key: const ValueKey('casting-screen'),
            child: child!,
          ),
        ),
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

  test('the tab counts open castings without a response of the account', () {
    final review = CastingModel.fromMap({
      'id': 'review',
      'project_stage': 'accepting_applications',
      'casting_requirements': null,
    });
    final items = [
      casting(),
      casting(id: 'answered'),
      casting(id: 'closed', stage: 'completed'),
      review,
    ];
    expect(unansweredCastings(items, const {}), 2);
    expect(
      unansweredCastings(items, {
        'answered': {'a': CastingResponseStatus.invited},
        'main': const {},
      }),
      1,
    );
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

  testWidgets('only admins see casting deletion in the project menu', (
    tester,
  ) async {
    final service = FakeService();
    await showPage(tester, service, admin: true);
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    await tester.tap(find.byTooltip('Действия с кастингом'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить кастинг'));
    await tester.pumpAndSettle();
    expect(find.text('Удалить кастинг?'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(find.text('Весенняя кампания'), findsOneWidget);
    expect(service.sends, isEmpty);
  });

  testWidgets('zero profiles: creation instead of a submit button', (
    tester,
  ) async {
    final service = FakeService();
    await showPage(tester, service, profiles: []);
    expect(find.byTooltip('Действия с кастингом'), findsNothing);
    expect(find.text('Создать анкету'), findsOneWidget);
    expect(find.text('Выбрать участников'), findsNothing);
    expect(service.sends, isEmpty);
  });

  // EDT-03: from a casting the role is still chosen in a dialog. Its seven
  // roles did not fit 320 × 640: 221 px over at 100%, 710 px at 150%.
  for (final (language, scale) in [('ru', 1.0), ('ru', 1.5), ('en', 1.5)]) {
    testWidgets('zero profiles: every role and cancel are reachable at '
        '320 × 640, $language, ${(scale * 100).round()}%', (tester) async {
      final service = FakeService();
      final router = await showPage(
        tester,
        service,
        profiles: [],
        width: 320,
        height: 640,
        scale: scale,
        language: language,
        routes: [
          GoRoute(path: '/castings', builder: (_, _) => const CastingPage()),
          GoRoute(
            path: '/me/new',
            builder: (_, state) => Scaffold(
              body: Text('new ${state.uri.queryParameters['type']}'),
            ),
          ),
        ],
      );
      final create = find.text(
        language == 'ru' ? 'Создать анкету' : 'Create a profile',
      );
      final dialog = find.byType(AlertDialog);
      Future<void> open() async {
        await tester.ensureVisible(create);
        await tester.pumpAndSettle();
        await tester.tap(create);
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.byType(ListTile), findsNWidgets(7));
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.text(language == 'ru' ? 'Отмена' : 'Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(create, findsOneWidget);

      await open();
      final last = find.byType(ListTile).last;
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.text('new hair_stylist'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(create, findsOneWidget, reason: 'Back returns to the casting.');
      expect(service.sends, isEmpty);
    });
  }

  for (final size in [const Size(375, 667), const Size(430, 932)]) {
    for (final ru in [true, false]) {
      testWidgets('two separate decisions at $size, ru=$ru, 150%', (
        tester,
      ) async {
        final service = FakeService()
          ..statuses = {
            'main': {
              'a': CastingResponseStatus.callback,
              'b': CastingResponseStatus.reserve,
            },
          };
        await showPage(
          tester,
          service,
          profiles: family.take(2).toList(),
          width: size.width,
          height: size.height,
          scale: 1.5,
          language: ru ? 'ru' : 'en',
        );
        expect(
          find.text(ru ? 'Подано 2 из 2' : 'Submitted: 2 of 2'),
          findsOneWidget,
        );
        for (final (id, name, decision) in [
          ('a', 'Анна', ru ? 'Приглашение на пробы' : 'Callback'),
          ('b', 'Борис', ru ? 'В резерве' : 'On reserve'),
        ]) {
          final row = find.byKey(ValueKey(id));
          await tester.ensureVisible(row);
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: row, matching: find.text(decision)),
            findsOneWidget,
          );
          final label = tester
              .getSemantics(find.descendant(of: row, matching: find.text(name)))
              .label;
          expect(label, contains(name));
          expect(label, contains(decision));
          expect(
            label,
            contains(
              id == 'a'
                  ? (ru ? 'время и место' : 'time and place')
                  : (ru ? 'Повторный отклик не нужен' : 'No need to reapply'),
            ),
          );
        }
        expect(service.sends, isEmpty);
      });
    }
  }

  testWidgets('four profiles: adding one does not change the other decisions', (
    tester,
  ) async {
    final service = FakeService()
      ..statuses = {
        'main': {
          'a': CastingResponseStatus.callback,
          'b': CastingResponseStatus.reserve,
        },
      };
    await showPage(
      tester,
      service,
      profiles: [...family, profile('d', 'Денис')],
    );
    await tester.tap(find.text('Подано 2 из 4'));
    await tester.pumpAndSettle();
    expect(find.text('Приглашение на пробы'), findsNothing);
    expect(find.text('Добавить участника'), findsNothing);
    await tester.tap(find.text('Подано 2 из 4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить участника'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Денис'));
    await tester.pump();
    await tester.tap(find.text('Отправить (1)'));
    await tester.pumpAndSettle();
    expect(service.sends, [
      ['d'],
    ]);
    expect(find.text('Подано 3 из 4'), findsOneWidget);
    for (final (id, label) in [
      ('a', 'Приглашение на пробы'),
      ('b', 'В резерве'),
      ('c', 'Нет отклика'),
      ('d', 'Отправлено'),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey(id)),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets(
    'lost server acknowledgement reloads status, never retries automatically',
    (tester) async {
      final service = FakeService()..dropAck = true;
      await showPage(tester, service, profiles: [family.first]);
      await tester.tap(find.text('Откликнуться · Анна'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отправить'));
      await tester.pumpAndSettle();
      expect(service.reads, greaterThan(1));
      expect(service.sends, [
        ['a'],
      ]);
      expect(find.text('Отправлено'), findsOneWidget);
      expect(find.text('Откликнуться · Анна'), findsNothing);
    },
  );

  testWidgets(
    'a slow response never blocks a second account on the same casting',
    (tester) async {
      final session = StateProvider<String?>((ref) => 'me');
      final service = FakeService()..wait = Completer<void>();
      await showPage(
        tester,
        service,
        session: session,
        profiles: [
          family.first,
          profile('x', 'Ирина', owner: 'other'),
        ],
      );
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(CastingPage)),
        listen: false,
      );
      await tester.tap(find.text('Откликнуться · Анна'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отправить'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(service.sends, [
        ['a'],
      ]);
      scope.read(session.notifier).state = 'other';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('Откликнуться · Ирина'), findsOneWidget);
      scope.read(session.notifier).state = 'me';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Откликнуться · Анна'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      scope.read(session.notifier).state = 'other';
      await tester.pump();
      service.wait!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Отклик отправлен'), findsNothing);
      expect(find.text('Откликнуться · Ирина'), findsOneWidget);
      expect(find.text('Анна'), findsNothing);
    },
  );

  testWidgets(
    'sign out clears selection, different user and re-entry start fresh',
    (tester) async {
      final session = StateProvider<String?>((ref) => 'me');
      final service = FakeService();
      await showPage(
        tester,
        service,
        session: session,
        profiles: [
          ...family,
          profile('x', 'Ирина', owner: 'other'),
        ],
      );
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(CastingPage)),
        listen: false,
      );
      await tester.tap(find.text('Выбрать участников'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Анна'));
      await tester.pump();
      scope.read(session.notifier).state = null;
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Анна'), findsNothing);
      expect(find.text('Войти для отклика'), findsOneWidget);
      scope.read(session.notifier).state = 'other';
      await tester.pumpAndSettle();
      expect(find.text('Откликнуться · Ирина'), findsOneWidget);
      scope.read(session.notifier).state = 'me';
      await tester.pumpAndSettle();
      await tester.tap(find.text('Выбрать участников'));
      await tester.pumpAndSettle();
      expect(find.text('Отправить (0)'), findsOneWidget);
      expect(find.text('Ирина'), findsNothing);
      expect(service.sends, isEmpty);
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
      expect(find.text('Приглашение на пробы'), findsOneWidget);
      await tester.tap(find.text('Подано 2 из 3').last);
      await tester.pumpAndSettle();
      expect(find.text('Приглашение на пробы'), findsNothing);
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
    final sendPosition = tester.getCenter(find.text('Отправить (2)'));
    await tester.tapAt(sendPosition);
    await tester.tapAt(sendPosition);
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
    expect(find.textContaining('Дождитесь решения'), findsNothing);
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
