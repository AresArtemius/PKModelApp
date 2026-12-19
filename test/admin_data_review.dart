// Standalone diagnostic for the four admin data lists, using only mock HTTP.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/router.dart';
import 'admin_review.dart' show mountAdmin;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = String.fromEnvironment(
  'ADMIN_DATA_FOLDER',
  defaultValue: 'Admin-Data-Before',
);

Future<void> _record(WidgetTester t, String name, {bool settle = true}) async {
  if (settle) await t.pumpAndSettle();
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

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  fixture.setupAccounts();
  for (final (page, table, filter, specific, reset) in [
    (Routes.adminUsers, 'user_profiles', 'Роль', 'Пользователи', 'Все'),
    (Routes.adminProfiles, 'profiles', 'Роль', 'Модель', 'Все роли'),
    (Routes.adminCastings, 'castings', 'Этап', 'Подготовка', 'Все этапы'),
    (
      Routes.adminSelectionsTable,
      'selections',
      'Доступ',
      'Закрытые',
      'Любой доступ',
    ),
  ]) {
    for (final width in [320, 390]) {
      testWidgets('$table menu and cancel $width', (t) async {
        await mountAdmin(t, page, width: width.toDouble(), dark: true);
        await _tap(t, find.byTooltip('Действия'));
        await _record(t, '$table-menu-$width');
        final label = table == 'user_profiles'
            ? 'Удалить профиль аккаунта'
            : 'Удалить';
        await _tap(t, find.text(label));
        expect(find.byType(AlertDialog), findsOneWidget);
        await _record(t, '$table-confirm-$width');
        await _tap(t, find.text('Отмена'));
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byTooltip('Действия'), findsOneWidget);
      });
    }

    testWidgets('$table no access', (t) async {
      await mountAdmin(t, page, admin: false, dark: true);
      await _record(t, '$table-no-access');
      expect(find.text('Только для администратора'), findsOneWidget);
      expect(find.byTooltip('Действия'), findsNothing);
    });

    testWidgets('$table 503', (t) async {
      await mountAdmin(
        t,
        page,
        dark: true,
        failRequest: (call) => call == table,
      );
      await _record(t, '$table-503');
      expect(find.textContaining('Не удалось'), findsOneWidget);
      expect(
        find.textContaining('PostgrestException'),
        findsNothing,
        reason: 'Internal exception text must stay out of the admin UI.',
      );
    });

    for (final (label, choice, clear) in [
      (filter, specific, reset),
      if (page == Routes.adminSelectionsTable)
        ('Статус', 'Черновик', 'Все статусы'),
      if (page == Routes.adminProfiles)
        ('Статус', 'На проверке', 'Все статусы'),
    ]) {
      final suffix = label == filter ? '' : '-status';
      for (final width in [768, 1440]) {
        testWidgets('$table reset $label $width', (t) async {
          await mountAdmin(
            t,
            page,
            width: width.toDouble(),
            dark: width == 1440,
          );
          final button = find.byTooltip(label);
          final initial = t
              .widget<Text>(
                find.descendant(of: button, matching: find.byType(Text)),
              )
              .data;
          await _tap(t, button);
          await _tap(t, find.text(choice).last);
          expect(
            find.descendant(of: button, matching: find.textContaining(choice)),
            findsOneWidget,
          );
          await _tap(t, button);
          await _tap(t, find.text(clear).last);
          await _record(t, '$table-reset$suffix-$width');
          expect(
            find.descendant(of: button, matching: find.text(initial!)),
            findsOneWidget,
            reason: 'Selecting "$clear" must restore the initial filter.',
          );
        });
      }
    }

    testWidgets('$table search focus while loading', (t) async {
      await mountAdmin(t, page, dark: true);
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
      expect(t.testTextInput.isVisible, isTrue);
      await t.enterText(input, 'Астра');
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      final during = input.evaluate().isNotEmpty && t.testTextInput.isVisible;
      await _record(t, '$table-waiting', settle: false);
      await _record(t, '$table-search');
      expect(requests, greaterThan(0));
      expect(find.byTooltip('Действия'), findsNothing);
      expect(find.text('Астра'), findsOneWidget);
      final focused = t
          .widget<EditableText>(find.byType(EditableText))
          .focusNode
          .hasFocus;
      expect(
        [during, focused],
        [true, true],
        reason: 'Keep keyboard and text focus across result loading.',
      );
    });
  }
}
