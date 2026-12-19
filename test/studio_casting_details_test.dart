import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/castings/casting_model.dart';
import 'package:modelapp/features/castings/casting_page.dart';
import 'package:modelapp/features/castings/casting_reference_media.dart';
import 'package:modelapp/features/castings/casting_requirements.dart';
import 'package:modelapp/ui/brand/brand_theme.dart';

import 'casting_requirements_test.dart' as roles;
import 'casting_responses_test.dart' as fixtures;

const _video = 'https://example.invalid/studio.mp4';
const _file = 'Памятка для участников.pdf';
const _long = 'Главная роль в съёмке весенней коллекции';
const _other = 'Главная роль в съёмке летней коллекции';

class _MediaService extends fixtures.FakeService {
  _MediaService({int extraFiles = 0, String? photo}) {
    items = [
      CastingModel.fromMap({
        'id': 'main',
        'title': 'Весенняя кампания',
        'description': 'Москва · Съёмка для каталога',
        'dates': ['2027-01-21'],
        'fee': '25 000 ₽',
        'reference_media': [
          if (photo != null)
            {'kind': 'image', 'url': photo, 'name': 'Свет в студии'},
          {'kind': 'video', 'url': _video, 'name': 'Пластика в кадре'},
          {
            'kind': 'file',
            'url': 'https://example.invalid/brief.pdf',
            'name': _file,
          },
          for (int i = 1; i <= extraFiles; i++)
            {
              'kind': 'file',
              'url': 'https://example.invalid/brief-$i.pdf',
              'name': 'Документ $i',
            },
        ],
      }),
    ];
  }
  final changes = <List<CastingReferenceMedia>>[];
  final saved = Completer<void>();
  @override
  Future<void> setReferenceMedia({
    required String castingId,
    required List<CastingReferenceMedia> referenceMedia,
  }) {
    changes.add(referenceMedia);
    return saved.future;
  }
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _snapshot(WidgetTester tester, String name) async {
  const folder = String.fromEnvironment('STUDIO_PREVIEWS');
  if (folder.isEmpty) return;
  final screen = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('casting-screen')),
  );
  final image = await screen.toImage(
    pixelRatio: screen.size.width < 900 ? 2 : 1,
  );
  try {
    await expectLater(
      image,
      matchesGoldenFile('$folder/Casting-After/$name.png'),
    );
  } finally {
    image.dispose();
  }
}

