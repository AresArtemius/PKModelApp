import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/features/admin/account_merge_requests_page.dart';

import 'admin_requests_review.dart' show openRequests;
import 'public_account_review.dart' as fixture;

Finder _key(String key) => find.byKey(ValueKey(key));
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

List<http.Request> _decisions({Future<void>? delay}) {
  final old = fixture.handle;
  addTearDown(() => fixture.handle = old);
  final sent = <http.Request>[];
  fixture.handle = (req) async {
    if (req.url.pathSegments.last.startsWith('admin_decide_')) {
      sent.add(req);
      if (delay != null) await delay;
    }
    return old(req);
  };
  return sent;
}

/// The server refuses one decision function with [message]; everything else
/// is answered as before.
void _refuse(String endpoint, String message) {
  final old = fixture.handle;
  addTearDown(() => fixture.handle = old);
  fixture.handle = (req) async {
    if (req.url.pathSegments.last == endpoint) {
      return http.Response(
        jsonEncode({'message': message, 'code': 'P0001'}),
        400,
        request: req,
        headers: {'content-type': 'application/json'},
      );
    }
    return old(req);
  };
}

void main() {
  fixture.setupAccounts();
  final approve = _key('approve-request');
  final reject = _key('reject-request');
  final confirm = _key('confirm-request');
  final second = find.text('Дарья Соколова');

  testWidgets(
    'phone: contacts and note expand, internal role code stays hidden',
    (t) async {
      await openRequests(t, 'roles', 390);
      expect(approve, findsNothing);
      final first = _key('open-status-0');
      await _tap(t, first);
      expect(find.text('studio0@example.invalid'), findsOneWidget);
      expect(find.textContaining('Подбираю актёров'), findsOneWidget);
      await _tap(t, first);
      expect(reject, findsNothing);
      await _tap(t, _key('open-status-1'));
      expect(find.text('studio1@example.invalid'), findsOneWidget);
      expect(find.text('agency'), findsNothing);
      expect(find.text('Комментарий'), findsNothing);
    },
  );

  testWidgets(
    'phone: paging, checking a transfer and cancelling never decide',
    (t) async {
      await openRequests(t, 'merge', 390);
      final sent = _decisions();
      await _tap(t, find.byTooltip('Следующая заявка'));
      expect(find.text('2 из 3'), findsOneWidget);
      expect(second, findsOneWidget);
      await _tap(t, approve);
      for (final text in [
        'Дарья Соколова',
        '+7 000 000-36-21',
        'model1@example.invalid',
        'Прежний аккаунт будет удалён',
      ]) {
        expect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.textContaining(text),
          ),
          findsOneWidget,
        );
      }
      await _tap(t, find.text('Отмена'));
      await _tap(t, find.byTooltip('Предыдущая заявка'));
      expect(find.text('1 из 3'), findsOneWidget);
      expect(sent, isEmpty);
    },
  );

  testWidgets('desktop: list stays in place and selected detail follows it', (
    t,
  ) async {
    await openRequests(t, 'merge', 1440);
    expect(second, findsOneWidget);
    await _tap(t, _key('open-merge-1'));
    expect(second, findsNWidgets(2));
    expect(find.text('+7 000 000-36-21'), findsNWidgets(2));
    expect(approve, findsOneWidget);
  });

  testWidgets(
    'stale dashboard link does not silently select another applicant',
    (t) async {
      await openRequests(t, 'merge', 390, requestId: 'already-done');
      expect(find.text('Заявки больше нет в очереди'), findsOneWidget);
      expect(approve, findsNothing);
      expect(reject, findsNothing);
      await _tap(t, find.text('К остальным заявкам'));
      expect(approve, findsOneWidget);
    },
  );

  testWidgets('a changed phone during confirmation prevents submission', (
    t,
  ) async {
    var phone = '+7 000 000-14-26';
    await openRequests(t, 'merge', 390, phone: () => phone);
    final sent = _decisions();
    final container = ProviderScope.containerOf(
      t.element(find.byType(AccountMergeRequestsPage)),
      listen: false,
    );
    await _tap(t, approve);
    phone = '+7 000 000-14-99';
    container.invalidate(accountMergeRequestsProvider);
    await t.pumpAndSettle();
    await _tap(t, confirm);
    expect(sent, isEmpty);
    expect(find.text(phone), findsOneWidget);
    expect(find.textContaining('Заявка изменилась'), findsOneWidget);
  });

  testWidgets('retry recovers the queue after a failed load', (t) async {
    var fail = true;
    await openRequests(t, 'extra', 390, failLoad: () => fail);
    fail = false;
    await _tap(t, find.text('Повторить'));
    expect(second, findsOneWidget);
    expect(approve, findsNothing);
  });

  testWidgets('a failed decision keeps the same request available for retry', (
    t,
  ) async {
    await openRequests(t, 'extra', 390, requestId: 'extra-1');
    final old = fixture.handle;
    addTearDown(() => fixture.handle = old);
    fixture.handle = (req) async {
      if (req.url.pathSegments.last == 'admin_decide_profile_slot_request') {
        return http.Response(
          '{"message":"Synthetic failure"}',
          403,
          request: req,
          headers: {'content-type': 'application/json'},
        );
      }
      return old(req);
    };
    await _tap(t, approve);
    await _tap(t, confirm);
    expect(find.text('Не удалось обработать запрос.'), findsOneWidget);
    expect(find.textContaining('Synthetic failure'), findsNothing);
    expect(t.widget<FilledButton>(approve).onPressed, isNotNull);
    await _tap(t, approve);
    expect(
      find.descendant(of: find.byType(Dialog), matching: second),
      findsOneWidget,
    );
  });

  testWidgets('large text: both confirmation actions accessible by scrolling', (
    t,
  ) async {
    await openRequests(t, 'merge', 320);
    final sent = _decisions();
    await _tap(t, approve);
    await t.ensureVisible(confirm);
    await t.pumpAndSettle();
    expect(confirm.hitTestable(), findsOneWidget);
    await _tap(t, find.text('Отмена'));
    expect(find.byType(Dialog), findsNothing);
    expect(sent, isEmpty);
  });

  for (final (section, id, endpoint) in [
    ('roles', 'status-1', 'admin_decide_casting_agent_application'),
    ('extra', 'extra-1', 'admin_decide_profile_slot_request'),
    ('merge', 'merge-1', 'admin_decide_account_merge_request'),
  ]) {
    testWidgets(
      '$section: a request someone else already decided says so and reloads',
      (t) async {
        var loads = 0;
        await openRequests(
          t,
          section,
          390,
          requestId: id,
          failLoad: () {
            loads++;
            return false;
          },
        );
        _refuse(endpoint, 'Pending request not found');
        final before = loads;
        await _tap(t, approve);
        await _tap(t, confirm);
        expect(
          find.text('Решение по этой заявке уже принято. Список обновлён.'),
          findsOneWidget,
        );
        expect(find.textContaining('Pending request'), findsNothing);
        expect(find.textContaining('Не удалось'), findsNothing);
        expect(loads, before + 1);
      },
    );
  }

  for (final (answer, shown) in [
    ('Several accounts match this phone', 'найден у нескольких аккаунтов'),
    ('Cannot merge an admin account', 'аккаунту администратора'),
    ('Requested phone is invalid', 'нет номера, по которому можно найти'),
    ('Target account already has another phone', 'другой телефон для входа'),
  ]) {
    testWidgets('merge refused by the server, "$answer": the reason is shown', (
      t,
    ) async {
      await openRequests(t, 'merge', 390, requestId: 'merge-1');
      _refuse('admin_decide_account_merge_request', answer);
      await _tap(t, approve);
      await _tap(t, confirm);
      expect(find.textContaining(shown), findsOneWidget);
      expect(find.textContaining(answer), findsNothing);
      // The request keeps waiting and can be decided again.
      expect(t.widget<FilledButton>(approve).onPressed, isNotNull);
      expect(t.widget<OutlinedButton>(reject).onPressed, isNotNull);
    });
  }

  for (final (section, id, endpoint, yes) in [
    ('roles', 'status-1', 'admin_decide_casting_agent_application', true),
    ('extra', 'extra-1', 'admin_decide_profile_slot_request', true),
    ('merge', 'merge-1', 'admin_decide_account_merge_request', true),
    ('merge', 'merge-1', 'admin_decide_account_merge_request', false),
  ]) {
    testWidgets('$section: send only the selected ID once, approved: $yes', (
      t,
    ) async {
      await openRequests(t, section, 390, requestId: id);
      final gate = Completer<void>();
      final sent = _decisions(delay: gate.future);
      await _tap(t, yes ? approve : reject);
      expect(
        find.descendant(of: find.byType(Dialog), matching: second),
        findsOneWidget,
      );
      expect(sent, isEmpty);
      // The first tap closes the route. Repeat at the same physical position.
      final position = t.getCenter(confirm);
      await t.tap(confirm);
      await t.tapAt(position);
      await t.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(sent.single.url.pathSegments.last, endpoint);
      final params = jsonDecode(sent.single.body) as Map<String, dynamic>;
      expect(
        params[section == 'roles' ? 'p_application_id' : 'p_request_id'],
        id,
      );
      expect(params['p_approved'], yes);
      if (section == 'extra') expect(params['p_slots'], 1);
      expect(t.widget<FilledButton>(approve).onPressed, isNull);
      expect(t.widget<OutlinedButton>(reject).onPressed, isNull);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(sent, hasLength(1));
    });
  }
}
