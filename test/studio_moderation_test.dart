// Isolated Studio moderation interactions. Every HTTP request is mocked.
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'admin_moderation_review.dart' show openModeration;
import 'public_account_review.dart' as fixture;

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// The first profile of the queue as the table holds it: the same name and
/// media the queue shows, plus what the queue does not carry.
const _stored = <String, Object>{
  'id': 'anna',
  'user_id': 'guest',
  'full_name': 'Анна Орлова',
  'city': 'Москва',
  'country': 'Россия',
  'status': 'pending',
  'photo_urls': ['https://example.invalid/review-0'],
  'cover_photo_url': 'https://example.invalid/review-0',
  'has_pending_media': true,
  'pending_photo_urls': ['https://example.invalid/review-1'],
  'photo_category_labels': ['Снепы'],
  'pending_photo_category_labels': ['Реклама'],
  'cover_photo_focal_x': 0.25,
  'cover_photo_focal_y': -0.4,
};

http.Response _json(http.Request req, Object value) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  200,
  request: req,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// Answers a read of the profiles table with [row] and a write to it with
/// [written]; returns the writes that were sent.
List<http.Request> _table(
  Map<String, Object> row, {
  Object written = const [
    {'id': 'anna'},
  ],
}) {
  final mock = fixture.handle;
  addTearDown(() => fixture.handle = mock);
  final writes = <http.Request>[];
  fixture.handle = (req) async {
    if (req.url.pathSegments.last == 'profiles') {
      if (req.method == 'GET') return _json(req, [row]);
      if (req.method == 'PATCH') {
        writes.add(req);
        return _json(req, written);
      }
    }
    return mock(req);
  };
  return writes;
}

