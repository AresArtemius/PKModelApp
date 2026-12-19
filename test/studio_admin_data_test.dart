import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/admin/admin_data_widgets.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'admin_review.dart' show mountAdmin;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _photo = 'https://example.invalid/admin-';
const _names = ['Анна Орлова', 'Михаил Власов', 'Алиса Белова'];
const _tags = ['anna.orlova', 'm.vlasov', 'belova'];
const _cities = ['Москва', 'Казань', 'Санкт-Петербург'];
const _projects = ['Весенняя кампания', 'Зимний лукбук', 'Город в движении'];
const _now = '2026-12-15T08:18:00Z';

final _data = <String, Object>{
  'user_profiles': [
    for (var i = 0; i < 3; i++)
      {
        'user_id': 'u$i',
        'full_name': _names[i],
        'account_tag': _tags[i],
        'avatar_url': '$_photo$i',
        'city': _cities[i],
        'email': '${_tags[i]}@example.org',
        'last_seen_at': _now,
      },
  ],
  'user_roles': [
    {'user_id': 'u0', 'role': 'admin'},
    {'user_id': 'u1', 'role': 'casting_agent'},
  ],
  'profiles': [
    for (var i = 0; i < 3; i++)
      {
        'id': 'p$i',
        'user_id': 'u$i',
        'full_name': _names[i],
        'city': _cities[i],
        'status': ['pending', 'approved', 'draft'][i],
        'height': [174, 186, 138][i],
        'cover_photo_url': '$_photo$i',
        'photo_urls': ['$_photo$i'],
        'profile_type': i == 1 ? 'actor' : 'model',
        'created_at': _now,
      },
  ],
  'billing_entitlements': [
    {
      'profile_id': 'p1',
      'status': 'active_paid',
      'is_active': true,
      'current_period_end': '2027-03-15T00:00:00Z',
    },
  ],
  'castings': [
    for (var i = 0; i < 3; i++)
      {
        'id': 'c$i',
        'title': _projects[i],
        'created_by': 'u$i',
        'dates': '2027-01-2$i',
        'fee': ['25 000 ₽', '18 000 ₽', '35 000 ₽'][i],
        'project_stage': [
          'accepting_applications',
          'shortlist',
          'completed',
        ][i],
      },
  ],
  'admin_casting_response_counts': [
    for (var i = 0; i < 3; i++)
      {
        'casting_id': 'c$i',
        'response_count': [23, 12, 30][i],
      },
  ],
  'selections': [
    for (var i = 0; i < 3; i++)
      {
        'id': 's$i',
        'title': _projects[i],
        'created_by': 'u$i',
        'client_name': ['FORMA Studio', 'Маяк', 'Ателье № 7'][i],
        'status': ['draft', 'sent_to_client', 'selected'][i],
        'is_public': i == 1,
      },
  ],
  'admin_selection_item_counts': [
    for (var i = 0; i < 3; i++)
      {
        'selection_id': 's$i',
        'item_count': [8, 12, 5][i],
      },
  ],
};

Future<void> _portraits(WidgetTester t) async {
  const files = ['03-woman.png', '02-man.png', '01-child.png'];
  for (var i = 0; i < files.length; i++) {
    final image = await t.runAsync(() async {
      final bytes = _dir.isEmpty
          ? (await rootBundle.load(
              'assets/images/auth-hero.jpg',
            )).buffer.asUint8List()
          : await File('$_dir/Three-Frames-A/assets/${files[i]}').readAsBytes();
      return decodeImageFromList(bytes);
    });
    if (image == null) fail('Missing local portrait');
    final key = NetworkImage('$_photo$i');
    imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
    );
    addTearDown(() => imageCache.evict(key));
  }
}

Future<void> _record(WidgetTester t, String name) async {
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('feed-review')),
  );
  final image = await screen.toImage();
  try {
    await expectLater(
      image,
      matchesGoldenFile('$_dir/Admin-Data-After/$name.png'),
    );
  } finally {
    image.dispose();
  }
}

