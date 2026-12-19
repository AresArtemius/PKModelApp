// Standalone inspection, not part of the default test suite.
// The only transport is fixture.sb's MockClient. Never confirm any action.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/admin/selection_admin_page.dart';
import 'package:modelapp/features/admin/selection_casting_page.dart';
import 'package:modelapp/features/admin/selection_project_page.dart';
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = String.fromEnvironment(
  'SELECTION_FOLDER',
  defaultValue: 'Admin-Selection-After',
);
const _desk = Routes.adminSelection;
const _responses = '$_desk/campaign';
const _project = '${Routes.adminSelectionProject}/book';
const _title = 'Весенняя кампания · съёмка для каталога';
const _bookTitle = 'Весенняя кампания · финальный состав';
const _name = 'Александра Кузнецова-Смирнова';
const _note =
    'Согласовать с агентом доступность на обе съёмочные даты до отправки клиенту.';
const _statuses = [
  'submitted',
  'shortlist',
  'approved',
  'reserve',
  'callback',
  'invited',
  'viewed',
  'rejected',
];
const _names = [
  _name,
  'Вера Орлова',
  'Марк Волков',
  'Анна Левина',
  'Ева Смирнова',
  'Борис Морозов',
  'Алиса Белова',
  'Иван Мельников',
];

Map<String, Object> _profile(int i) => {
  'id': 'demo-$i',
  'full_name': _names[i],
  'city': 'Санкт-Петербург',
  'age': 22 + i,
  'height': 174 + i,
  'photo_urls': <String>[],
};

