import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/auth_providers.dart';

import 'admin_audit_review.dart' show openAudit, setupAudit;
import 'public_account_review.dart' as fixture;

const _invite = 'Приглашение на пробы';
const _change = 'Изменён статус подборки';

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

http.Response _answer(http.Request req, String body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(body),
      status,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Opens the log, selects one entry of each log and confirms the deletion.
/// [answers] maps a table to the rows the server reports as deleted; a table
/// that is absent answers 503. Returns the delete requests that were sent.
Future<List<String>> _deleteOneOfEach(
  WidgetTester t,
  Map<String, String> answers, {
  List<String>? reads,
}) async {
  await openAudit(t, reads: reads);
  // The review fixture refuses every write, so the DELETE requests are
  // answered here, before they reach it.
  final old = fixture.handle;
  addTearDown(() => fixture.handle = old);
  final deletes = <String>[];
  fixture.handle = (req) async {
    if (req.method != 'DELETE') return old(req);
    final table = req.url.pathSegments.last;
    deletes.add('$table ${req.url.queryParameters['id']}');
    final rows = answers[table];
    return rows == null
        ? _answer(req, '{"message":"offline","code":"TEST"}', 503)
        : _answer(req, rows);
  };
  await tap(t, find.text('Выбрать'));
  await tap(t, find.text(_invite));
  await tap(t, find.text(_change));
  expect(find.text('Выбрано: 2'), findsOneWidget);
  await tap(t, find.byTooltip('Действия'));
  await tap(t, find.text('Удалить выбранные'));
  expect(find.text('Удалить выбранные?'), findsOneWidget);
  await tap(t, find.widgetWithText(TextButton, 'Удалить'));
  return deletes;
}

void main() {
  setupAudit();
  testWidgets('Denied role never reads the journal or builds CSV', (t) async {
    final reads = <String>[];
    await openAudit(t, admin: false, reads: reads);
    expect(reads, isEmpty);
    expect(find.byTooltip('Скопировать CSV'), findsNothing);
    expect(find.text('Только для админа'), findsOneWidget);
  });

  for (final sheet in [true, false]) {
    testWidgets(
      'Sign out closes ${sheet ? 'details' : 'CSV confirmation'} and forgets the rows',
      (t) async {
        final viewer = StateProvider<String?>((ref) => 'viewer');
        final reads = <String>[];
        await openAudit(
          t,
          reads: reads,
          viewerOverride: currentUserIdProvider.overrideWith(
            (ref) => ref.watch(viewer),
          ),
        );
        final container = ProviderScope.containerOf(
          t.element(find.text(_change)),
          listen: false,
        );
        await tap(
          t,
          sheet ? find.text(_change) : find.byTooltip('Скопировать CSV'),
        );
        expect(find.text(sheet ? 'Стало' : 'Скопировать CSV?'), findsOneWidget);
        container.read(viewer.notifier).state = null;
        await t.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text(_invite), findsNothing);
        expect(reads, hasLength(2));
      },
    );
  }
  testWidgets('Unavailable source does not hide the rest and can recover', (
    t,
  ) async {
    await openAudit(t, offline: 'admin_action_logs', failOnce: true);
    expect(find.text(_change), findsNothing);
    expect(find.text(_invite), findsOneWidget);
    await tap(t, find.text('Повторить'));
    expect(find.text(_change), findsOneWidget);
    expect(find.text('Повторить'), findsNothing);
  });

  testWidgets(
    'Localized search and sheet preserve the query, clearing search drops selection',
    (t) async {
      await openAudit(t);
      final field = find.byType(TextField).first;
      await t.enterText(field, 'прочитано');
      await t.pumpAndSettle();
      expect(find.text(_change), findsNothing);
      await tap(t, find.text(_invite));
      expect(find.text('Доставлено'), findsOneWidget);
      expect(find.text('Отправлено'), findsNothing);
      await tap(t, find.text('Журнал'));
      expect(t.widget<TextField>(field).controller!.text, 'прочитано');
      await tap(t, find.text('Выбрать'));
      await tap(t, find.text(_invite));
      expect(find.text('Выбрано: 1'), findsOneWidget);
      await t.enterText(field, '');
      await t.pumpAndSettle();
      expect(find.text('Выбрано: 0'), findsOneWidget);
      expect(find.text(_change), findsOneWidget);
    },
  );
  testWidgets(
    'Desktop shows a transition without delivery fields or raw codes',
    (t) async {
      await openAudit(t, width: 1120, en: true);
      await tap(t, find.text(_change));
      expect(find.text('Before'), findsOneWidget);
      expect(find.text('Sent to client'), findsOneWidget);
      expect(find.text('Viewed by client'), findsWidgets);
      expect(find.text('Delivered'), findsNothing);
      expect(find.text('client_viewed'), findsNothing);
      await tap(t, find.text('Technical details'));
      expect(find.text('client_viewed'), findsOneWidget);
    },
  );
  testWidgets(
    'No invented receipt or time for undated, failed or unknown entries',
    (t) async {
      await openAudit(
        t,
        profileRows: [
          {
            'id': 'p3',
            'action_type': 'message',
            'title': 'Черновое сообщение',
            'status': 'failed',
          },
          {'id': 'p4', 'title': 'Старое событие', 'status': 'legacy_unknown'},
        ],
      );
      expect(find.text('БЕЗ ДАТЫ'), findsOneWidget);
      expect(find.text('Другой статус'), findsOneWidget);
      await tap(t, find.text('Черновое сообщение'));
      for (final name in ['Доставлено', 'Отправлено', 'Прочитано', 'Создано']) {
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text(name),
          ),
          findsNothing,
        );
      }
    },
  );
  testWidgets(
    'No successful log source does not look like a real empty result',
    (t) async {
      await openAudit(
        t,
        offline: 'admin_action_logs',
        unavailable: 'profile_action_logs',
      );
      expect(find.text('Повторить'), findsOneWidget);
      expect(find.text('Записей пока нет'), findsNothing);
      expect(find.byTooltip('Скопировать CSV'), findsNothing);
    },
  );

  testWidgets(
    'Selected entries are deleted from both logs and the log is read again',
    (t) async {
      final reads = <String>[];
      final deletes = await _deleteOneOfEach(t, {
        'profile_action_logs': '[{"id":"p1"}]',
        'admin_action_logs': '[{"id":"a1"}]',
      }, reads: reads);
      expect(deletes, hasLength(2));
      expect(deletes.first, startsWith('profile_action_logs'));
      expect(deletes.first, contains('p1'));
      expect(deletes.last, startsWith('admin_action_logs'));
      expect(deletes.last, contains('a1'));
      expect(find.text('Выбранные записи удалены'), findsOneWidget);
      // Selection mode is left and both sources are read once more.
      expect(find.text('Выбрано: 2'), findsNothing);
      expect(reads, hasLength(4));
    },
  );

  testWidgets(
    'A failure of the second log says how many entries were really deleted',
    (t) async {
      final reads = <String>[];
      final deletes = await _deleteOneOfEach(t, {
        'profile_action_logs': '[{"id":"p1"}]',
      }, reads: reads);
      expect(deletes, hasLength(2));
      expect(
        find.text('Удалено 1 из 2. Остальные удалить не удалось.'),
        findsOneWidget,
      );
      expect(find.text('Выбранные записи удалены'), findsNothing);
      expect(reads, hasLength(4));
    },
  );

  testWidgets(
    'An answer without deleted rows is not reported as a deletion',
    (t) async {
      final deletes = await _deleteOneOfEach(t, {
        'profile_action_logs': '[]',
        'admin_action_logs': '[]',
      });
      expect(deletes, hasLength(2));
      expect(find.text('Не удалось удалить выбранные записи.'), findsOneWidget);
      expect(find.text('Выбранные записи удалены'), findsNothing);
    },
  );

  testWidgets(
    'A failure of the first log stops before the second one is touched',
    (t) async {
      final reads = <String>[];
      final deletes = await _deleteOneOfEach(t, {
        'admin_action_logs': '[{"id":"a1"}]',
      }, reads: reads);
      expect(deletes, hasLength(1));
      expect(deletes.single, startsWith('profile_action_logs'));
      expect(find.text('Не удалось удалить выбранные записи.'), findsOneWidget);
      expect(reads, hasLength(4));
    },
  );
}
