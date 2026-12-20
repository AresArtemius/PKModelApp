// Standalone Studio review. Uses mountAdmin's local MockClient only.
// No moderation operation is confirmed.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';
import 'admin_review.dart' show mountAdmin;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = String.fromEnvironment(
  'SAFETY_FOLDER',
  defaultValue: 'Admin-Safety-After',
);
const _reports = 'admin_list_reports',
    _blocks = 'admin_list_user_blocks',
    _suspended = 'admin_list_suspensions';
const _fourth = 'Хочу уточнить, кому принадлежат права на кадр.';
const _note =
    'В портфолио используется фото нашей студии. Мы не давали разрешения на размещение снимка и можем предоставить исходник по запросу.';
const _author = 'Александра Кузнецова-Смирнова';

Map<String, Object> _data({
  bool mixed = false,
  bool removed = false,
  bool account = false,
}) {
  final now = DateTime.now().toUtc();
  String ago(int hours) =>
      now.subtract(Duration(hours: hours, minutes: 12)).toIso8601String();
  Map<String, Object> row(
    int i,
    String kind,
    String reason,
    int hours, {
    String status = 'open',
    String note = '',
    bool gone = false,
  }) => {
    'report_id': 'synthetic-$i',
    'report_table': '${kind}_reports',
    'kind': kind,
    'target_id': 'sample-$kind',
    'post_id': kind == 'comment' ? 'sample-thread' : '',
    'reason': reason,
    'note': note,
    'status': status,
    'created_at': ago(hours),
    'reporter_name': [
      'Анна',
      'Лев',
      'Валерия',
      'Алина',
      'Олеся',
      'Артур',
      'Мария',
    ][i],
    'author_id': 'author-$kind',
    'author_name': kind == 'profile' ? _author : 'Михаил Сергеев',
    'author_tag': kind == 'profile' ? 'a.kuznetsova' : 'studio_demo',
    'content_text': switch (kind) {
      'profile' => 'Портфолио · Санкт-Петербург',
      'post' => 'Ищем моделей для съёмки каталога в Москве.',
      'account' => '',
      _ => 'Отправьте портфолио в личные сообщения.',
    },
    'content_removed': gone,
  };
  return {
    _reports: [
      if (!removed) ...[
        row(0, 'profile', 'fake', 2, note: _note),
        row(1, 'profile', 'fake', 8, note: 'Указан другой автор фотографии.'),
        row(2, 'profile', 'spam', 12, status: 'in_review'),
        row(
          3,
          'profile',
          mixed ? 'other' : 'fake',
          27,
          note: _fourth,
          status: mixed ? 'dismissed' : 'open',
        ),
      ],
      row(4, 'comment', 'spam', 23, gone: removed),
      row(5, 'post', 'other', 40, status: 'dismissed'),
      // A report on an account itself: nothing to take down.
      if (account)
        row(6, 'account', 'abuse', 5, note: 'Пишет оскорбления в сообщениях.'),
    ],
    _blocks: [
      {
        'blocker_name': 'Никита Ветров',
        'blocked_name': _author,
        'blocked_id': 'author-profile',
        'blocked_tag': 'a.kuznetsova',
        'created_at': ago(3),
      },
    ],
    _suspended: [
      {
        'user_id': 'author-other',
        'full_name': 'Михаил Александрович Орлов',
        'account_tag': 'm.orlov',
        'email': 'm.orlov@example.invalid',
        'reason': 'Повторная публикация рекламы в комментариях',
        'created_at': ago(20),
      },
    ],
  };
}

Future<void> openSafety(
  WidgetTester t, {
  double width = 390,
  bool dark = false,
  bool en = false,
  bool mixed = false,
  bool removed = false,
  bool account = false,
  bool empty = false,
  String? fail,
  String? report,
  bool Function(String call)? failRequest,
}) async {
  await mountAdmin(
    t,
    report == null
        ? Routes.safetyAdmin
        : '${Routes.safetyAdmin}?report=$report',
    width: width,
    lang: en ? 'en' : 'ru',
    dark: dark,
    safetyCount: removed
        ? 1
        : mixed
        ? 4
        : 5,
    data: _data(mixed: mixed, removed: removed, account: account),
    empty: empty,
    failRequest: failRequest ?? (call) => call == fail,
  );
}

Future<void> _tap(WidgetTester t, String label) async {
  final f = find.text(label).first;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _record(WidgetTester t, String name) async {
  await t.pumpAndSettle();
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('feed-review')),
  );
  final image = await screen.toImage();
  try {
    await expectLater(image, matchesGoldenFile('$_dir/$_folder/$name.png'));
  } finally {
    image.dispose();
  }
}

