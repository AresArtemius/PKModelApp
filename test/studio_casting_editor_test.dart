import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/admin/casting_draft.dart';
import 'package:modelapp/features/admin/casting_editor_studio.dart';
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _id = '00000000-0000-0000-0000-000000000021';
const _row = {
  'id': _id,
  'title': 'Весенняя кампания',
  'description': 'Москва · Каталог новой коллекции',
  'fee': '25 000 ₽',
  'extra_info': 'Студийная съёмка, полная смена.',
  'rights': 'Сайт и социальные сети бренда, 12 месяцев.',
  'dates': ['2027-01-21T00:00:00.000', '2027-01-22'],
  'reference_media': [
    {
      'kind': 'image',
      'url': 'https://example.invalid/portrait-0',
      'name': 'cover.jpg',
      'credit': 'PK',
    },
    {
      'kind': 'video',
      'url': 'https://example.invalid/movie',
      'preview_url': 'https://example.invalid/portrait-2',
      'name': 'Look.mp4',
    },
  ],
  'project_stage': 'accepting_applications',
  'casting_requirements': [
    {
      'name': 'Модель',
      'rules': [
        {
          'field': 'height',
          'min': 170,
          'max': 180,
          'values': [],
          'preferred': false,
        },
      ],
    },
  ],
  'requirements_version': 'v1',
  'edit_version': 'snapshot',
};

