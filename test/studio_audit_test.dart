import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/auth_providers.dart';

import 'admin_audit_review.dart' show openAudit, setupAudit;

const _invite = 'Приглашение на пробы';
const _change = 'Изменён статус подборки';

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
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
}
