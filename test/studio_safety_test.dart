import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/admin/safety_admin_page.dart';

import 'admin_review.dart' show mountAdmin;
import 'admin_safety_review.dart' show openSafety;
import 'public_account_review.dart' as fixture;

Finder _key(String key) => find.byKey(ValueKey(key));
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

List<http.Request> _operations({Future<void>? delay}) {
  final old = fixture.handle;
  addTearDown(() => fixture.handle = old);
  final sent = <http.Request>[];
  fixture.handle = (req) async {
    if (const {
          'admin_resolve_reports',
          'admin_unsuspend_user',
          'admin_suspend_user',
        }.contains(req.url.pathSegments.last) ||
        req.method == 'DELETE') {
      sent.add(req);
      if (delay != null) await delay;
    }
    return old(req);
  };
  return sent;
}

http.Response _json(http.Request req, String body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(body),
      status,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// One report on the sample profile, [hours] old, from [reporter].
Map<String, Object> _report(String id, String reporter, int hours) => {
  'report_id': id,
  'report_table': 'profile_reports',
  'kind': 'profile',
  'target_id': 'sample-profile',
  'post_id': '',
  'reason': 'fake',
  'note': '',
  'status': 'open',
  'created_at': DateTime.now()
      .toUtc()
      .subtract(Duration(hours: hours, minutes: 12))
      .toIso8601String(),
  'reporter_name': reporter,
  'author_id': 'author-profile',
  'author_name': 'Александра',
  'author_tag': 'a.kuznetsova',
  'content_text': 'Портфолио · Санкт-Петербург',
  'content_removed': false,
};

void main() {
  fixture.setupAccounts();
  final profile = _key('case-profile-sample-profile');
  final comment = _key('case-comment-sample-comment');
  final choose = _key('choose-decision');
  final confirm = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(FilledButton),
  );

  testWidgets(
    'phone: urgent case first, expand notes, browse and return without a decision',
    (t) async {
      await openSafety(t);
      final sent = _operations();
      expect(find.text('2 дела · 5 жалоб'), findsOneWidget);
      expect(t.getTopLeft(profile).dy, lessThan(t.getTopLeft(comment).dy));
      await _tap(t, profile);
      expect(find.text('Алина'), findsOneWidget);
      expect(find.text('Анна'), findsNothing);
      await _tap(t, _key('all-notes'));
      for (final name in ['Анна', 'Лев', 'Валерия', 'Алина']) {
        expect(find.text(name), findsOneWidget);
      }
      await _tap(t, find.byTooltip('Следующее дело'));
      expect(find.text('2 из 2'), findsOneWidget);
      expect(find.text('Олеся'), findsOneWidget);
      expect(find.text('Анна'), findsNothing);
      await _tap(t, find.text('К списку'));
      expect(profile, findsOneWidget);
      expect(choose, findsNothing);
      expect(sent, isEmpty);
    },
  );

  testWidgets('a resolved report never joins a new case on the same material', (
    t,
  ) async {
    await openSafety(t, mixed: true);
    expect(find.text('2 дела · 4 жалобы'), findsOneWidget);
    expect(find.text('Анкета · 3 жалобы'), findsOneWidget);
    await _tap(t, profile);
    expect(find.text('Алина'), findsNothing);
    await _tap(t, find.text('К списку'));
    await _tap(t, _key('safety-done'));
    expect(find.text('2 дела · 2 жалобы'), findsOneWidget);
    await _tap(t, profile);
    expect(find.text('Алина'), findsOneWidget);
    expect(choose, findsNothing);
  });

  testWidgets('desktop: switching cases keeps the queue on the left', (
    t,
  ) async {
    await openSafety(t, width: 1100);
    expect(find.text('Алина'), findsOneWidget);
    await _tap(t, comment);
    expect(find.text('Алина'), findsNothing);
    expect(
      t.getTopLeft(profile).dx,
      lessThan(t.getTopLeft(find.text('Олеся')).dx),
    );
  });

  for (final report in ['gone', 'synthetic-1']) {
    testWidgets('dashboard: only open the requested report ($report)', (
      t,
    ) async {
      await openSafety(t, report: report);
      if (report == 'gone') {
        expect(find.text('Жалоба больше не в этом списке'), findsOneWidget);
        expect(choose, findsNothing);
        await _tap(t, find.text('К списку'));
        expect(profile, findsOneWidget);
      } else {
        expect(find.text('Алина'), findsOneWidget);
        expect(choose, findsOneWidget);
      }
    });
  }

  // ACC-10: a report on an account is a case of its own. The decision goes
  // to the account; there is nothing to take down, so the middle choice
  // closes the reports as reviewed.
  for (final (decision, question) in [
    ('dismiss', 'Нарушения нет?'),
    ('remove', 'Закрыть как рассмотренные?'),
    ('remove_and_suspend', 'Заблокировать аккаунт?'),
  ]) {
    testWidgets('account report: $decision is sent for the account', (
      t,
    ) async {
      await openSafety(t, account: true);
      final sent = _operations();
      await _tap(t, _key('case-account-sample-account'));
      expect(find.text('Открыть аккаунт'), findsOneWidget);
      expect(find.text('Открыть пост'), findsNothing);
      expect(find.text('Аккаунт автора'), findsNothing);
      await _tap(t, choose);
      await _tap(t, _key('decision-$decision'));
      expect(find.text(question), findsOneWidget);
      expect(sent, isEmpty);
      await _tap(t, confirm);
      expect(sent.single.url.pathSegments.last, 'admin_resolve_reports');
      expect(jsonDecode(sent.single.body), {
        'p_kind': 'account',
        'p_target_id': 'sample-account',
        'p_decision': decision,
        'p_note': '',
      });
    });
  }

  testWidgets('cancel keeps the material and author intact', (t) async {
    await openSafety(t, report: 'synthetic-1');
    final sent = _operations();
    await _tap(t, choose);
    await _tap(t, _key('decision-remove_and_suspend'));
    expect(find.text('Снять анкету и заблокировать автора?'), findsOneWidget);
    await _tap(t, find.text('Отмена'));
    expect(choose, findsOneWidget);
    expect(sent, isEmpty);
  });

  for (final decision in ['dismiss', 'remove', 'remove_and_suspend']) {
    testWidgets('confirm $decision once for the exact target', (t) async {
      await openSafety(t, report: 'synthetic-1');
      final gate = Completer<void>();
      final sent = _operations(delay: gate.future);
      await _tap(t, choose);
      await _tap(t, _key('decision-$decision'));
      expect(sent, isEmpty);
      final pos = t.getCenter(confirm);
      await t.tapAt(pos);
      await t.tapAt(pos);
      await t.pumpAndSettle();
      expect(sent.single.url.pathSegments.last, 'admin_resolve_reports');
      expect(jsonDecode(sent.single.body), {
        'p_kind': 'profile',
        'p_target_id': 'sample-profile',
        'p_decision': decision,
        'p_note': '',
      });
      expect(t.widget<FilledButton>(choose).onPressed, isNull);
      gate.complete();
      await t.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(profile, findsOneWidget);
      expect(choose, findsNothing);
    });
  }

  testWidgets('a refresh invalidates the currently displayed confirmation', (
    t,
  ) async {
    await openSafety(t, report: 'synthetic-1');
    final sent = _operations();
    final container = ProviderScope.containerOf(
      t.element(find.byType(SafetyAdminPage)),
      listen: false,
    );
    await _tap(t, choose);
    await _tap(t, _key('decision-remove'));
    container.invalidate(moderationReportsProvider);
    await t.pumpAndSettle();
    await _tap(t, confirm);
    expect(sent, isEmpty);
    expect(find.textContaining('Данные изменились'), findsOneWidget);
  });

  testWidgets(
    'a minute tick leaves a confirmation valid, a failed decision leaves the same case open',
    (t) async {
      await openSafety(
        t,
        report: 'synthetic-1',
        failRequest: (call) => call == 'admin_resolve_reports',
      );
      final sent = _operations();
      await _tap(t, choose);
      await _tap(t, _key('decision-dismiss'));
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      await _tap(t, confirm);
      expect(sent, hasLength(1));
      expect(find.text('Алина'), findsOneWidget);
      expect(t.widget<FilledButton>(choose).onPressed, isNotNull);
    },
  );

  for (final (label, rpc, target) in [
    ('Ограничить вход в приложение', 'admin_suspend_user', 'author-profile'),
    ('Разблокировать', 'admin_unsuspend_user', 'author-other'),
  ]) {
    testWidgets(
      'block controls: $rpc requires confirmation and only affects the selected account',
      (t) async {
        await openSafety(t);
        final sent = _operations();
        await _tap(t, _key('safety-blocks'));
        await _tap(t, find.text(label));
        await _tap(t, find.text('Отмена'));
        expect(sent, isEmpty);
        await _tap(t, find.text(label));
        await _tap(t, confirm);
        expect(sent.single.url.pathSegments.last, rpc);
        expect(jsonDecode(sent.single.body)['p_user_id'], target);
      },
    );
  }

  // The server may send the reports that wait for a decision oldest first.
  // The case reads the same either way: the oldest report opens it, the
  // newest closes the list.
  testWidgets('a case reads the same whatever order the server sent it in', (
    t,
  ) async {
    await mountAdmin(
      t,
      Routes.safetyAdmin,
      safetyCount: 3,
      data: {
        'admin_list_reports': [
          _report('r-old', 'Старая', 30),
          _report('r-mid', 'Средняя', 10),
          _report('r-new', 'Новая', 1),
        ],
      },
    );
    await _tap(t, profile);
    expect(find.text('Старая'), findsOneWidget);
    expect(find.text('Новая'), findsNothing);
    await _tap(t, _key('all-notes'));
    final old = t.getTopLeft(find.text('Старая')).dy;
    final mid = t.getTopLeft(find.text('Средняя')).dy;
    final fresh = t.getTopLeft(find.text('Новая')).dy;
    expect(old, lessThan(mid));
    expect(mid, lessThan(fresh));
  });

  // The rows are empty on purpose. The Supabase client decodes an answer of
  // more than 10 000 bytes in another isolate, and the fake clock of a widget
  // test never lets that finish: the page would stay loading. 500 empty rows
  // stay under that size and still reach the limit; they make one case with
  // no kind and no target.
  testWidgets('at the limit the moderator is told that not everything is '
      'loaded', (t) async {
    await mountAdmin(
      t,
      Routes.safetyAdmin,
      safetyCount: 500,
      data: {
        'admin_list_reports': [
          for (var i = 0; i < 500; i++) const <String, Object>{},
        ],
      },
    );
    expect(find.text('1 дело · 500 жалоб'), findsOneWidget);
    expect(
      find.textContaining('Загружено 500 жалоб, это не все'),
      findsOneWidget,
    );
    await _tap(t, _key('case--'));
    expect(find.textContaining('Список может быть неполным'), findsOneWidget);
  });

  // Two moderators, one case: the server answers 0 to the second decision
  // and changes nothing. The app says so instead of "done".
  testWidgets('a decision that found nothing left to decide is not reported '
      'as done', (t) async {
    await openSafety(t, report: 'synthetic-1');
    final old = fixture.handle;
    addTearDown(() => fixture.handle = old);
    final calls = <String>[];
    fixture.handle = (req) async {
      final call = req.url.pathSegments.last;
      calls.add(call);
      if (call == 'admin_resolve_reports') return _json(req, '0');
      return old(req);
    };
    await _tap(t, choose);
    await _tap(t, _key('decision-dismiss'));
    await _tap(t, confirm);
    expect(calls.where((c) => c == 'admin_resolve_reports'), hasLength(1));
    expect(
      find.text('Решение по этому делу уже принято. Список обновлён.'),
      findsOneWidget,
    );
    expect(find.textContaining('Жалобы закрыты'), findsNothing);
    expect(calls, isNot(contains('admin_action_logs')));
    // The list was asked again and is shown instead of the stale case.
    expect(calls, contains('admin_list_reports'));
    expect(choose, findsNothing);
    expect(profile, findsOneWidget);
  });

  Future<void> deleteReports(WidgetTester t) async {
    await _tap(
      t,
      find.descendant(
        of: find.byType(SafetyAdminPage),
        matching: find.byTooltip('Ещё'),
      ),
    );
    await _tap(t, find.text('Удалить жалобы (тест или ошибка)'));
    expect(find.text('Удалить жалобы?'), findsOneWidget);
    await _tap(t, confirm);
  }

  // The rows are deleted one by one. A failure in the middle used to look
  // like a failure of the whole action, with the list left as it was.
  testWidgets('deleting reports: a failure in the middle is reported as a '
      'part, and the list is reloaded', (t) async {
    await openSafety(t, report: 'synthetic-1');
    final old = fixture.handle;
    addTearDown(() => fixture.handle = old);
    var deletes = 0, lists = 0;
    fixture.handle = (req) async {
      if (req.url.pathSegments.last == 'admin_list_reports') lists++;
      if (req.method == 'DELETE') {
        deletes++;
        return deletes < 3
            ? _json(req, '[{"id":"x"}]')
            : _json(req, '{"message":"offline","code":"TEST"}', 503);
      }
      return old(req);
    };
    await deleteReports(t);
    expect(deletes, 3);
    expect(
      find.textContaining('Удалено 2 из 4. Остальные удалить не удалось'),
      findsOneWidget,
    );
    expect(lists, greaterThan(0));
    expect(choose, findsNothing);
  });

  for (final stillThere in [true, false]) {
    testWidgets('deleting reports: a row that was not deleted is '
        '${stillThere ? "a missing right" : "already gone"}', (t) async {
      await openSafety(t, report: 'synthetic-1');
      final old = fixture.handle;
      addTearDown(() => fixture.handle = old);
      var deletes = 0;
      fixture.handle = (req) async {
        if (req.url.pathSegments.last == 'profile_reports') {
          if (req.method == 'DELETE') {
            deletes++;
            return _json(req, '[]');
          }
          if (req.method == 'GET') {
            return _json(req, stillThere ? '[{"id":"x"}]' : '[]');
          }
        }
        return old(req);
      };
      await deleteReports(t);
      if (stillThere) {
        // Told in plain words after the first row; nothing else is tried.
        expect(deletes, 1);
        expect(
          find.textContaining('у этого аккаунта нет права удалять жалобы'),
          findsOneWidget,
        );
        expect(find.text('Жалобы удалены'), findsNothing);
      } else {
        // Another moderator has deleted them: the aim is reached.
        expect(deletes, 4);
        expect(find.text('Жалобы удалены'), findsOneWidget);
      }
    });
  }

  testWidgets('retrying a failed load of reports shows progress, not the old '
      'failure', (t) async {
    var fail = true;
    await openSafety(
      t,
      failRequest: (call) => fail && call == 'admin_list_reports',
    );
    expect(find.text('Не удалось загрузить жалобы'), findsOneWidget);
    fail = false;
    final gate = Completer<void>();
    final old = fixture.handle;
    addTearDown(() => fixture.handle = old);
    fixture.handle = (req) async {
      if (req.url.pathSegments.last == 'admin_list_reports') await gate.future;
      return old(req);
    };
    final retry = find.text('Повторить');
    await t.ensureVisible(retry);
    await t.pumpAndSettle();
    await t.tap(retry);
    await t.pump();
    await t.pump();
    expect(find.text('Не удалось загрузить жалобы'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    gate.complete();
    await t.pumpAndSettle();
    expect(profile, findsOneWidget);
  });

  testWidgets(
    'retry personal blocks without losing administrative restrictions',
    (t) async {
      var fail = true;
      await openSafety(
        t,
        failRequest: (call) => fail && call == 'admin_list_user_blocks',
      );
      await _tap(t, _key('safety-blocks'));
      expect(find.text('Михаил Александрович Орлов'), findsOneWidget);
      expect(find.text('Никита Ветров'), findsNothing);
      fail = false;
      await _tap(t, find.text('Повторить'));
      expect(find.text('Никита Ветров'), findsOneWidget);
      expect(find.text('Михаил Александрович Орлов'), findsOneWidget);
    },
  );
}