class _Server {
  bool conflict = false, offline = false;
  int reads = 0;
  final updates = <Map<String, dynamic>>[];
  final inserts = <Map<String, dynamic>>[];
  Future<http.Response> call(http.Request r) async {
    final path = r.url.pathSegments.last;
    Object data = [];
    int status = 200;
    if (path == 'admin_get_casting_for_edit') {
      reads++;
      data = _row;
      if (offline) {
        status = 503;
        data = {'code': 'TEST', 'message': 'offline'};
      }
    } else if (path == 'admin_update_casting') {
      updates.add(jsonDecode(r.body));
      if (conflict) {
        status = 400;
        data = {'code': 'P0001', 'message': 'casting_edit_conflict'};
      }
    } else if (path == 'castings' && r.method == 'POST') {
      inserts.add(jsonDecode(r.body));
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      status,
      request: r,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

Future<_Server> _mount(
  WidgetTester t, {
  bool edit = true,
  double width = 390,
  bool dark = false,
  String lang = 'ru',
  bool offline = false,
  bool push = false,
}) async {
  final server = _Server()..offline = offline;
  final path = edit ? Routes.editCasting(_id) : Routes.createCastingAdmin;
  await mountFeed(
    t,
    path: push ? Routes.castings : path,
    width: width,
    lang: lang,
    dark: dark,
    admin: true,
    mockHandler: server.call,
    scale: width == 320 ? 1.5 : 1,
    shellRoutes: [
      appRoutes
          .whereType<ShellRoute>()
          .single
          .routes
          .whereType<GoRoute>()
          .singleWhere((r) => r.path == Routes.createCastingAdmin),
      GoRoute(
        path: Routes.castings,
        builder: (ctx, _) => TextButton(
          onPressed: () => ctx.push(path),
          child: const Text('open'),
        ),
      ),
    ],
  );
  if (push) {
    await _tap(t, find.text('open'));
  }
  return server;
}

Finder _field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
Finder get _action => find.byKey(const ValueKey('casting-primary'));
Finder _section(int i) => find.byKey(ValueKey('casting-section-$i'));
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _capture(WidgetTester t, String name) async {
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('feed-review')),
  );
  final image = await screen.toImage(
    pixelRatio: t.view.physicalSize.width > 700 ? 1 : 2,
  );
  try {
    await expectLater(image, matchesGoldenFile('$_dir/$name.png'));
  } finally {
    image.dispose();
  }
}

void main() {
  fixture.setupAccounts();
  test('preserve unknown media keys and reject unparseable published data', () {
    final d = CastingDraft.fromRow(_row);
    final edited = d.copy()..existing.removeLast();
    expect(
      (edited.changes(d)['reference_media'] as List).single['credit'],
      'PK',
    );
    expect(d.existing.length, 2);
    expect(d.verified, isTrue);
    edited.extra = 'Changes';
    expect(edited.verified, isFalse);
    expect(
      CastingDraft.fromRow({..._row, 'casting_requirements': null}).verified,
      isFalse,
    );
    for (final patch in [
      {
        'dates': ['2027-02-31'],
      },
      {
        'casting_requirements': [{}],
      },
      {
        'reference_media': [{}],
      },
      {'project_stage': 'future'},
    ]) {
      expect(
        () => CastingDraft.fromRow({..._row, ...patch}),
        throwsFormatException,
      );
    }
  });

  test(
    'a legacy shoot date retains its calendar day and is not rewritten on a fee change',
    () {
      for (final value in [
        '2027-01-21',
        '2027-01-21T00:00:00+03:00',
        '["2027-01-21"]',
      ]) {
        final draft = CastingDraft.fromRow({..._row, 'dates': value});
        expect(draft.dates.single, DateTime(2027, 1, 21));
        expect((draft.copy()..fee = '30 000 ₽').changes(draft), {
          'fee': '30 000 ₽',
        });
      }
    },
  );

  testWidgets(
    'creation: validate title, confirm requirements, preview before one insert',
    (t) async {
      final api = await _mount(t, edit: false, push: true);
      await _tap(t, _action);
      expect(find.text('Укажите название'), findsOneWidget);
      await t.enterText(_field('Название кастинга'), 'Весенняя кампания');
      await t.enterText(
        _field('Описание проекта'),
        'Москва · Каталог новой коллекции',
      );
      await t.enterText(
        _field('Дополнительная информация'),
        'Студийная съёмка, полная смена.',
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await _capture(t, 'create');
      await _tap(t, _action);
      await t.enterText(_field('Гонорар'), '25 000 ₽');
      await _tap(t, _action);
      await _tap(t, _action);
      expect(find.textContaining('Укажите разные'), findsOneWidget);
      await _tap(t, find.text('Без ограничений'));
      await _tap(t, _action);
      await _tap(t, find.text('15'));
      await _tap(t, _action);
      expect(api.inserts, isEmpty);
      expect(find.text('Опубликовать'), findsOneWidget);
      await _tap(t, _action);
      expect(api.inserts.single['casting_requirements'], isEmpty);
      expect(api.inserts.single['dates'], hasLength(1));
      expect(api.inserts.single['project_stage'], 'accepting_applications');
      expect(find.text('open'), findsOneWidget);
    },
  );

  testWidgets(
    'published: cancel one section, reconfirm, preserve id, dates and media',
    (t) async {
      final api = await _mount(t, push: true);
      await _tap(t, _section(1));
      await t.enterText(_field('Гонорар'), '30 000 ₽');
      await _tap(t, _action);
      await _tap(t, _section(0));
      await _tap(t, find.byTooltip('Убрать референс 1'));
      await _tap(t, find.text('Отмена'));
      await _tap(t, _section(0));
      await _capture(t, 'project');
      await _tap(t, find.byTooltip('Убрать референс 1'));
      await t.enterText(_field('Описание проекта'), 'Новое описание');
      await _tap(t, _action);
      expect(find.text('Сверить требования'), findsOneWidget);
      await _tap(t, _action);
      await _capture(t, 'requirements');
      await _tap(t, _action);
      await _tap(t, _section(3));
      await _tap(t, find.text('22'));
      await _tap(t, find.text('Приём заявок').first);
      await _tap(t, find.text('Шортлист').last);
      await _tap(t, _action);
      await _tap(t, _action);
      expect(api.updates, isEmpty);
      await _tap(t, _action);
      expect(api.inserts, isEmpty);
      expect(api.updates.single, {
        'p_casting_id': _id,
        'p_edit_version': 'snapshot',
        'p_changes': {
          'fee': '30 000 ₽',
          'description': 'Новое описание',
          'casting_requirements': _row['casting_requirements'],
          'reference_media': [(_row['reference_media'] as List).last],
          'dates': ['2027-01-21T00:00:00.000'],
          'project_stage': 'shortlist',
        },
      });
      expect(find.text('open'), findsOneWidget);
    },
  );
  testWidgets('load error, retry, conflict and guard on unsaved navigation', (
    t,
  ) async {
    final api = await _mount(t, offline: true, push: true);
    expect(_action, findsNothing);
    api.offline = false;
    await _tap(t, find.text('Повторить'));
    await _tap(t, _section(1));
    await t.enterText(_field('Гонорар'), '30 000 ₽');
    await _tap(t, _action);
    await _tap(t, _action);
    api.conflict = true;
    await _tap(t, _action);
    expect(api.updates.single['p_changes'], {'fee': '30 000 ₽'});
    expect(find.textContaining('Этот кастинг уже изменили'), findsOneWidget);
    expect(find.text('30 000 ₽'), findsOneWidget);
    api.offline = true;
    await _tap(t, _action);
    await _tap(t, find.text('Загрузить'));
    expect(find.text('30 000 ₽'), findsOneWidget);
    api.offline = false;
    await _tap(t, find.text('Назад'));
    await _tap(t, find.text('Кастинги').first);
    await _tap(t, find.text('Продолжить работу'));
    expect(find.text('30 000 ₽'), findsOneWidget);
    await _tap(t, find.text('Загрузить актуальную версию'));
    await _tap(t, find.text('Загрузить'));
    expect(api.reads, 4);
    expect(find.text('25 000 ₽'), findsOneWidget);
  });

  testWidgets(
    'a role change only commits after preview; invalid conditions cannot pass',
    (t) async {
      final api = await _mount(t, push: true);
      await _tap(t, _section(2));
      await t.enterText(_field('Рост'), '310');
      await _tap(t, _action);
      expect(find.text('Проверьте выделенные поля'), findsOneWidget);
      await t.enterText(_field('Рост'), '160–172');
      await _tap(t, find.text('Пожелание'));
      await _tap(t, _action);
      await _tap(t, _action);
      expect(api.updates, isEmpty);
      await _tap(t, _action);
      final patch = api.updates.single['p_changes'] as Map;
      expect(patch.keys, ['casting_requirements']);
      expect(patch.values.single.single['rules'].single, {
        'field': 'height',
        'min': 160,
        'max': 172,
        'values': [],
        'preferred': true,
      });
    },
  );

  testWidgets('editor exit guard applies to navigation away via the shell', (
    t,
  ) async {
    await _mount(t);
    await _tap(t, _section(1));
    await t.enterText(_field('Права на материалы'), 'На три месяца');
    final router = GoRouter.of(t.element(find.byType(CastingEditorStudio)));
    router.go(Routes.me);
    await t.pumpAndSettle();
    await _tap(t, find.text('Продолжить работу'));
    expect(find.text('На три месяца'), findsOneWidget);
    router.go(Routes.me);
    await t.pumpAndSettle();
    await _tap(t, find.text('Выйти без сохранения'));
    expect(find.byType(CastingEditorStudio), findsNothing);
  });

  for (final (w, dark, lang) in [
    (390, false, 'ru'),
    (390, true, 'ru'),
    (320, true, 'ru'),
    (768, false, 'en'),
    (1440, true, 'ru'),
  ]) {
    final name = '$w-$lang-${dark ? 'dark' : 'light'}';
    testWidgets('editor, schedule, preview, keyboard $name', (t) async {
      await _mount(t, width: w.toDouble(), dark: dark, lang: lang);
      expect(find.byType(CastingEditorStudio), findsOneWidget);
      await _capture(t, 'edit-$name');
      await _tap(t, _section(3));
      await _capture(t, 'schedule-$name');
      await _tap(t, _action);
      await _tap(t, _section(2));
      await _tap(t, _action);
      await _tap(t, _section(0));
      await t.showKeyboard(find.byType(TextField).first);
      t.view.viewInsets = const FakeViewPadding(bottom: 290);
      await t.pumpAndSettle();
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'Кампания · Весна');
      await _tap(t, _action);
      await _tap(t, _action);
      expect(
        find.textContaining(
          lang == 'ru' ? 'разрешение на анонс' : 'permission to announce',
        ),
        findsOneWidget,
      );
      await _capture(t, 'preview-$name');
    });
  }
}
