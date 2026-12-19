// Standalone offline layout audit. Never approve or reject a real request.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';
import 'admin_review.dart' show mountAdmin;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = String.fromEnvironment(
  'MODERATION_FOLDER',
  defaultValue: 'Moderation-After',
);
const _photo = 'https://example.invalid/review-';
const _rpc = 'pending_profiles_for_moderation';
const _profile = {
  'id': 'anna',
  'user_id': 'guest',
  'full_name': 'Анна Орлова',
  'city': 'Москва',
  'country': 'Россия',
  'height': 175,
  'age': 24,
  'status': 'pending',
  'created_at': '2026-12-15T10:00:00Z',
  'photo_urls': ['${_photo}0'],
  'cover_photo_url': '${_photo}0',
  'has_pending_media': true,
  'pending_photo_urls': ['${_photo}1'],
  'bust': 84,
  'waist': 61,
  'hips': 90,
  'shoe_size': 38,
  'experience': 'Лукбуки и каталоги',
};
const _rows = [
  _profile,
  {
    'id': 'max',
    'user_id': 'guest2',
    'full_name': 'Максим Воронцов',
    'city': 'Казань',
    'height': 186,
    'age': 28,
    'status': 'pending',
    'photo_urls': ['${_photo}2'],
    'video_urls': [
      'https://example.invalid/video1',
      'https://example.invalid/video2',
    ],
  },
  {
    'id': 'alex',
    'user_id': 'guest3',
    'full_name': 'Александра Кузнецова-Смирнова',
    'city': 'Санкт-Петербург',
    'height': 174,
    'status': 'pending',
  },
];

Future<void> _portraits(WidgetTester t) async {
  const files = ['03-woman.png', '03-woman.png', '02-man.png'];
  for (var i = 0; i < files.length; i++) {
    final image = await t.runAsync(() async {
      final bytes = _dir.isEmpty
          ? (await rootBundle.load(
              'assets/images/auth-hero.jpg',
            )).buffer.asUint8List()
          : await File('$_dir/Three-Frames-A/assets/${files[i]}').readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 450);
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    });
    if (image == null) fail('Missing local portrait');

    addTearDown(image.dispose);
    for (final (size, disk) in <(int?, int?)>[
      (280, 280),
      (540, 900),
      (900, 1400),
      (null, null),
    ]) {
      final key = await ResizeImage.resizeIfNeeded(
        size,
        null,
        CachedNetworkImageProvider('$_photo$i', maxWidth: disk),
      ).obtainKey(ImageConfiguration.empty);
      imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image.clone())),
        ),
      );
      addTearDown(() => imageCache.evict(key));
    }
  }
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

Future<void> openModeration(
  WidgetTester t,
  int width, {
  bool dark = true,
  String lang = 'ru',
  Map<String, Object> first = const {},
}) async {
  await _portraits(t);
  await mountAdmin(
    t,
    Routes.moderationAdmin,
    width: width.toDouble(),
    dark: dark,
    lang: lang,
    data: {
      _rpc: [
        {..._profile, ...first},
        ..._rows.skip(1),
      ],
    },
  );
}

void main() {
  fixture.setupAccounts();
  for (final width in [320, 390, 768, 900, 1024, 1099, 1100, 1280, 1440]) {
    _review('queue $width', (t) async {
      await openModeration(
        t,
        width,
        lang: width == 768 ? 'en' : 'ru',
        dark: width != 1024,
      );
      await _record(t, 'queue-$width');
      expect(find.text('Анна Орлова'), findsWidgets);
    });
  }
  for (final width in [320, 390]) {
    _review('details and cancel $width', (t) async {
      await openModeration(t, width);
      await t.tap(find.text('Анна Орлова').first);
      await _record(t, 'details-$width');
      await t.ensureVisible(find.text('Отклонить').first);
      await t.pumpAndSettle();
      await t.tap(find.text('Отклонить').first);
      await _record(t, 'reason-$width');
      expect(find.text('Причина отказа'), findsOneWidget);
      await t.tap(find.text('Отклонить').last);
      await t.pumpAndSettle();
      expect(find.text('Выберите или напишите причину'), findsOneWidget);
      t.view.viewInsets = const FakeViewPadding(bottom: 270);
      addTearDown(t.view.resetViewInsets);
      await t.showKeyboard(find.byType(TextField).last);
      await _record(t, 'keyboard-$width');
      expect(find.byType(TextField).last.hitTestable(), findsOneWidget);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await t.tap(find.text('Отмена'));
      await t.pumpAndSettle();
      expect(find.text('Причина отказа'), findsNothing);
    });
  }
  _review('light queue and review', (t) async {
    await openModeration(t, 390, dark: false);
    await _record(t, 'queue-390-light');
    await t.tap(find.text('Анна Орлова'));
    await _record(t, 'details-390-light');
    await t.tap(find.text('Сейчас в анкете'));
    await _record(t, 'existing-390-light');
    expect(find.text('Обложка'), findsOneWidget);
    await t.tap(find.text('Одобрить'));
    await _record(t, 'approve-390-light');
    expect(find.text('Одобрить анкету?'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Следующая анкета'));
    await _record(t, 'next-390-light');
    expect(find.text('Максим Воронцов'), findsOneWidget);
  });
  _review('city and filter', (t) async {
    await openModeration(t, 390, dark: false);
    await t.enterText(find.byType(TextField).first, 'Казань');
    await _record(t, 'search-390');
    expect(find.text('Анна Орлова'), findsNothing);
    expect(find.text('Максим Воронцов'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '');
    await t.pumpAndSettle();
    final chip = find.text('Новые медиа').first;
    await t.ensureVisible(chip);
    await t.pumpAndSettle();
    await t.tap(chip);
    await _record(t, 'filter-390');
    expect(find.text('Максим Воронцов'), findsNothing);
    expect(find.text('Анна Орлова'), findsOneWidget);
  });
  _review('desktop navigation', (t) async {
    await openModeration(t, 1440);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await _record(t, 'next-1440');
    expect(find.text('Максим Воронцов'), findsNWidgets(2));
    await t.sendKeyEvent(LogicalKeyboardKey.keyR);
    await _record(t, 'reason-1440');
    expect(find.text('Причина отказа'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(find.text('Причина отказа'), findsNothing);
  });
  for (final mode in ['denied', 'empty', 'offline']) {
    _review('queue $mode', (t) async {
      await mountAdmin(
        t,
        Routes.moderationAdmin,
        dark: true,
        admin: mode != 'denied',
        empty: mode == 'empty',
        offline: mode == 'offline',
      );
      await _record(t, 'queue-$mode');
      final label = switch (mode) {
        'denied' => 'Только для администраторов',
        'empty' => 'Заявок нет',
        _ => 'Не удалось загрузить очередь',
      };
      expect(find.text(label), findsOneWidget);
      expect(find.text('Александра Кузнецова-Смирнова'), findsNothing);
    });
  }
}