Future<void> openSelection(
  WidgetTester t,
  String path, {
  double width = 390,
  bool dark = false,
  bool en = false,
  bool empty = false,
  String? failure,
  int failureStatus = 503,
  Map<String, Object> failureBody = const {
    'code': 'TEST',
    'message': 'offline',
  },
  Completer<void>? wait,
  bool many = false,
  bool mixedFeedback = false,
  bool sameId = false,
}) async {
  final writes = <String>[];
  addTearDown(() => expect(writes, isEmpty));
  final casting = {
    'id': 'campaign',
    'title': _title,
    'created_at': '2026-12-16T12:00:00Z',
  };
  final book = {
    'id': sameId ? 'campaign' : 'book',
    'title': _bookTitle,
    'status': 'client_viewed',
    'created_at': '2026-12-15T12:00:00Z',
  };
  await mountFeed(
    t,
    path: path,
    admin: true,
    width: width,
    lang: en ? 'en' : 'ru',
    dark: dark,
    scale: width == 320 ? 1.5 : 1,
    settle: wait == null,
    shellRoutes: [
      GoRoute(path: _desk, builder: (_, _) => const SelectionAdminPage()),
      GoRoute(
        path: '$_desk/:id',
        builder: (_, state) =>
            SelectionCastingPage(castingId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '${Routes.adminSelectionProject}/:id',
        builder: (_, state) =>
            SelectionProjectPage(selectionId: state.pathParameters['id']!),
      ),
    ],
    mockHandler: (req) async {
      final name = req.url.pathSegments.last;
      if (req.method != 'GET' &&
          !(req.method == 'POST' &&
              const {
                'current_user_is_support_staff',
                'support_unread_counts',
                'admin_casting_response_counts',
                'admin_selection_item_counts',
              }.contains(name))) {
        writes.add(name);
        return http.Response('{}', 403, request: req);
      }
      final single = req.url.queryParameters.containsKey('id');
      if (name == 'castings' && wait != null) await wait.future;
      final data = switch (name) {
        'current_user_is_support_staff' => true,
        'admin_casting_response_counts' => [
          {'casting_id': 'campaign', 'response_count': 8},
          {'casting_id': 'winter', 'response_count': 2},
        ],
        'admin_selection_item_counts' => [
          {'selection_id': 'book', 'item_count': 3},
          {'selection_id': 'studio', 'item_count': 0},
        ],
        'castings' => [
          if (!empty) ...[
            casting,
            if (!single)
              {
                'id': 'winter',
                'title': 'Зимний лукбук',
                'created_at': many
                    ? '2026-12-17T10:00:00Z'
                    : '2026-12-13T10:00:00Z',
              },
            if (!single && many)
              for (int i = 1; i <= 78; i++)
                {
                  'id': 'other-$i',
                  'title': 'Кастинг $i',
                  'created_at': '2026-12-17T10:00:00Z',
                },
          ],
        ],
        'selections' => [
          if (single)
            {
              ...book,
              'is_public': true,
              'location': 'Москва',
              'project_dates': '21–22 января',
              'brand_name': 'FORMA',
            }
          else if (!empty) ...[
            book,
            {
              'id': 'studio',
              'title': 'Студийные портреты',
              'status': 'draft',
              'created_at': '2026-12-10T12:00:00Z',
            },
          ],
        ],
        // Client and budget live apart from the selection row and are read
        // only by the cabinet.
        'selection_private_details' => [
          if (!empty) {'client_name': 'Клиент ФОРМА', 'budget': ''},
        ],
        'casting_responses' => [
          if (!empty)
            for (int i = 0; i < _statuses.length; i++)
              {
                'profile': _profile(i),
                'status': _statuses[i],
                'casting_role': i == 0 ? 'Главная роль' : 'Модель',
                'admin_note': i == 0 ? _note : '',
              },
        ],
        'selection_items' => [
          if (!empty)
            for (int i = 0; i < 3; i++) {'profile': _profile(i)},
        ],
        'selection_client_feedback' => [
          if (!empty)
            {
              'profile_id': 'demo-0',
              'client_key': 'test',
              'vote': 'reserve',
              'comment': 'Подходит на вторую дату.',
            },
          if (mixedFeedback)
            {
              'profile_id': 'demo-0',
              'client_key': 'test2',
              'vote': 'selected',
              'comment': 'Связаться с агентом.',
            },
        ],
        _ => [],
      };
      return http.Response.bytes(
        utf8.encode(
          jsonEncode(
            name == failure ? failureBody : data,
          ),
        ),
        name == failure ? failureStatus : 200,
        request: req,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    },
  );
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
    (390, false, false),
    (390, true, false),
    (320, true, false),
    (768, false, true),
    (1024, false, false),
    (1440, true, false),
  ]) {
    final suffix = '$width-${en ? "en" : "ru"}-${dark ? "dark" : "light"}';
    for (final (id, path, expected) in [
      ('desk', _desk, _title),
      ('casting', _responses, _name),
      ('selection', _project, _name),
    ]) {
      _review('$id-$suffix', (t) async {
        await openSelection(
          t,
          path,
          width: width.toDouble(),
          en: en,
          dark: dark,
        );
        await _record(t, '$id-$suffix');
        expect(find.text(expected), findsWidgets);
      });
    }
  }
  for (final (id, path, source) in [
    ('desk', _desk, 'castings'),
    ('casting', _responses, 'casting_responses'),
    ('selection', _project, 'selection_items'),
  ]) {
    for (final error in [true, false]) {
      final label = '$id-${error ? "503" : "empty"}';
      _review(label, (t) async {
        await openSelection(
          t,
          path,
          empty: !error,
          failure: error ? source : null,
        );
        await _record(t, label);
      });
    }
  }

  _review('inspect export scopes, cancel without export', (t) async {
    await openSelection(t, _responses, dark: true);
    await t.tap(find.byTooltip('Экспорт'));
    await _record(t, 'scopes');
    expect(find.text('PDF — шортлист'), findsOneWidget);
    await t.tapAt(const Offset(20, 40));
    await t.pumpAndSettle();
    expect(find.text('PDF — шортлист'), findsNothing);
  });
  _review('desktop comparison opens for two responses', (t) async {
    await openSelection(t, _responses, width: 1440, dark: true);
    for (final i in [0, 1]) {
      await t.tap(find.byType(Checkbox).at(i));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Сравнить'));
    await _record(t, 'compare');
    expect(find.byType(Dialog), findsWidgets);
  });
  _review('shortlist does not include viewed-only submissions', (t) async {
    await openSelection(t, _responses);
    await t.tap(find.textContaining('Шортлист  ', findRichText: true));
    await _record(t, 'shortlist');
    expect(find.text(_names[1]), findsOneWidget);
    expect(find.text(_names[6]), findsNothing);
  });
  _review('reserve label survives grouping', (t) async {
    await openSelection(t, _responses);
    expect(find.text(_names[3]), findsOneWidget);
    expect(find.textContaining('Резерв'), findsWidgets);
  });
  _review('feedback text can be read in the phone list', (t) async {
    await openSelection(t, _project);
    expect(find.text('Резерв'), findsOneWidget);
    expect(find.textContaining('Подходит на вторую дату.'), findsOneWidget);
  });
  _review('feedback error is not no feedback', (t) async {
    await openSelection(t, _project, failure: 'selection_client_feedback');
    await _record(t, 'feedback-503');
    expect(find.text('Без отзыва'), findsNothing);
    expect(find.text('Повторить'), findsOneWidget);
  });
  _review('both kinds available after 80 recent castings', (t) async {
    await openSelection(t, _desk, many: true);
    await t.tap(find.textContaining('Подборки  ', findRichText: true));
    await _record(t, 'limit');
    expect(find.text(_bookTitle), findsOneWidget);
  });
  _review('loading first frame', (t) async {
    final delay = Completer<void>();
    await openSelection(t, _desk, wait: delay);
    expect(find.text(_title), findsNothing);
    delay.complete();
    await t.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
  });
  _review('filter change with one marked casting', (t) async {
    await openSelection(t, _desk);
    expect(find.byType(Checkbox), findsNothing);
    await t.tap(find.text('Выбрать'));
    await t.pumpAndSettle();
    await t.tap(find.byType(Checkbox).first);
    await _record(t, 'choosing');
    await t.tap(find.byTooltip('Удалить (1)'));
    await _record(t, 'confirmation');
    expect(find.text('Кастинг · $_title'), findsOneWidget);
    await t.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Отмена'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Подборки  ', findRichText: true));
    await t.pumpAndSettle();
    await _record(t, 'hidden');
    expect(find.text(_title), findsNothing);
    final button = find.byTooltip('Удалить (1)');
    expect(button, findsNothing);
  });
}
