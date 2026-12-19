// Isolated Studio moderation interactions. Every HTTP request is mocked.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'admin_moderation_review.dart' show openModeration;
import 'public_account_review.dart' as fixture;

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  fixture.setupAccounts();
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
