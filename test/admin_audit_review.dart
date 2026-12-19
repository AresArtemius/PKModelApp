// Standalone inspection, not part of the default test suite.
// Both global and injected clients use the same offline mock.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/router.dart';
import 'package:flutter/services.dart';
import 'package:http/testing.dart';
import 'package:modelapp/features/admin/profile_action_audit_page.dart';
import 'package:modelapp/ui/brand/brand_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = String.fromEnvironment(
  'AUDIT_FOLDER',
  defaultValue: 'Admin-Audit-After',
);
const _invite = 'Приглашение на пробы';
const _change = 'Изменён статус подборки';

void setupAudit() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader(kBrandFontFamily);
    for (final style in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/GolosText-$style.ttf'));
    }
    await font.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
      httpClient: MockClient((req) => fixture.handle(req)),
    );
  });
  setUpAll(() {
    fixture.sb = Supabase.instance.client;
  });
  tearDownAll(() => Supabase.instance.dispose());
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

const _profile = 'profile_action_logs';
const _admin = 'admin_action_logs';
final _rows = {
  _profile: [
    {
      'id': 'p1',
      'profile_id': 'demo-1',
      'actor_user_id': 'booker',
      'actor_name': 'Мария Соколова',
      'actor_company': 'FORMA Studio',
      'action_type': 'invite',
      'title': _invite,
      'status': 'read',
      'related_table': 'invitations',
      'related_id': 'cast-1',
      'related_text': 'Весенняя кампания · Анна Левина',
      'template_body':
          'Приглашаем вас на пробы. Подтвердите участие до пятницы.',
      'created_at': '2026-12-17T10:42:00Z',
      'delivered_at': '2026-12-17T10:43:00Z',
      'read_at': '2026-12-17T10:51:00Z',
    },
    {
      'id': 'p2',
      'profile_id': 'demo-2',
      'actor_user_id': 'booker',
      'actor_name': 'Мария Соколова',
      'action_type': 'message',
      'title': 'Сообщение участнику',
      'status': 'failed',
      'related_text': 'Зимний лукбук · Вера Орлова',
      'created_at': '2026-12-16T08:13:00Z',
    },
  ],
  _admin: [
    {
      'id': 'a1',
      'actor_user_id': 'manager',
      'actor_name': 'Илья Орлов',
      'action_type': 'selection_status_changed',
      'title': _change,
      'status': 'client_viewed',
      'target_table': 'selections',
      'target_id': 'book',
      'target_text': 'Зимний лукбук',
      'metadata': {
        'previous_status': 'sent_to_client',
        'next_status': 'client_viewed',
      },
      'created_at': '2026-12-17T10:23:00Z',
    },
  ],
};

Future<void> openAudit(
  WidgetTester t, {
  double width = 390,
  bool dark = false,
  bool en = false,
  bool admin = true,
  Override? viewerOverride,
  bool empty = false,
  String? unavailable,
  String? offline,
  bool failOnce = false,
  List<Map<String, Object?>>? profileRows,
  Completer<void>? loading,
  List<String>? reads,
}) async {
  final writes = <String>[];
  addTearDown(() => expect(writes, isEmpty));
  await mountFeed(
    t,
    path: Routes.profileActionAuditAdmin,
    admin: admin,
    viewerOverride: viewerOverride,
    width: width,
    lang: en ? 'en' : 'ru',
    dark: dark,
    scale: width == 320 ? 1.5 : 1,
    settle: loading == null,
    shellRoutes: [
      GoRoute(
        path: Routes.profileActionAuditAdmin,
        builder: (_, _) => const ProfileActionAuditPage(),
      ),
    ],
    mockHandler: (req) async {
      final name = req.url.pathSegments.last;
      http.Response send(Object data, [int code = 200]) => http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        code,
        request: req,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
      if (req.method == 'POST' && name == 'current_user_is_support_staff') {
        return send(true);
      }
      if (req.method == 'POST' && name == 'support_unread_counts') {
        return send([]);
      }
      if (req.method != 'GET') {
        writes.add('${req.method} $name');
        return send({'message': 'Rejected'}, 403);
      }
      if (!_rows.containsKey(name)) return send([]);
      reads?.add(name);
      if (loading != null) await loading.future;
      if (name == offline) {
        if (failOnce) offline = null;
        return send({'code': 'TEST', 'message': 'offline'}, 503);
      }
      if (name == unavailable) {
        return send({
          'code': '42P01',
          'message': 'relation "$name" does not exist',
        }, 404);
      }
      if (name == _profile && profileRows != null) return send(profileRows);
      return send(empty ? [] : _rows[name]!);
    },
  );
}

Future<void> _query(WidgetTester t, String query) async {
  await t.enterText(find.byType(TextField).first, query);
  await t.pumpAndSettle();
}