void main() {
  fixture.setupAccounts();
  for (final (path, id, filter, choice, clear) in [
    (Routes.adminUsers, 'u0', 'Роль', 'Пользователи', 'Все'),
    (Routes.adminProfiles, 'p0', 'Роль', 'Модель', 'Все роли'),
    (Routes.adminCastings, 'c0', 'Этап', 'Подготовка', 'Все этапы'),
    (Routes.adminSelectionsTable, 's0', 'Доступ', 'Закрытые', 'Любой доступ'),
  ]) {
    final name = path.substring(1);
    final table = switch (id) {
      'u0' => 'user_profiles',
      'p0' => 'profiles',
      'c0' => 'castings',
      _ => 'selections',
    };
    for (final (width, dark) in [
      (390.0, false),
      (390.0, true),
      (1440.0, true),
    ]) {
      testWidgets('$name Studio $width dark=$dark', (t) async {
        if (id == 'u0' || id == 'p0') await _portraits(t);
        await mountAdmin(t, path, width: width, dark: dark, data: _data);
        final cards = find.byType(AdminDataCard);
        expect(find.byTooltip('Действия'), findsNWidgets(3));
        expect(cards, width == 390 ? findsNWidgets(3) : findsNothing);
        expect(t.element(find.byTooltip('Действия').first).studio.dark, dark);
        await _record(
          t,
          '$name-demo-${width.toInt()}-${dark ? 'dark' : 'light'}',
        );
        if (width == 390) {
          expect(find.text('ID: $id'), findsNothing);
          await t.tap(find.byTooltip('Подробнее').first);
          await t.pumpAndSettle();
          expect(find.text('ID: $id'), findsOneWidget);
          if (id == 'p0') expect(find.text('Фото 1'), findsOneWidget);
          await t.tap(find.byTooltip('Свернуть').first);
          await t.pumpAndSettle();
          expect(find.text('ID: $id'), findsNothing);
        }
      });
    }
    testWidgets('$name compact header with keyboard at 150%', (t) async {
      await mountAdmin(t, path, width: 320, dark: true);
      t.view.viewInsets = const FakeViewPadding(bottom: 270);
      await t.showKeyboard(find.byType(TextField));
      await t.pumpAndSettle();
      expect(find.byType(AdminDataCard), findsOneWidget);
      expect(find.bySemanticsLabel('PK Management'), findsNothing);
      expect(t.getTopLeft(find.byType(AdminDataCard)).dy, lessThan(255));
      await _record(t, '$name-keyboard-320');
    });
    testWidgets('$name reset mobile $filter', (t) async {
      await mountAdmin(t, path);
      final button = find.byTooltip(filter);
      final original = t
          .widget<Text>(
            find.descendant(of: button, matching: find.byType(Text)),
          )
          .data!;
      for (final value in [choice, clear]) {
        await t.tap(button);
        await t.pumpAndSettle();
        await t.tap(find.text(value).last);
        await t.pumpAndSettle();
        expect(
          find.descendant(
            of: button,
            matching: find.text(value == choice ? choice : original),
          ),
          findsOneWidget,
        );
      }
    });
    // ADM-08: a new query used to replace the whole panel with a spinner, so
    // the search field lost its focus and the keyboard on every request.
    testWidgets('$name keeps the search field while results load', (t) async {
      await mountAdmin(t, path, dark: true);
      final handler = fixture.handle;
      var requests = 0;
      fixture.handle = (req) async {
        if (req.url.pathSegments.last == table &&
            req.url.queryParameters.containsKey('or')) {
          requests++;
          await Future<void>.delayed(const Duration(milliseconds: 350));
          return http.Response.bytes(
            utf8.encode('[]'),
            200,
            request: req,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return handler(req);
      };
      addTearDown(() => fixture.handle = handler);
      t.view.viewInsets = const FakeViewPadding(bottom: 270);
      final input = find.byType(TextField);
      await t.showKeyboard(input);
      await t.enterText(input, 'Астра');
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(input, findsOneWidget, reason: 'The field stays while loading.');
      expect(t.testTextInput.isVisible, isTrue);
      await t.pumpAndSettle();
      expect(requests, greaterThan(0));
      expect(find.byTooltip('Действия'), findsNothing);
      expect(find.text('Астра'), findsOneWidget);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue,
      );
    });
    // ADM-09: a failed request showed the exception text and no way to retry.
    testWidgets('$name 503 keeps the toolbar and offers a retry', (t) async {
      var failing = true;
      await mountAdmin(
        t,
        path,
        dark: true,
        failRequest: (call) => failing && call == table,
      );
      expect(find.byType(TextField), findsOneWidget);
      expect(find.textContaining('Не удалось'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
      failing = false;
      final retry = find.text('Повторить');
      await t.ensureVisible(retry);
      await t.pumpAndSettle();
      await t.tap(retry);
      await t.pumpAndSettle();
      expect(find.textContaining('Не удалось'), findsNothing);
      expect(find.byTooltip('Действия'), findsOneWidget);
    });
    // ADM-07: "All" is a null value. On tablet and desktop it used to be taken
    // for a dismissed menu, so the filter could not be cleared.
    for (final (label, pick, reset) in [
      (filter, choice, clear),
      if (path == Routes.adminSelectionsTable)
        ('Статус', 'Черновик', 'Все статусы'),
      if (path == Routes.adminProfiles)
        ('Статус', 'На проверке', 'Все статусы'),
    ]) {
      for (final width in [768.0, 1440.0]) {
        testWidgets('$name reset $label ${width.toInt()}', (t) async {
          await mountAdmin(t, path, width: width, dark: width == 1440);
          final button = find.byTooltip(label);
          final original = t
              .widget<Text>(
                find.descendant(of: button, matching: find.byType(Text)),
              )
              .data!;
          for (final value in [pick, reset]) {
            await t.ensureVisible(button);
            await t.pumpAndSettle();
            await t.tap(button);
            await t.pumpAndSettle();
            await t.tap(find.text(value).last);
            await t.pumpAndSettle();
            expect(
              find.descendant(
                of: button,
                matching: value == pick
                    ? find.textContaining(pick)
                    : find.text(original),
              ),
              findsOneWidget,
              reason: 'Selecting "$value" must update the $label filter.',
            );
          }
        });
      }
    }
  }

  // The client name is kept with the project details now. The table used to
  // read it only from the selection row, which an updated server leaves empty.
  testWidgets('selections show the client kept with the project', (t) async {
    await mountAdmin(
      t,
      Routes.adminSelectionsTable,
      data: {
        ..._data,
        'selections': [
          for (var i = 0; i < 3; i++)
            {
              'id': 's$i',
              'title': _projects[i],
              'created_by': 'u$i',
              'client_name': i == 2 ? 'Ателье № 7' : null,
              'status': 'draft',
              'is_public': false,
            },
        ],
        'selection_private_details': [
          {'selection_id': 's0', 'client_name': 'Клиент проекта'},
        ],
      },
    );
    expect(find.textContaining('Клиент проекта'), findsOneWidget);
    expect(
      find.textContaining('Ателье № 7'),
      findsOneWidget,
      reason: 'A server that has not moved the client still shows it.',
    );
  });

  testWidgets('selections search finds a client through project details', (
    t,
  ) async {
    await mountAdmin(t, Routes.adminSelectionsTable, data: _data);
    final handler = fixture.handle;
    final filters = <String>[];
    fixture.handle = (req) async {
      final call = req.url.pathSegments.last;
      if (call == 'selection_private_details' &&
          req.url.queryParameters.containsKey('client_name')) {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode([
              {'selection_id': 's1'},
            ]),
          ),
          200,
          request: req,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (call == 'selections' && req.url.queryParameters.containsKey('or')) {
        filters.add(req.url.queryParameters['or']!);
      }
      return handler(req);
    };
    addTearDown(() => fixture.handle = handler);
    await t.enterText(find.byType(TextField), 'Маяк');
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    expect(filters, isNotEmpty);
    expect(filters.last, contains('id.in.(s1)'));
  });

  testWidgets('selections load on a server without project details', (t) async {
    await mountAdmin(t, Routes.adminSelectionsTable, data: _data);
    final handler = fixture.handle;
    var asked = 0;
    fixture.handle = (req) async {
      if (req.url.pathSegments.last == 'selection_private_details') {
        asked++;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'code': 'PGRST205',
              'message':
                  "Could not find the table 'public.selection_private_details' "
                  'in the schema cache',
            }),
          ),
          404,
          request: req,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return handler(req);
    };
    addTearDown(() => fixture.handle = handler);
    await t.enterText(find.byType(TextField), 'FORMA');
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    expect(asked, greaterThan(0));
    expect(find.textContaining('Не удалось'), findsNothing);
    expect(find.textContaining('FORMA Studio'), findsOneWidget);
  });

  // A failed read of the client is an error with a retry, not an empty client.
  testWidgets('selections do not show a failed client read as no client', (
    t,
  ) async {
    await mountAdmin(
      t,
      Routes.adminSelectionsTable,
      data: _data,
      failRequest: (call) => call == 'selection_private_details',
    );
    expect(find.textContaining('Не удалось'), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);
    expect(find.byTooltip('Действия'), findsNothing);
  });
}