void main() {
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
  });
  for (final brightness in Brightness.values) {
    for (final width in [390.0, 1440.0]) {
      testWidgets('references ${brightness.name} at $width', (tester) async {
        await fixtures.showPage(
          tester,
          _MediaService(),
          width: width,
          brightness: brightness,
        );
        await _snapshot(
          tester,
          'references-${brightness.name}-${width.toInt()}',
        );
      });
    }
    testWidgets('participants ${brightness.name}', (tester) async {
      final service = fixtures.FakeService();
      await fixtures.showPage(tester, service, brightness: brightness);
      await _tap(tester, find.text('Выбрать участников'));
      await _tap(tester, find.widgetWithText(CheckboxListTile, 'Анна'));
      await _snapshot(tester, 'participants-${brightness.name}-390');
      expect(service.sends, isEmpty);
    });
  }
  for (final width in [320.0, 900.0, 1440.0]) {
    testWidgets('media routes, failed attachment and permissions at $width', (
      tester,
    ) async {
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger = tester.binding.defaultBinaryMessenger;
      final opened = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        opened.add(call.arguments['url'] as String);
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final service = _MediaService();
      final router = await fixtures.showPage(
        tester,
        service,
        width: width,
        scale: 1.5,
        height: 660,
        routes: [
          GoRoute(
            path: Routes.castings,
            builder: (_, _) => const CastingPage(),
          ),
          GoRoute(
            path: Routes.modelVideo,
            builder: (_, state) => Scaffold(body: Text(state.extra as String)),
          ),
        ],
      );
      expect(find.byTooltip('Убрать референс: $_file'), findsNothing);
      final file = find.text(_file);
      if (width == 900) {
        await tester.scrollUntilVisible(
          file,
          260,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('main')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
      }
      await _tap(tester, file);
      expect(opened, ['https://example.invalid/brief.pdf']);
      expect(
        find.textContaining('Не удалось открыть референс'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Пластика в кадре'));
      expect(find.text(_video), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(service.sends, isEmpty);
    });
  }
  testWidgets('stage picker scrolls at 150% and can be cancelled', (
    tester,
  ) async {
    final service = fixtures.FakeService();
    await fixtures.showPage(
      tester,
      service,
      admin: true,
      width: 1440,
      height: 480,
      scale: 1.5,
      brightness: Brightness.dark,
    );
    await _tap(tester, find.text('Сменить этап'));
    final completed = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Завершён'),
    );
    await tester.ensureVisible(completed);
    await tester.pumpAndSettle();
    expect(completed.hitTestable(), findsOneWidget);
    await _tap(tester, find.text('Отмена'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Приём заявок'), findsWidgets);
    expect(service.sends, isEmpty);
  });
  testWidgets(
    'remove reference: cancel, prevent repeat, no false success on failure',
    (tester) async {
      final service = _MediaService();
      await fixtures.showPage(tester, service, width: 1440, admin: true);
      final remove = find.byTooltip('Убрать референс: $_file');
      await _tap(tester, remove);
      await _tap(tester, find.text('Отмена'));
      expect(service.changes, isEmpty);
      await _tap(tester, remove);
      await tester.tap(find.text('Убрать'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(service.changes.single.single.url, _video);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.close_rounded).first,
            )
            .onPressed,
        isNull,
      );
      service.saved.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Референсы обновлены'), findsNothing);
      expect(find.text(_file), findsOneWidget);
    },
  );
  testWidgets('long reference list collapses without hiding participation', (
    tester,
  ) async {
    final service = _MediaService(extraFiles: 5);
    await fixtures.showPage(tester, service, width: 390);
    expect(find.text('Документ 5'), findsNothing);
    expect(find.text('Выбрать участников').hitTestable(), findsOneWidget);
    await _tap(tester, find.text('Все референсы (7)'));
    expect(find.text('Документ 5'), findsOneWidget);
    await _tap(tester, find.text('Свернуть'));
    expect(find.text('Документ 5'), findsNothing);
    expect(service.sends, isEmpty);
  });
  for (final width in [390.0, 1440.0]) {
    testWidgets('photo reference opens full screen and returns at $width', (
      tester,
    ) async {
      const url = 'https://example.invalid/studio.jpg';
      // Preload the app's own image for the cover, thumbnail and viewer.
      final data = await rootBundle.load('assets/images/auth-hero.jpg');
      final image = await tester.runAsync(
        () => decodeImageFromList(data.buffer.asUint8List()),
      );
      if (image == null) fail('Could not decode the studio fixture');
      addTearDown(image.dispose);
      for (final size in [null, 200, 216, 900, 1600]) {
        final provider = ResizeImage.resizeIfNeeded(
          size,
          null,
          CachedNetworkImageProvider(url, maxWidth: size == 216 ? 432 : null),
        );
        final key = await provider.obtainKey(ImageConfiguration.empty);
        imageCache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image.clone())),
          ),
        );
        addTearDown(() => imageCache.evict(key));
      }
      final service = _MediaService(photo: url);
      await fixtures.showPage(
        tester,
        service,
        width: width,
        height: 960,
        brightness: width == 390 ? Brightness.light : Brightness.dark,
        routes: [
          GoRoute(
            path: Routes.castings,
            builder: (_, _) => const CastingPage(),
          ),
          GoRoute(
            path: Routes.castingReference,
            builder: (_, state) => CastingReferenceLightboxPage(
              item: state.extra as CastingReferenceMedia,
            ),
          ),
        ],
      );
      await _snapshot(tester, 'photo-${width.toInt()}');
      await _tap(tester, find.text('Свет в студии'));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await _tap(tester, find.byIcon(Icons.close_rounded));
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.text('Свет в студии'), findsOneWidget);
    });
  }
  for (final language in ['ru', 'en']) {
    testWidgets('long role names with 150% text at 320 ($language)', (
      tester,
    ) async {
      final ru = language == 'ru';
      final service = fixtures.FakeService()
        ..items = [
          roles.example([
            CastingRole(_long, roles.model.rules),
            CastingRole(_other, roles.model.rules),
          ]),
        ];
      await fixtures.showPage(
        tester,
        service,
        width: 320,
        height: 568,
        scale: 1.5,
        language: language,
        brightness: ru ? Brightness.light : Brightness.dark,
        profiles: [
          roles.examples.first.copyWith(fullName: 'Александра Григорьева'),
        ],
      );
      await _tap(tester, find.textContaining('· Александра'));
      final send = find.widgetWithText(FilledButton, ru ? 'Отправить' : 'Send');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      await _tap(tester, find.text(_other).last);
      final selected = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(_other),
      );
      await tester.ensureVisible(selected);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(selected).overflow,
        isNot(TextOverflow.ellipsis),
      );
      await _tap(tester, send);
      expect(service.sentRoles, {'a': _other});
    });
  }
}
