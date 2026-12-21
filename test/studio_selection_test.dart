import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';

import 'admin_selection_review.dart' show openSelection;
import 'public_account_review.dart' as fixture;

const _desk = Routes.adminSelection;
const _responses = '$_desk/campaign';
const _project = '${Routes.adminSelectionProject}/book';

Finder tab(String value) => find.textContaining('$value  ', findRichText: true);

void main() {
  fixture.setupAccounts();
  testWidgets('Only projects visible in the selected tab can be marked', (
    t,
  ) async {
    await openSelection(t, _desk);
    expect(find.byType(Checkbox), findsNothing);
    await t.tap(find.text('Выбрать'));
    await t.pumpAndSettle();
    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Удалить (1)'));
    await t.pumpAndSettle();
    expect(
      find.text('Кастинг · Весенняя кампания · съёмка для каталога'),
      findsOneWidget,
    );
    await t.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Отмена'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(tab('Подборки'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Удалить (1)'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
  });
  testWidgets('Unknown aggregate does not mean zero; other counts still load', (
    t,
  ) async {
    await openSelection(t, _desk, failure: 'admin_casting_response_counts');
    expect(find.text('0 откликов'), findsNothing);
    expect(find.text('К откликам →'), findsWidgets);
    expect(find.text('3 анкеты →'), findsOneWidget);
  });

  testWidgets('Back from a project keeps the desk filter', (t) async {
    await openSelection(t, _desk, many: true);
    await t.tap(tab('Подборки'));
    await t.pumpAndSettle();
    await t.tap(find.text('Весенняя кампания · финальный состав'));
    await t.pumpAndSettle();
    expect(find.text('Комментарий клиента'), findsOneWidget);
    await t.tap(find.text('Назад'));
    await t.pumpAndSettle();
    expect(find.text('Весенняя кампания · финальный состав'), findsOneWidget);
    expect(find.text('Зимний лукбук'), findsNothing);
  });
  testWidgets(
    'Team notes expand and filter changes clear candidate selection',
    (t) async {
      await openSelection(t, _responses, dark: true);
      final name = find.text('Александра Кузнецова-Смирнова');
      expect(find.text('Заметка команды'), findsOneWidget);
      await t.tap(name);
      await t.pumpAndSettle();
      expect(find.text('Заметка команды'), findsNothing);
      await t.tap(name);
      await t.pumpAndSettle();
      expect(find.textContaining('Согласовать с агентом'), findsOneWidget);
      await t.tap(find.text('Выбрать'));
      await t.pumpAndSettle();
      await t.tap(find.byType(Checkbox).first);
      await t.pumpAndSettle();
      expect(find.text('Выбрано: 1'), findsOneWidget);
      await t.tap(tab('Резерв'));
      await t.pumpAndSettle();
      expect(find.text('Выбрано: 1'), findsNothing);
      expect(find.text('Анна Левина'), findsOneWidget);
      expect(name, findsNothing);
      await t.tap(tab('Шортлист'));
      await t.pumpAndSettle();
      expect(find.text('Вера Орлова'), findsOneWidget);
      expect(find.text('Алиса Белова'), findsNothing);
      await t.tap(find.text('Другие статусы'));
      await t.pumpAndSettle();
      await t.tap(find.text('Просмотрено · 1'));
      await t.pumpAndSettle();
      expect(find.text('Алиса Белова'), findsOneWidget);
      expect(find.text('Вера Орлова'), findsNothing);
    },
  );
  testWidgets('Unavailable feedback is not an empty client vote', (t) async {
    await openSelection(t, _project, failure: 'selection_client_feedback');
    expect(find.text('Без отзыва'), findsNothing);
    expect(find.text('Повторить'), findsOneWidget);
    expect(find.text('Александра Кузнецова-Смирнова'), findsOneWidget);
  });
  testWidgets('ADM-33: a refused feedback read is not an empty client vote', (
    t,
  ) async {
    await openSelection(
      t,
      _project,
      failure: 'selection_client_feedback',
      failureStatus: 403,
      failureBody: const {
        'code': '42501',
        'message': 'permission denied for table selection_client_feedback',
      },
    );
    expect(find.text('Без отзыва'), findsNothing);
    expect(find.text('Повторить'), findsOneWidget);
    expect(find.text('Александра Кузнецова-Смирнова'), findsOneWidget);
  });
  testWidgets('SEL-02: the cabinet shows the client from private details', (
    t,
  ) async {
    await openSelection(t, _project, width: 1440);
    expect(find.text('Клиент ФОРМА'), findsOneWidget);
    expect(find.text('не удалось загрузить'), findsNothing);
  });
  testWidgets('SEL-02: unreadable client and budget are not shown as empty', (
    t,
  ) async {
    await openSelection(
      t,
      _project,
      width: 1440,
      failure: 'selection_private_details',
    );
    expect(find.text('Клиент ФОРМА'), findsNothing);
    expect(find.text('не удалось загрузить'), findsNWidgets(2));
    expect(find.text('Александра Кузнецова-Смирнова'), findsWidgets);
  });
  testWidgets('Filter by actual client feedback', (t) async {
    await openSelection(t, _project);
    await t.tap(tab('С отзывом'));
    await t.pumpAndSettle();
    expect(find.text('Подходит на вторую дату.'), findsOneWidget);
    expect(find.text('Вера Орлова'), findsNothing);
    await t.tap(tab('Без отзыва'));
    await t.pumpAndSettle();
    expect(find.text('Вера Орлова'), findsOneWidget);
    expect(find.text('Александра Кузнецова-Смирнова'), findsNothing);
  });

  testWidgets('A casting and a selection with the same id remain independent', (
    t,
  ) async {
    await openSelection(t, _desk, sameId: true);
    await t.tap(find.text('Выбрать'));
    await t.pumpAndSettle();
    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    expect(t.widget<Checkbox>(find.byType(Checkbox).at(1)).value, isFalse);
    await t.tap(find.byType(Checkbox).at(1));
    await t.pumpAndSettle();
    expect(find.byTooltip('Удалить (2)'), findsOneWidget);
  });
  testWidgets('Mixed feedback retains both votes and comments', (t) async {
    await openSelection(t, _project, mixedFeedback: true);
    expect(find.text('Разные мнения'), findsOneWidget);
    expect(find.text('Выбран: 1 · Резерв: 1'), findsOneWidget);
    expect(find.text('Связаться с агентом.'), findsOneWidget);
    expect(find.text('Подходит на вторую дату.'), findsOneWidget);
  });
  testWidgets('The board does not carry hidden checks to the narrow list', (
    t,
  ) async {
    await openSelection(t, _responses, width: 1440);
    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    expect(find.text('Выбрано: 1'), findsOneWidget);
    t.view.physicalSize = const Size(390, 844);
    await t.pumpAndSettle();
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Выбрано: 1'), findsNothing);
    expect(find.text('Другие статусы'), findsOneWidget);
  });
  testWidgets('Shortlist export holds the shortlist only, no viewed profiles', (
    t,
  ) async {
    // The fixture has one response in every status: Вера Орлова is in the
    // shortlist, Алиса Белова is only viewed.
    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add(((call.arguments as Map)['text'] ?? '').toString());
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await openSelection(t, _responses);
    await t.tap(find.byTooltip('Экспорт'));
    await t.pumpAndSettle();
    expect(find.textContaining('просмотренные анкеты'), findsNothing);
    final csvShortlist = find.text('Таблица (CSV) — шортлист');
    await t.ensureVisible(csvShortlist);
    await t.tap(csvShortlist);
    await t.pumpAndSettle();
    expect(find.text('CSV скопирован: 1 строк'), findsOneWidget);
    expect(copied, hasLength(1));
    expect(copied.single, contains('Вера Орлова'));
    expect(copied.single, isNot(contains('Алиса Белова')));
  });
}
