import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/router.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'admin_review.dart' show mountAdmin;
import 'public_account_review.dart' as fixture;

Finder _key(String name) => find.byKey(ValueKey(name));
Future<void> _tap(WidgetTester t, Finder f) async {
  if (f.hitTestable().evaluate().isEmpty) await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  fixture.setupAccounts();
  testWidgets(
    'Queue opens first and keeps filters across sections and task visits',
    (t) async {
      await mountAdmin(t, Routes.admin, dark: true);
      expect(find.text('Рабочий стол'), findsOneWidget);
      expect(
        Theme.of(t.element(_key('queue-all'))).extension<StudioPalette>()?.dark,
        isTrue,
      );
      expect(find.byType(Checkbox), findsNWidgets(4));
      await _tap(t, _key('queue-critical'));
      expect(find.byType(Checkbox), findsOneWidget);
      await _tap(t, find.byTooltip('Поиск'));
      await t.enterText(find.byType(TextField), 'Орлова');
      await t.pumpAndSettle();
      await _tap(t, _key('admin-sections'));
      expect(find.byTooltip('Создать кастинг'), findsOneWidget);
      expect(find.byTooltip('Выйти'), findsOneWidget);
      await _tap(t, find.text('Рабочий стол'));
      expect(find.text('Орлова'), findsOneWidget);
      await _tap(t, _key('task-profile:profile'));
      expect(_key('queue-all'), findsNothing);
      expect(find.text('Модерация'), findsOneWidget);
      await _tap(t, find.text('Назад'));
      expect(_key('task-profile:profile'), findsOneWidget);
      expect(find.text('Орлова'), findsOneWidget);
      await _tap(t, find.byTooltip('Закрыть поиск'));
      expect(find.byType(Checkbox), findsOneWidget);
      await _tap(t, _key('queue-all'));
      expect(find.byType(Checkbox), findsNWidgets(4));
    },
  );
  testWidgets(
    'Only matching assignments, separate requests, and selection cleanup',
    (t) async {
      await mountAdmin(t, '/admin?view=desk');
      await _tap(t, _key('check-merge:merge'));
      expect(find.text('Выбрано: 1'), findsOneWidget);
      await _tap(t, _key('queue-mine'));
      expect(_key('task-profile:profile'), findsOneWidget);
      expect(find.byType(Checkbox), findsOneWidget);
      expect(find.text('Выбрано: 1'), findsNothing);
      expect(find.text('Дополнительные анкеты'), findsOneWidget);
      expect(find.text('Поддержка'), findsOneWidget);
      await _tap(t, _key('queue-all'));
      expect(t.widget<Checkbox>(_key('check-merge:merge')).value, isFalse);
    },
  );

  testWidgets('A partial error can be retried without hiding other tasks', (
    t,
  ) async {
    bool fail = true;
    await mountAdmin(
      t,
      Routes.admin,
      failRequest: (name) => fail && name == 'profile_reports',
    );
    expect(_key('task-profile:profile'), findsOneWidget);
    expect(_key('task-safety:report'), findsNothing);
    expect(find.text('В очереди пока нет задач'), findsNothing);
    expect(find.textContaining('Не удалось загрузить:'), findsOneWidget);
    fail = false;
    await _tap(t, find.text('Повторить'));
    expect(_key('task-safety:report'), findsOneWidget);
    expect(find.text('Повторить'), findsNothing);
  });
  testWidgets(
    'Desktop queue retains sorting and search, separate status and due date',
    (t) async {
      await mountAdmin(t, Routes.admin, width: 1440, dark: true);
      expect(_key('admin-sections'), findsNothing);
      expect(find.textContaining('14.12'), findsOneWidget);
      expect(find.text('Дополнительные анкеты'), findsOneWidget);
      await _tap(t, find.text('Название'));
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
      await t.enterText(find.byType(TextField), 'спам');
      await t.pumpAndSettle();
      expect(find.byType(Checkbox), findsOneWidget);
      expect(find.text('Открыта'), findsOneWidget);
      expect(find.text('Повторная публикация'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'profile');
      await t.pumpAndSettle();
      expect(_key('task-safety:report'), findsOneWidget);
      expect(find.textContaining('profile •'), findsNothing);
    },
  );

  testWidgets('Narrow view filters by task type and returns through menu', (
    t,
  ) async {
    await mountAdmin(t, Routes.admin, width: 320, dark: true);
    await _tap(t, find.byTooltip('Тип задачи'));
    await _tap(t, find.text('Заявки и объединения'));
    expect(find.byType(Checkbox), findsNWidgets(2));
    await _tap(t, _key('admin-sections'));
    await _tap(t, find.text('Модерация'));
    await _tap(t, find.text('Назад'));
    await _tap(t, find.text('Рабочий стол'));
    expect(find.byType(Checkbox), findsNWidgets(2));
  });
  testWidgets('No admin work is shown when the role is missing', (t) async {
    await mountAdmin(t, Routes.admin, admin: false);
    expect(_key('queue-all'), findsNothing);
    expect(_key('admin-sections'), findsNothing);
  });

  testWidgets('Cancel dark bulk dialog without losing the selection', (
    t,
  ) async {
    await mountAdmin(t, Routes.admin, dark: true);
    await _tap(t, _key('check-profile:profile'));
    await _tap(t, _key('check-merge:merge'));
    expect(find.text('Выбрано: 2'), findsOneWidget);
    await _tap(t, find.text('Отклонить 1'));
    expect(find.byType(AlertDialog), findsOneWidget);
    await _tap(t, find.text('ОТМЕНА'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(t.widget<Checkbox>(_key('check-profile:profile')).value, isTrue);
    expect(t.widget<Checkbox>(_key('check-merge:merge')).value, isTrue);
    await _tap(t, find.text('Сброс'));
    expect(t.widget<Checkbox>(_key('check-profile:profile')).value, isFalse);
    expect(t.widget<Checkbox>(_key('check-merge:merge')).value, isFalse);
  });
  // The desk's bulk approval used to carry its own copy of the write, with
  // the same fault as the moderation page: whatever the queue did not carry
  // was written as defaults. Both now go through one function: the profile is
  // read from the table first and written only while it still waits.
  for (final decided in [false, true]) {
    testWidgets(decided
        ? 'Bulk approval leaves alone a profile that has already been decided'
        : 'Bulk approval reads the profile first and writes only while it '
              'waits', (t) async {
      await mountAdmin(t, Routes.admin);
      final previous = fixture.handle;
      addTearDown(() => fixture.handle = previous);
      final calls = <http.Request>[];
      fixture.handle = (req) async {
        if (req.url.pathSegments.last != 'profiles') return previous(req);
        calls.add(req);
        if (decided && req.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode([
                {'id': 'profile', 'status': 'approved'},
              ]),
            ),
            200,
            request: req,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return previous(req);
      };
      await _tap(t, _key('check-profile:profile'));
      await _tap(t, find.text('Одобрить 1'));
      await _tap(t, find.text('ОДОБРИТЬ'));
      final read = calls.firstWhere((r) => r.method == 'GET');
      expect(read.url.queryParameters['id'], 'eq.profile');
      final writes = calls.where((r) => r.method == 'PATCH').toList();
      if (decided) {
        expect(writes, isEmpty);
        expect(find.text('Успешно: 0 • Ошибок: 1'), findsOneWidget);
        expect(
          find.textContaining('Решение по этой анкете уже принято'),
          findsWidgets,
        );
      } else {
        expect(calls.indexOf(read), lessThan(calls.indexOf(writes.single)));
        expect(writes.single.url.queryParameters['status'], 'eq.pending');
        expect(
          (jsonDecode(writes.single.body) as Map<String, dynamic>)['status'],
          'approved',
        );
        expect(find.text('Успешно: 1 • Ошибок: 0'), findsOneWidget);
      }
    });
  }

  // Reports are decided in «Безопасность», one case at a time, where the
  // reporters are notified. The desk has no bulk action for them: the one it
  // had wrote a status the table does not accept. A selected report can still
  // be opened from here.
  testWidgets(
    'A selected report has no bulk close; Open leads to its case in Safety',
    (t) async {
      await mountAdmin(t, Routes.admin);
      await _tap(t, _key('check-safety:report'));
      expect(find.text('Выбрано: 1'), findsOneWidget);
      expect(find.textContaining(RegExp(r'Закрыть \d')), findsNothing);
      await _tap(t, find.text('Открыть'));
      expect(find.text('Перейти к решению'), findsOneWidget);
    },
  );
  testWidgets(
    'A report that is being looked at has a readable status on the desk',
    (t) async {
      await mountAdmin(
        t,
        Routes.admin,
        width: 1440,
        data: {
          'profile_reports': [
            {
              'id': 'report',
              'profile_id': 'profile',
              'reason': 'spam',
              'comment': 'Повторная публикация',
              'status': 'reviewing',
              'created_at': '2026-12-15T08:18:00Z',
            },
          ],
        },
      );
      expect(_key('task-safety:report'), findsOneWidget);
      expect(find.text('На рассмотрении'), findsOneWidget);
      expect(find.text('reviewing'), findsNothing);
    },
  );
  testWidgets('Support opens from separate requests and returns to the queue', (
    t,
  ) async {
    await mountAdmin(t, Routes.admin, dark: true);
    await _tap(t, find.text('Поддержка'));
    expect(find.byTooltip('FAQ'), findsOneWidget);
    await _tap(t, find.text('Назад'));
    expect(_key('queue-all'), findsOneWidget);
  });
}