// Keep the first cause of each layout failure but still capture the settled UI.
void _review(String name, WidgetTesterCallback check) {
  testWidgets(name, (t) async {
    final previous = FlutterError.onError;
    final failures = <String>{};
    FlutterError.onError = (error) {
      final title = error.exceptionAsString().split('\n').first;
      if (failures.isEmpty ||
          title.contains('overflowed') ||
          title.contains('unbounded height')) {
        failures.add(title);
      }
    };
    try {
      await check(t);
    } finally {
      FlutterError.onError = previous;
    }
    if (failures.isNotEmpty) fail('$name: ${failures.join('; ')}');
  });
}

void main() {
  fixture.setupAccounts();
  for (final (width, dark, en) in [
    (320, true, false),
    (390, false, false),
    (390, true, false),
    (768, false, true),
    (1440, true, false),
  ]) {
    final suffix = '$width-${en ? "en" : "ru"}-${dark ? "dark" : "light"}';
    for (final (section, tab, check) in [
      ('queue', '', en ? '4 reports' : '4 жалобы'),
      (
        'done',
        en ? 'Resolved' : 'Решённые',
        en ? 'No violation' : 'Нарушения нет',
      ),
      ('blocks', en ? 'Blocks' : 'Блокировки', 'Никита Ветров'),
      ('suspended', en ? 'Blocks' : 'Блокировки', 'Михаил Александрович Орлов'),
    ]) {
      _review('$section-$suffix', (t) async {
        await openSafety(t, width: width.toDouble(), dark: dark, en: en);
        if (tab.isNotEmpty) await _tap(t, tab);
        if (section == 'suspended' && width < 900) {
          final lift = find.text(en ? 'Lift suspension' : 'Разблокировать');
          await t.scrollUntilVisible(
            lift,
            180,
            scrollable: find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await t.pumpAndSettle();
          expect(lift.hitTestable(), findsOneWidget);
        }
        await _record(t, '$section-$suffix');
        expect(find.textContaining(check), findsWidgets);
        if (section == 'queue') {
          if (width < 900) await _tap(t, en ? 'Review' : 'Разобрать');
          await _record(t, 'details-$suffix');
          expect(find.textContaining(_fourth), findsWidgets);
          await _tap(t, en ? 'All reports · 4' : 'Все обращения · 4');
          await _record(t, 'expanded-$suffix');
          expect(find.text('Анна'), findsOneWidget);
          await _tap(t, en ? 'Review decision' : 'Перейти к решению');
          await _record(t, 'decision-$suffix');
          await _tap(t, en ? 'Back' : 'Назад');
        }
      });
    }
  }
  for (final (source, tab, emptyMessage) in [
    (_reports, '', 'Новых жалоб нет'),
    (_blocks, 'Блокировки', 'Пользователи пока никого не блокировали'),
    (_suspended, 'Блокировки', 'Заблокированных аккаунтов нет'),
  ]) {
    for (final error in [true, false]) {
      final label = '$source-${error ? "503" : "empty"}';
      _review(label, (t) async {
        await openSafety(t, empty: !error, fail: error ? source : null);
        if (tab.isNotEmpty) await _tap(t, tab);
        await _record(t, label);
        expect(
          find.textContaining(emptyMessage),
          error ? findsNothing : findsWidgets,
        );
      });
    }
  }
  _review('open case: reviewer can inspect all four reports', (t) async {
    await openSafety(t);
    await _tap(t, 'Разобрать');
    await _tap(t, 'Все обращения · 4');
    for (final name in ['Анна', 'Лев', 'Валерия', 'Алина']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(
      find.textContaining(_fourth),
      findsWidgets,
      reason: 'Fourth note not shown in the case',
    );
  });
  _review('open case: long note visible in full', (t) async {
    await openSafety(t);
    await _tap(t, 'Разобрать');
    await _tap(t, 'Все обращения · 4');
    expect(find.text('Анна'), findsOneWidget);
    final text = find.textContaining(_note);
    expect(text, findsOneWidget);
    expect(
      t.renderObject<RenderParagraph>(text).didExceedMaxLines,
      isFalse,
      reason: 'Truncated note',
    );
  });
  _review('the pending count excludes previous decisions on this profile', (
    t,
  ) async {
    await openSafety(t, mixed: true);
    await _record(t, 'mixed');
    expect(find.textContaining('3 жалобы'), findsOneWidget);
  });
  _review('closing a removed comment should not ask for removal again', (
    t,
  ) async {
    await openSafety(t, removed: true);
    await _tap(t, 'Разобрать');
    await _tap(t, 'Перейти к решению');
    await _tap(t, 'Закрыть жалобы');
    await _record(t, 'removed-comment');
    final title = find.text('Удалить комментарий?').evaluate().isNotEmpty;
    await _tap(t, 'Отмена');
    expect(title, isFalse);
  });
  _review('cancel unpublish leaves the case intact', (t) async {
    await openSafety(t);
    await _tap(t, 'Разобрать');
    await _tap(t, 'Перейти к решению');
    await _tap(t, 'Снять анкету');
    await _record(t, 'confirm-profile');
    await _tap(t, 'Отмена');
    expect(find.textContaining('4 жалобы'), findsOneWidget);
  });
}
