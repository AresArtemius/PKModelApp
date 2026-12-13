import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/features/castings/casting_model.dart';
import 'package:modelapp/features/castings/casting_participation.dart';
import 'package:modelapp/features/castings/casting_requirements.dart';
import 'package:modelapp/features/castings/casting_requirements_editor.dart';
import 'package:modelapp/features/castings/casting_requirements_parser.dart';
import 'package:modelapp/features/castings/casting_response_status.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/app_theme.dart';

import 'casting_responses_test.dart' show FakeService, family, showPage;

const model = CastingRole('Каталог', [
  CastingRule(CastingField.height, min: 170, max: 175),
  CastingRule(CastingField.waist, max: 65, preferred: true),
]);
const second = CastingRole('Подиум', [
  CastingRule(CastingField.height, min: 172),
  CastingRule(CastingField.shoe, values: [38, 40]),
]);

CastingModel example([List<CastingRole>? roles = const [model]]) =>
    CastingModel.fromMap({
      'id': 'main',
      'title': 'Весенняя кампания',
      'casting_requirements': roles?.map((e) => e.toJson()).toList(),
      'requirements_version': 'rev',
      'project_stage': 'accepting_applications',
    });

final examples = [
  family[0].copyWith(height: 172, waist: 77, shoeSize: 38),
  family[1].copyWith(height: 168),
  family[2],
];

void main() {
  test('inclusive limits, missing fields, preference and list membership', () {
    for (final n in [0, 169, 170, 175, 176]) {
      final result = model.match(family.first.copyWith(height: n));
      expect(result.eligible, n == 170 || n == 175);
      expect(result.mismatch, n == 169 || n == 176);
    }
    expect(model.match(examples.first).eligible, isTrue);
    expect(second.match(examples.first).eligible, isTrue);
    expect(
      second.match(examples.first.copyWith(shoeSize: 39)).eligible,
      isFalse,
    );
    expect(
      second.match(examples.first.copyWith(shoeSize: 40)).eligible,
      isTrue,
    );
  });

  test('age is based on birth date; missing differs from zero years', () {
    final today = DateTime.utc(2026, 12, 12);
    int? read(String date) => CastingField.age.read(
      family.first.copyWith(age: 41, birthDate: date),
      today,
    );
    expect(read(''), isNull);
    expect(read('2026-01-01'), 0);
    expect(read('2010-12-13'), 15);
    expect(read('2010-12-12'), 16);
    expect(read('2027-01-01'), isNull);
  });

  test(
    'cannot mix roles, stale conditions and broken schema do not grant eligibility',
    () {
      final p = examples.first.copyWith(height: 176, shoeSize: 39);
      final bad = CastingModel.fromMap({
        'casting_requirements': [
          {'name': 'bad'},
        ],
      });
      for (final c in [
        example([model, second]),
        bad,
        example(null),
      ]) {
        expect(
          CastingParticipation.forUser('me', [p], {}, casting: c).available,
          isEmpty,
        );
      }
      // Before the requirements schema is applied the column is absent, and
      // responses stay open as they were.
      final legacy = CastingModel.fromMap({'id': 'legacy'});
      expect(legacy.awaitingReview, isFalse);
      expect(
        CastingParticipation.forUser(
          'me',
          [p],
          {},
          casting: legacy,
        ).available.single.id,
        'a',
      );
      expect(
        CastingParticipation.forUser(
          'me',
          [p],
          {},
          casting: example([]),
        ).available.single.id,
        'a',
      );
      expect(
        () => CastingRole.parse([model.toJson(), model.toJson()]),
        throwsFormatException,
      );
    },
  );

  testWidgets('a legacy brief stays readable but cannot receive a response', (
    tester,
  ) async {
    final service = FakeService()..items = [example(null)];
    await showPage(tester, service, profiles: examples);
    expect(find.text('Весенняя кампания'), findsOneWidget);
    expect(find.textContaining('Организатор уточняет'), findsOneWidget);
    expect(find.text('Выбрать участников'), findsNothing);
    expect(service.sends, isEmpty);
  });

  test('offline draft preserves roles, ranges and optional measures', () {
    final roles = localCastingDraft(
      'Роль: Каталог\nРост от 170 до 175 см, желательно талия до 65 см.\nРоль: Подиум\nРост от 172 см; обувь 38/40',
      ru: true,
    );
    expect(roles.map((r) => r.toJson()), [model.toJson(), second.toJson()]);
    expect(localCastingDraft('Гонорар 30000, 2027-01-01', ru: true), isEmpty);
    expect(
      () => localCastingDraft('Рост 170; рост 190', ru: true),
      throwsFormatException,
    );
    expect(parseCastingRange(CastingField.height, '180-170'), isNull);
    expect(parseCastingRange(CastingField.height, '170/170'), isNull);
    expect(
      parseCastingRange(CastingField.shoe, '35, 40')!.accepts(36),
      isFalse,
    );
    expect(parseCastingRange(CastingField.age, '≤10')!.accepts(0), isTrue);
  });

  for (final width in [320.0, 1440.0]) {
    testWidgets('only qualified profile reaches confirmation at $width', (
      tester,
    ) async {
      final service = FakeService()..items = [example()];
      await showPage(tester, service, width: width, profiles: examples);
      expect(find.text('Подходит'), findsOneWidget);
      expect(find.text('Не подходит'), findsOneWidget);
      expect(find.textContaining('в анкете: 168 см'), findsOneWidget);
      expect(find.text('Указать рост'), findsOneWidget);
      await tester.ensureVisible(find.text('Откликнуться · Анна'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Откликнуться · Анна'));
      await tester.pumpAndSettle();
      expect(find.text('Роль: Каталог'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Борис'),
        ),
        findsNothing,
      );
      await tester.tap(find.text('Отправить'));
      await tester.pumpAndSettle();
      expect(service.sends, [
        ['a'],
      ]);
      expect(service.sentRoles, {'a': 'Каталог'});
      expect(find.text('Добавить участника'), findsNothing);
      expect(find.text('Отправлено'), findsOneWidget);
    });
  }

  testWidgets('choosing a role is mandatory if two match', (tester) async {
    final service = FakeService()
      ..items = [
        example([model, second]),
      ];
    await showPage(tester, service, profiles: [examples.first]);
    await tester.tap(find.text('Откликнуться · Анна'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Отправить'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Подиум').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отправить'));
    await tester.pumpAndSettle();
    expect(service.sentRoles, {'a': 'Подиум'});
  });

  testWidgets('previous decision remains, no action if nobody else qualifies', (
    tester,
  ) async {
    final service = FakeService()
      ..items = [example()]
      ..statuses = {
        'main': {'a': CastingResponseStatus.approved},
      };
    await showPage(tester, service, profiles: family);
    expect(find.text('Утверждено'), findsOneWidget);
    expect(find.text('Добавить участника'), findsNothing);
    expect(find.text('Нет данных'), findsNWidgets(2));
    expect(service.sends, isEmpty);
  });

  testWidgets('review local draft before confirming, even on a narrow device', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    List<CastingRole>? result;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildModelAppTheme(),
          locale: const Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  result = await editCastingRequirements(
                    ctx,
                    description: 'Рост 170–175 см',
                  );
                },
                child: const Text('edit'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('edit'));
    await tester.pumpAndSettle();
    expect(find.text('Разобрать с ИИ'), findsNothing);
    await tester.tap(find.text('Разобрать на устройстве'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('170–175'), findsOneWidget);
    await tester.tap(find.text('Подтвердить'));
    await tester.pumpAndSettle();
    expect(result!.single.rules.single.min, 170);
  });
}