void main() {
  setupAudit();
  for (final (width, dark, lang) in [
    (390, false, 'ru'),
    (390, true, 'ru'),
    (320, true, 'ru'),
    (768, false, 'en'),
    (1024, false, 'ru'),
    (1440, true, 'ru'),
  ]) {
    final name = 'list-$width-$lang-${dark ? 'dark' : 'light'}';
    _review(name, (t) async {
      await openAudit(t, width: width.toDouble(), dark: dark, en: lang == 'en');
      await _record(t, name);
      expect(find.text(_invite), findsWidgets);
    });
  }
  for (final (title, name) in [
    (_invite, 'invite'),
    (_change, 'change'),
    ('Сообщение участнику', 'failed'),
  ]) {
    _review(name, (t) async {
      await openAudit(t, dark: title == _change);
      final item = find.text(title).first;
      await t.ensureVisible(item);
      await t.tap(item);
      await _record(t, name);
      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      if (title == _change) {
        expect(find.text('Было'), findsOneWidget);
        expect(find.text('Стало'), findsOneWidget);
        expect(find.text('client_viewed'), findsNothing);
        final technical = find.text('Технические данные');
        await t.ensureVisible(technical);
        await t.tap(technical);
        await t.pumpAndSettle();
        expect(find.text('client_viewed'), findsOneWidget);
        await t.drag(sheet, const Offset(0, -510));
        await _record(t, 'change-more');
        expect(
          find.descendant(of: sheet, matching: find.text('Прочитано')),
          findsNothing,
        );
      }
    });
  }
  _review('actor', (t) async {
    await openAudit(t);
    await _query(t, 'Соколова');
    await _record(t, 'actor');
    expect(find.text(_change), findsNothing);
    expect(find.text(_invite), findsOneWidget);
  });
  _review('status', (t) async {
    await openAudit(t);
    await _query(t, 'прочитано');
    await _record(t, 'status');
    expect(find.text(_invite), findsOneWidget);
  });
  _review('scope', (t) async {
    await openAudit(t);
    await t.tap(find.text('Админка').first);
    await _record(t, 'scope');
    expect(find.text(_invite), findsNothing);
    expect(find.text(_change), findsOneWidget);
  });
  _review('hidden-selection', (t) async {
    await openAudit(t);
    expect(find.byType(Checkbox), findsNothing);
    await t.tap(find.text('Выбрать'));
    await t.pumpAndSettle();
    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    expect(find.text('Выбрано: 1'), findsOneWidget);
    await _query(t, 'Илья');
    expect(find.text(_invite), findsNothing);
    await _query(t, '');
    await _record(t, 'selection-return');
    expect(find.text('Выбрано: 1'), findsNothing);
  });
  _review('empty', (t) async {
    await openAudit(t, empty: true);
    await _record(t, 'empty');
    expect(find.text(_invite), findsNothing);
  });
  _review('non-admin', (t) async {
    final reads = <String>[];
    await openAudit(t, admin: false, reads: reads);
    await _record(t, 'denied');
    expect(find.text('Только для админа'), findsWidgets);
    expect(reads, isEmpty);
  });
  _review('cancel-delete', (t) async {
    await openAudit(t);
    expect(find.byType(Checkbox), findsNothing);
    await t.tap(find.text('Выбрать'));
    await t.pumpAndSettle();
    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Действия'));
    await t.pumpAndSettle();
    await t.tap(find.text('Удалить выбранные'));
    await _record(t, 'confirm');
    expect(find.text('Удалить выбранные?'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(find.text(_invite), findsOneWidget);
  });
  _review('no-csv-on-denial', (t) async {
    await openAudit(t, admin: false);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is IconButton &&
            w.tooltip == 'Скопировать CSV' &&
            w.onPressed != null,
      ),
      findsNothing,
    );
  });
  _review('wide-change', (t) async {
    await openAudit(t, width: 1440, dark: true);
    await t.tap(find.text(_change).first);
    await _record(t, 'wide-change');
    expect(find.text('Стало'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
  });
  _review('filter-small', (t) async {
    await openAudit(t, width: 320);
    await t.tap(find.byTooltip('Фильтры'));
    await _record(t, 'filters-small');
    expect(find.byType(TextField), findsNWidgets(3));
  });
  _review('csv', (t) async {
    await openAudit(t);
    await _query(t, 'Мария');
    await t.tap(find.byTooltip('Скопировать CSV'));
    await _record(t, 'csv');
    expect(find.textContaining('(2)'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
  });
  _review('loading', (t) async {
    final wait = Completer<void>();
    await openAudit(t, loading: wait);
    await t.pump(const Duration(milliseconds: 120));
    final busy = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
    wait.complete();
    await t.pumpAndSettle();
    expect(busy, isTrue);
    expect(find.text(_invite), findsOneWidget);
  });
  for (final (source, title, id) in [
    (_admin, _invite, 'admin'),
    (_profile, _change, 'profile'),
  ]) {
    _review('offline-$id', (t) async {
      await openAudit(t, offline: source);
      await _record(t, 'offline-$id');
      expect(find.text(title), findsWidgets);
    });
    _review('missing-$id', (t) async {
      await openAudit(t, unavailable: source);
      await _record(t, 'missing-$id');
      expect(find.text(title), findsWidgets);
      expect(
        find.textContaining(
          RegExp('недоступ|неполны|не загруж', caseSensitive: false),
        ),
        findsWidgets,
      );
    });
  }
}