void main() {
  fixture.setupAccounts();
  final confirm = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(FilledButton),
  );
  const decided = 'Решение по этой анкете уже принято. Очередь обновлена.';

  // ADM-15. An approval writes the section labels and the cover framing. The
  // queue does not carry them, so they used to be written as defaults. Now
  // they come from the profile itself, read right before the write.
  testWidgets('Approval writes what the profile holds, not defaults for what '
      'the queue lacks', (t) async {
    await openModeration(t, 390);
    final writes = _table(_stored);
    await _tap(t, find.text('Анна Орлова'));
    await _tap(t, find.text('Одобрить'));
    await _tap(t, confirm);
    final write = writes.single;
    expect(write.url.queryParameters['id'], 'eq.anna');
    // Only a profile that still waits for a decision is written.
    expect(write.url.queryParameters['status'], 'eq.pending');
    final body = jsonDecode(write.body) as Map<String, dynamic>;
    expect(body['status'], 'approved');
    expect(body['photo_urls'], [
      'https://example.invalid/review-0',
      'https://example.invalid/review-1',
    ]);
    expect(body['photo_category_labels'], ['Снепы', 'Реклама']);
    expect(body['cover_photo_focal_x'], 0.25);
    expect(body['cover_photo_focal_y'], -0.4);
    expect(find.text(decided), findsNothing);
  });

  testWidgets('A profile someone has already decided is not approved again', (
    t,
  ) async {
    await openModeration(t, 390);
    final writes = _table({..._stored, 'status': 'rejected'});
    await _tap(t, find.text('Анна Орлова'));
    await _tap(t, find.text('Одобрить'));
    await _tap(t, confirm);
    expect(writes, isEmpty);
    expect(find.text(decided), findsOneWidget);
  });

  testWidgets('A profile edited after the queue was loaded is not approved '
      'unseen', (t) async {
    await openModeration(t, 390);
    final writes = _table({
      ..._stored,
      'pending_photo_urls': [
        'https://example.invalid/review-1',
        'https://example.invalid/review-9',
      ],
    });
    await _tap(t, find.text('Анна Орлова'));
    await _tap(t, find.text('Одобрить'));
    await _tap(t, confirm);
    expect(writes, isEmpty);
    expect(
      find.textContaining('Анкета изменилась, пока вы её смотрели'),
      findsOneWidget,
    );
  });

  testWidgets('A refusal that finds the profile already decided says so', (
    t,
  ) async {
    await openModeration(t, 390);
    final writes = _table(_stored, written: const <Object>[]);
    await _tap(t, find.text('Анна Орлова'));
    await _tap(t, find.text('Отклонить'));
    await _tap(t, find.text('Некачественные фото'));
    await _tap(t, confirm);
    final write = writes.single;
    expect(write.url.queryParameters['status'], 'eq.pending');
    expect((jsonDecode(write.body) as Map<String, dynamic>)['status'], 'rejected');
    expect(find.text(decided), findsOneWidget);
  });

  for (final dark in [true, false]) {
    testWidgets('Return from filtered review, dark=$dark', (t) async {
      await openModeration(t, 390, dark: dark);
      expect(t.element(find.text('Анна Орлова')).studio.dark, dark);
      await t.enterText(find.byType(TextField), 'ов');
      await t.pumpAndSettle();
      await _tap(t, find.text('Анкеты'));
      expect(find.text('Анна Орлова'), findsNothing);
      await _tap(t, find.text('Максим Воронцов'));
      expect(find.text('1 из 2'), findsOneWidget);
      expect(t.element(find.text('Максим Воронцов')).studio.dark, dark);
      await _tap(t, find.byTooltip('Следующая анкета'));
      expect(find.text('2 из 2'), findsOneWidget);
      expect(find.text('Нет фото и видео'), findsOneWidget);
      expect(find.textContaining('0 лет'), findsNothing);
      await _tap(t, find.byTooltip('Предыдущая анкета'));
      await _tap(t, find.text('Очередь'));
      expect(
        t.widget<TextField>(find.byType(TextField)).controller?.text,
        'ов',
      );
      expect(find.text('Анна Орлова'), findsNothing);
      await _tap(t, find.text('Все'));
      await _tap(t, find.text('Анна Орлова'));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    });
  }
  testWidgets(
    'Compare current cover and new upload, view fullscreen, cancel decisions',
    (t) async {
      await openModeration(t, 390);
      final writes = <String>[];
      final mock = fixture.handle;
      fixture.handle = (req) async {
        if (req.method != 'GET') writes.add(req.url.pathSegments.last);
        return mock(req);
      };
      addTearDown(() => fixture.handle = mock);
      await _tap(t, find.text('Анна Орлова'));
      final photo = find.byType(CachedNetworkImage);
      expect(
        t.widget<CachedNetworkImage>(photo).imageUrl,
        endsWith('review-1'),
      );
      expect(find.text('Обложка'), findsNothing);
      await _tap(t, find.text('Сейчас в анкете'));
      expect(
        t.widget<CachedNetworkImage>(photo).imageUrl,
        endsWith('review-0'),
      );
      expect(find.text('Обложка'), findsOneWidget);
      await _tap(t, find.text('Новое фото'));
      await _tap(t, find.bySemanticsLabel('Открыть на весь экран'));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await _tap(t, find.byIcon(Icons.close_rounded).first);
      await _tap(t, find.text('Параметры и опыт'));
      expect(
        find.textContaining('84 / 61 / 90', findRichText: true),
        findsOneWidget,
      );
      await _tap(t, find.text('Одобрить'));
      expect(find.text('Одобрить анкету?'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Очередь'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await _tap(t, find.text('Отклонить'));
      expect(find.textContaining('всей анкеты'), findsOneWidget);
      await _tap(t, find.text('Отмена'));
      expect(writes, isEmpty);
    },
  );
  testWidgets('Nominating an existing photo changes the cover, not uploads', (
    t,
  ) async {
    await openModeration(
      t,
      390,
      first: const {
        'photo_urls': [
          'https://example.invalid/review-0',
          'https://example.invalid/review-1',
        ],
        'pending_photo_urls': <String>[],
        'pending_cover_photo_url': 'https://example.invalid/review-1',
      },
    );
    await _tap(t, find.text('Анна Орлова'));
    expect(find.text('Изменения'), findsOneWidget);
    expect(find.text('Новое фото'), findsNothing);
    expect(find.text('Новая обложка'), findsOneWidget);
    await _tap(t, find.text('Сейчас в анкете'));
    expect(find.text('Сейчас на обложке'), findsOneWidget);
  });
  testWidgets('Desktop shortcuts and search are isolated', (t) async {
    await openModeration(t, 1100);
    await _tap(t, find.byType(TextField));
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyEvent(LogicalKeyboardKey.keyR);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await t.enterText(find.byType(TextField), 'Казань');
    await t.pumpAndSettle();
    expect(find.text('1 из 1'), findsOneWidget);
    await _tap(t, find.text('Максим Воронцов').first);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.pumpAndSettle();
    expect(find.text('Одобрить анкету?'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Максим Воронцов'),
      ),
      findsOneWidget,
    );
    await _tap(t, find.text('Отмена'));
    await _tap(t, find.byTooltip('Очистить'));
    expect(find.text('1 из 3'), findsOneWidget);
  });
}
