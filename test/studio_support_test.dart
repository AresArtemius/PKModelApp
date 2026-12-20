import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'admin_support_review.dart' show openSupport, setupSupport;
import 'public_account_review.dart' as fixture;

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

http.Response _json(http.Request request, Object value) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  200,
  request: request,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setupSupport();
  final mine = find.byKey(const ValueKey('inbox-mine'));
  final login = find.text('Не приходит код входа');
  final casting = find.text('Отклик на кастинг');
  final editor = find.byType(TextField);
  String draft(WidgetTester t) => t.widget<TextField>(editor).controller!.text;

  testWidgets('phone: back keeps separate drafts for two assigned tickets', (
    t,
  ) async {
    await openSupport(t, 390, dark: false);
    await _tap(t, mine);
    await _tap(t, login);
    await t.enterText(editor, 'Вопрос о входе');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await _tap(t, casting);
    expect(draft(t), isEmpty);
    await t.enterText(editor, 'Вопрос о кастинге');
    await _tap(t, find.byTooltip('К списку'));
    await _tap(t, login);
    expect(draft(t), 'Вопрос о входе');
  });

  for (final success in [true, false]) {
    testWidgets('assignment uses the server result: $success', (t) async {
      await openSupport(t, 390);
      await _tap(t, find.textContaining('Как заменить обложку'));
      expect(editor, findsNothing);
      final previous = fixture.handle;
      addTearDown(() => fixture.handle = previous);
      final claims = <String>[];
      fixture.handle = (req) async {
        switch (req.url.pathSegments.last) {
          case 'claim_support_ticket':
            claims.add(jsonDecode(req.body)['p_ticket_id'] as String);
            return _json(req, success);
          case 'support_tickets':
            return _json(req, [
              {
                'id': 'ticket',
                'assigned_to': success ? 'viewer' : 'colleague',
                'status': 'in_progress',
                'subject': 'Обложка',
              },
            ]);
          default:
            return previous(req);
        }
      };
      await _tap(t, find.text('Взять в работу'));
      expect(claims, ['ticket']);
      if (success) {
        expect(find.text('Назначено вам'), findsOneWidget);
        expect(editor, findsOneWidget);
      } else {
        expect(editor, findsNothing);
        await _tap(t, find.byKey(const ValueKey('inbox-team')));
        await _tap(t, find.text('Обложка'));
        expect(find.text('Отвечает другой администратор'), findsOneWidget);
        expect(editor, findsNothing);
        expect(find.text('Взять в работу'), findsNothing);
      }
    });
  }

  testWidgets(
    'filter requests one public preview per ticket, not internal notes',
    (t) async {
      await openSupport(t, 390);
      final previous = fixture.handle;
      addTearDown(() => fixture.handle = previous);
      final calls = <Map<String, String>>[];
      fixture.handle = (req) async {
        if (req.url.pathSegments.last != 'support_tickets') {
          return previous(req);
        }
        calls.add(req.url.queryParameters);
        return _json(req, [
          {
            'id': 'other',
            'subject': 'Вход',
            'status': 'in_progress',
            'assigned_to': 'viewer',
            'support_messages': [
              {'body': 'Заметка сотрудника', 'is_internal': true},
            ],
          },
        ]);
      };
      await _tap(t, find.byTooltip('Фильтр по статусу'));
      await _tap(t, find.text('В работе').last);
      await _tap(t, mine);
      expect(calls.single['status'], 'eq.in_progress');
      expect(calls.single['support_messages.limit'], '1');
      expect(calls.single['support_messages.is_internal'], 'eq.false');
      expect(find.text('Вход'), findsOneWidget);
      expect(find.textContaining('Заметка сотрудника'), findsNothing);
    },
  );

  testWidgets(
    'desktop: slow send does not erase a newer draft or another conversation',
    (t) async {
      await openSupport(t, 1440);
      await _tap(t, mine);
      await _tap(t, login);
      final previous = fixture.handle;
      addTearDown(() => fixture.handle = previous);
      final pending = Completer<http.Response>();
      final sent = <http.Request>[];
      fixture.handle = (req) async {
        if (req.url.pathSegments.last == 'support_messages' &&
            req.method == 'POST') {
          sent.add(req);
          return pending.future;
        }
        return previous(req);
      };
      await t.enterText(editor, 'Первый ответ');
      await t.pump();
      await t.tap(find.byTooltip('Отправить'));
      await t.pump();
      expect(jsonDecode(sent.single.body)['ticket_id'], 'other');
      await t.enterText(editor, 'Новый черновик');
      await _tap(t, casting);
      expect(draft(t), isEmpty);
      await t.enterText(editor, 'Другой диалог');
      pending.complete(_json(sent.single, []));
      await t.pumpAndSettle();
      expect(draft(t), 'Другой диалог');
      await _tap(t, login);
      expect(draft(t), 'Новый черновик');
    },
  );

  http.Response offline(http.Request req) => http.Response.bytes(
    utf8.encode('{"message":"offline","code":"TEST"}'),
    503,
    request: req,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  // A status change that failed used to pass silently: the menu closed and
  // the status stayed as it was, with no word on the screen.
  for (final (label, gone, message) in [
    ('failed', false, 'Не удалось изменить статус. Попробуйте ещё раз.'),
    ('found no ticket', true, 'Обращение уже удалено. Список обновлён.'),
  ]) {
    testWidgets('a status change that $label is reported', (t) async {
      await openSupport(t, 390);
      await _tap(t, mine);
      await _tap(t, login);
      final previous = fixture.handle;
      addTearDown(() => fixture.handle = previous);
      final changes = <http.Request>[];
      fixture.handle = (req) async {
        if (req.url.pathSegments.last == 'support_tickets' &&
            req.method == 'PATCH') {
          changes.add(req);
          return gone ? _json(req, const <Object>[]) : offline(req);
        }
        return previous(req);
      };
      await _tap(t, find.byTooltip('Действия'));
      await _tap(t, find.text('Решено'));
      expect(jsonDecode(changes.single.body)['status'], 'resolved');
      expect(find.text(message), findsOneWidget);
      // A failure leaves the conversation open; a deleted ticket closes it.
      expect(find.byTooltip('Действия'), gone ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('FAQ: the bin asks first, and only a confirmed delete is sent', (
    t,
  ) async {
    await openSupport(t, 390);
    final previous = fixture.handle;
    addTearDown(() => fixture.handle = previous);
    final deletes = <http.Request>[];
    fixture.handle = (req) async {
      if (req.url.pathSegments.last == 'support_faq' &&
          req.method == 'DELETE') {
        deletes.add(req);
        return _json(req, const <Object>[]);
      }
      return previous(req);
    };
    await _tap(t, find.byTooltip('FAQ'));
    await _tap(t, find.byTooltip('Удалить FAQ'));
    expect(find.text('Удалить этот вопрос?'), findsOneWidget);
    expect(deletes, isEmpty);
    await _tap(t, find.text('Отмена'));
    expect(deletes, isEmpty);
    expect(find.text('Как изменить фото?'), findsOneWidget);
    await _tap(t, find.byTooltip('Удалить FAQ'));
    await _tap(t, find.text('Удалить'));
    expect(deletes.single.url.queryParameters['id'], 'eq.faq');
  });

  testWidgets('FAQ: a failed save keeps the typed text and says so', (t) async {
    await openSupport(t, 390);
    final previous = fixture.handle;
    addTearDown(() => fixture.handle = previous);
    var fail = true;
    final saves = <http.Request>[];
    fixture.handle = (req) async {
      if (req.url.pathSegments.last == 'support_faq' && req.method == 'PATCH') {
        saves.add(req);
        return fail ? offline(req) : _json(req, const <Object>[]);
      }
      return previous(req);
    };
    final answer = find.byType(TextField).at(1);
    final problem = find.byKey(const ValueKey('faq-problem'));
    await _tap(t, find.byTooltip('FAQ'));
    await _tap(t, find.text('Как изменить фото?'));
    expect(problem, findsNothing);
    await t.enterText(answer, 'Новый ответ для проверки');
    await _tap(t, find.text('Сохранить'));
    expect(saves, hasLength(1));
    expect(problem, findsOneWidget);
    expect(
      t.widget<TextField>(answer).controller!.text,
      'Новый ответ для проверки',
    );
    fail = false;
    await _tap(t, find.text('Сохранить'));
    expect(saves, hasLength(2));
    expect(jsonDecode(saves.last.body)['answer'], 'Новый ответ для проверки');
    expect(find.text('Сохранить'), findsNothing);
  });

  testWidgets('FAQ: a text that is too short is explained, not ignored', (
    t,
  ) async {
    await openSupport(t, 390);
    await _tap(t, find.byTooltip('FAQ'));
    await _tap(t, find.text('Как изменить фото?'));
    await t.enterText(find.byType(TextField).at(1), 'Да');
    await _tap(t, find.text('Сохранить'));
    expect(
      find.text('Вопрос и ответ должны быть не короче трёх символов.'),
      findsOneWidget,
    );
    expect(find.text('Сохранить'), findsOneWidget);
  });

  // The rows are empty on purpose: the Supabase client decodes an answer of
  // more than 10 000 bytes in another isolate, which the fake clock of a
  // widget test never lets finish. 200 empty rows stay under that size.
  testWidgets('at the limit the inbox says that not everything is loaded', (
    t,
  ) async {
    await openSupport(t, 390);
    final previous = fixture.handle;
    addTearDown(() => fixture.handle = previous);
    fixture.handle = (req) async {
      if (req.url.pathSegments.last != 'support_tickets') return previous(req);
      return _json(req, [
        for (var i = 0; i < 200; i++) const <String, Object>{},
      ]);
    };
    final partial = find.byKey(const ValueKey('inbox-partial'));
    expect(partial, findsNothing);
    await _tap(t, find.byTooltip('Фильтр по статусу'));
    await _tap(t, find.text('В работе').last);
    expect(partial, findsOneWidget);
    expect(
      find.textContaining('Загружено 200 обращений с этим статусом'),
      findsOneWidget,
    );
  });
}
