import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/features/admin/safety_admin_page.dart';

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
