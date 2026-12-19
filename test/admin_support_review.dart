// Offline layout and routing checks. No send, assignment, delete or FAQ edits.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';
import 'admin_review.dart' show mountAdmin;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = String.fromEnvironment(
  'SUPPORT_FOLDER',
  defaultValue: 'Admin-Support-After',
);
const _first = 'Как заменить обложку в опубликованной анкете?';
const _second = 'Не приходит код входа';
const _third = 'Отклик на кастинг';
const _question = 'Как изменить фото?';
const _tickets = [
  {
    'id': 'ticket',
    'subject': _first,
    'category': 'profile',
    'channel': 'in_app',
    'status': 'queued_for_admin',
    'priority': 'high',
    'updated_at': '2026-12-17T11:32:00Z',
    'support_messages': [
      {
        'body': 'Загрузила новый портрет, но в каталоге осталось старое фото.',
        'author_kind': 'user',
        'is_internal': false,
      },
    ],
    'user_id': 'user-a',
  },
  {
    'id': 'other',
    'updated_at': '2026-12-17T11:18:00Z',
    'support_messages': [
      {
        'body': 'Всё ещё не могу войти. Можно запросить код повторно?',
        'author_kind': 'user',
        'is_internal': false,
      },
    ],
    'subject': _second,
    'category': 'account',
    'channel': 'telegram',
    'status': 'in_progress',
    'assigned_to': 'viewer',
    'user_id': 'user-b',
  },
  {
    'id': 'casting',
    'updated_at': '2026-12-17T10:47:00Z',
    'support_messages': [
      {
        'body': 'Где увидеть, какую анкету я уже отправила?',
        'author_kind': 'user',
        'is_internal': false,
      },
    ],
    'subject': _third,
    'category': 'casting',
    'channel': 'in_app',
    'status': 'waiting_for_user',
    'assigned_to': 'viewer',
    'user_id': 'user-c',
  },
  {
    'id': 'video',
    'subject': 'Замена видео в портфолио',
    'status': 'queued_for_admin',
    'category': 'profile',
    'channel': 'telegram',
    'updated_at': '2026-12-17T10:20:00Z',
    'user_id': 'user-e',
    'support_messages': [
      {
        'body': 'Можно заменить видеовизитку, не удаляя остальные ролики?',
        'author_kind': 'user',
        'is_internal': false,
      },
    ],
  },
  {
    'id': 'held',
    'support_messages': [
      {
        'body':
            'Загрузка останавливается на середине. Какой формат лучше выбрать?',
        'author_kind': 'user',
        'is_internal': false,
      },
    ],
    'subject': 'Не загружается видео',
    'category': 'profile',
    'status': 'in_progress',
    'assigned_to': 'colleague',
    'user_id': 'user-d',
  },
];
Future<void> openSupport(
  WidgetTester t,
  int width, {
  bool dark = true,
  String lang = 'ru',
  String? fail,
}) async {
  await mountAdmin(
    t,
    Routes.adminSupport,
    width: width.toDouble(),
    dark: dark,
    lang: lang,
    failRequest: (call) => call == fail,
    data: const {
      'support_tickets': _tickets,
      'support_faq': [
        {
          'id': 'faq',
          'question': _question,
          'answer': 'Откройте редактор анкеты.',
          'is_active': true,
        },
      ],
    },
  );
  if (fail == 'support_messages') return;
  final fallback = fixture.handle;
  fixture.handle = (req) async {
    if (req.url.pathSegments.last != 'support_messages' ||
        req.method != 'GET') {
      return fallback(req);
    }
    final ticket = _tickets.firstWhere(
      (e) => 'eq.${e['id']}' == req.url.queryParameters['ticket_id'],
    );
    final previous = switch (ticket['id']) {
      'other' => [
        'Здравствуйте! Ввожу номер телефона, но SMS нет.',
        'Здравствуйте! Сколько времени прошло с последнего запроса?',
      ],
      'casting' => [
        'У меня две анкеты. Как проверить мои заявки?',
        'Здравствуйте! Откройте нужный кастинг и нажмите на количество откликов.',
      ],
      _ => <String>[],
    };
    final history = [
      if (previous.isNotEmpty) ...[
        {'author_kind': 'user', 'body': previous.first},
        {'author_kind': 'admin', 'body': previous.last},
      ],
      ...?ticket['support_messages'] as List?,
    ];
    return http.Response.bytes(
      utf8.encode(jsonEncode(history)),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  };
}

Future<void> _tap(WidgetTester t, Finder f) async {
  if (f.hitTestable().evaluate().isEmpty) await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void _keyboard(WidgetTester t) {
  t.view.viewInsets = const FakeViewPadding(bottom: 270);
  addTearDown(t.view.resetViewInsets);
}

Future<void> _record(WidgetTester t, String name) async {
  if (name.endsWith('-offline')) {
    // The local HTTP handler returns the 503 immediately. Bound the wait
    // even if an animated progress indicator never leaves the tree.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  } else {
    await t.pumpAndSettle();
  }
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

void setupSupport() {
  fixture.setupAccounts();
  setUpAll(() async {
    await fixture.sb.auth.recoverSession(
      jsonEncode({
        'access_token': 'fixture',
        'token_type': 'bearer',
        'user': {
          'id': 'viewer',
          'aud': 'authenticated',
          'created_at': '2026-01-01T00:00:00Z',
        },
      }),
    );
  });
}

void main() {
  setupSupport();
  for (final width in [320, 390, 768, 900, 1100, 1440]) {
    _review('list and claim prompt $width', (t) async {
      final lang = width == 768 ? 'en' : 'ru';
      await openSupport(t, width, lang: lang, dark: width != 900);
      await _record(t, 'inbox-$width');
      await _tap(t, find.text(_first));
      await _record(t, 'free-$width');
      expect(
        find.text(lang == 'en' ? 'Claim' : 'Взять в работу'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
    });
  }
  for (final width in [320, 390, 1100, 1440]) {
    _review('compose $width', (t) async {
      await openSupport(t, width, dark: width != 390);
      if (width == 390) await _record(t, 'inbox-390-light');
      await _tap(t, find.byKey(const ValueKey('inbox-mine')));
      await _tap(t, find.text(_second));
      await _record(t, 'assigned-$width');
      final editor = find.byType(TextField);
      expect(t.widget<TextField>(editor).enabled, isTrue);
      if (width < 900) _keyboard(t);
      await t.enterText(editor, 'Черновик ответа по коду входа');
      await _record(t, 'draft-$width');
      expect(editor.hitTestable(), findsOneWidget);
    });
  }
  for (final width in [390, 1440]) {
    _review('draft must stay in the original conversation $width', (t) async {
      await openSupport(t, width);
      await _tap(t, find.byKey(const ValueKey('inbox-mine')));
      if (width == 390) await _record(t, 'mine-390');
      await _tap(t, find.text(_second));
      final editor = find.byType(TextField);
      await t.enterText(editor, 'Только для обращения про код входа');
      await t.pumpAndSettle();
      if (width < 900) await _tap(t, find.byTooltip('К списку'));
      await _tap(t, find.text(_third));
      await _record(t, 'switched-$width');
      expect(t.widget<TextField>(editor).enabled, isTrue);
      expect(
        t.widget<TextField>(editor).controller?.text,
        isEmpty,
        reason: 'Text from a different ticket is visible',
      );
    });
  }
  for (final width in [320, 390]) {
    _review('FAQ form $width', (t) async {
      await openSupport(t, width);
      await _tap(t, find.byTooltip('FAQ'));
      await _record(t, 'faq-$width');
      await _tap(t, find.text(_question));
      await _record(t, 'edit-$width');
      _keyboard(t);
      await t.showKeyboard(find.byType(TextField).at(1));
      await _record(t, 'faq-keyboard-$width');
      expect(find.text('Отмена').hitTestable(), findsOneWidget);
      expect(
        find.byType(TextField).at(1).hitTestable(),
        findsOneWidget,
        reason: 'The focused FAQ answer must remain visible',
      );
    });
  }
  _review('colleague assigned', (t) async {
    await openSupport(t, 390);
    await _tap(t, find.byKey(const ValueKey('inbox-team')));
    await _tap(t, find.text('Не загружается видео'));
    await _record(t, 'colleague-390');
    expect(find.text('Взять в работу'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await _tap(t, find.byTooltip('Действия'));
    await _record(t, 'colleague-actions-390');
  });
  _review('support access failure', (t) async {
    await mountAdmin(t, Routes.adminSupport, offline: true);
    await _record(t, 'access-offline');
    expect(find.text(_first), findsNothing);
    expect(
      find.byType(CircularProgressIndicator),
      findsNothing,
      reason: 'A completed 503 response should leave loading',
    );
  });
  for (final name in [
    'support_tickets',
    'support_messages',
    'support_attachments',
  ]) {
    _review('failure $name', (t) async {
      await openSupport(t, 390, fail: name);
      if (name != 'support_tickets') {
        await _tap(t, find.byKey(const ValueKey('inbox-mine')));
        await _tap(t, find.text(_second));
      }
      await _record(t, 'failure-$name');
      expect(find.textContaining('Не удалось'), findsWidgets);
      expect(find.textContaining('PostgrestException'), findsNothing);
    });
  }
}
