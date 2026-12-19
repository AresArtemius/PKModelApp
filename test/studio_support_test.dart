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
}
