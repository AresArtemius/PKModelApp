// Offline gallery regression tests. Only exporting previews is opt-in.
import 'dart:async';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/catalog/model_data.dart';
import 'package:modelapp/features/catalog/profile_media_viewer.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'editor_review.dart' as fixture;
import 'studio_video_stub.dart';

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _key = ValueKey('media-screen');
const _url = 'https://example.invalid/portrait';

Future<void> _open(
  WidgetTester t,
  Widget page,
  double w, {
  bool dark = false,
  bool large = false,
  String lang = 'ru',
}) async {
  t.view.physicalSize = Size(
    w,
    w == 320
        ? 640
        : w == 768
        ? 1024
        : 844,
  );
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      locale: Locale(lang),
      theme: dark ? StudioPalette.darkTheme : StudioPalette.lightTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(large ? 1.5 : 1)),
                  child: RepaintBoundary(key: _key, child: page),
                ),
              ),
            ),
            child: const Text('Profile'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Profile'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  await t.pump();
}

Future<void> _save(WidgetTester t, String name) async {
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  final image = await screen.toImage();
  try {
    await expectLater(image, matchesGoldenFile('$_dir/Media-After/$name.png'));
  } finally {
    image.dispose();
  }
}

const clip = 'https://example.invalid/video.mp4';
ProfilePortfolio portfolio(
  List<String> photos, {
  List<String> videos = const [clip],
  String? selected,
  String reel = '',
  String name = 'Александра Волкова',
}) => ProfilePortfolio.fromModel(
  ModelVm.fromMap({
    'full_name': name,
    'photo_urls': photos,
    'video_urls': videos,
    'showreel_url': reel,
    'video_preview_urls': photos.isEmpty ? [] : [photos.first],
  }),
  selectedVideo: selected,
);

void main() {
  fixture.setupEditor();
  for (final width in [320, 390, 393, 768, 1440]) {
    testWidgets('gallery $width', (t) async {
      final fake = useVideoStub();
      final image = await t.runAsync(() async {
        final bytes = _dir.isEmpty
            ? (await rootBundle.load(
                'assets/images/auth-hero.jpg',
              )).buffer.asUint8List()
            : await File(
                '$_dir/Three-Frames-A/assets/03-woman.png',
              ).readAsBytes();
        return decodeImageFromList(bytes);
      });
      if (image == null) fail('No offline portrait');
      addTearDown(image.dispose);
      final urls = List.generate(3, (i) => '$_url/$i');
      for (final url in urls) {
        for (final size in [null, 180]) {
          final key = await ResizeImage.resizeIfNeeded(
            size,
            null,
            CachedNetworkImageProvider(url, maxWidth: size),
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
      final ru = width != 768;
      await _open(
        t,
        ProfileMediaViewer(portfolio: portfolio(urls), initialIndex: 1),
        width.toDouble(),
        dark: width == 390 || width == 1440,
        large: width == 320,
        lang: ru ? 'ru' : 'en',
      );
      await t.pumpAndSettle();
      String label(int n) => ru ? 'Фото $n из 3' : 'Photo $n of 3';
      expect(find.text(label(2)), findsOneWidget);
      await _save(t, 'photo-$width');
      await t.tap(find.byType(PageView));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.close), findsNothing);
      await _save(t, 'clean-$width');
      await t.tap(find.byType(PageView));
      await t.pumpAndSettle();
      expect(find.text(label(2)), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('media-item-2')));
      await t.pumpAndSettle();
      expect(find.text(label(3)), findsOneWidget);
      await t.drag(find.byType(PageView), Offset(width * .8, 0));
      await t.pumpAndSettle();
      expect(find.text(label(2)), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pumpAndSettle();
      expect(find.text(label(1)), findsOneWidget);
      expect(fake.urls, isEmpty);
      await t.tap(find.byTooltip(ru ? 'Смотреть видео' : 'Show videos'));
      await t.pump();
      await t.pump();
      expect(fake.urls, [clip]);
      fake.portraitUrl = urls.first;
      fake.position = const Duration(seconds: 12);
      fake.events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 42),
          size: const Size(9, 16),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(fake.playing, isTrue);
      if (width == 390 || width == 393) await _save(t, 'clip-$width');
      await t.tap(find.byType(PageView));
      await t.pump();
      expect(find.byType(Slider), findsNothing);
      await t.tap(find.byType(PageView));
      await t.pump();
      expect(find.byType(Slider), findsOneWidget);
      expect(fake.urls, [clip]);
      await t.tap(find.byTooltip(ru ? 'К фотографиям' : 'Show photos'));
      await t.pumpAndSettle();
      expect(find.text(label(1)), findsOneWidget);
      expect(fake.disposed, 1);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Profile'), findsOneWidget);
    });
  }

  testWidgets('long strip follows selection; stalled player can be retried', (
    t,
  ) async {
    final fake = useVideoStub();
    final urls = List.generate(12, (i) => '$clip?item=$i');
    await _open(
      t,
      ProfileMediaViewer(
        portfolio: portfolio([], videos: urls, selected: urls.last, name: ''),
      ),
      320,
      large: true,
    );
    await t.pump();
    expect(
      find.byKey(const ValueKey('media-item-11')).hitTestable(),
      findsOneWidget,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    await t.pump();
    expect(fake.urls.last, urls[10]);
    expect(find.text('Видео 11 из 12'), findsOneWidget);
    await t.pump(const Duration(seconds: 31));
    await t.pump();
    expect(find.text('Повторить'), findsOneWidget);
    await t.tap(find.text('Повторить'));
    await t.pump();
    expect(fake.urls, [urls.last, urls[10], urls[10]]);
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    expect(fake.disposed, 3);
  });
  testWidgets(
    'multiple clips start at selection, deduplicate showreel and release previous player',
    (t) async {
      final fake = useVideoStub();
      const other = 'https://example.invalid/another.mp4';
      await _open(
        t,
        ProfileMediaViewer(
          portfolio: portfolio(
            [],
            videos: [other, clip],
            reel: clip,
            selected: other,
          ),
        ),
        320,
        large: true,
      );
      expect(fake.urls, [other]);
      expect(find.text('Видео 2 из 2'), findsOneWidget);
      expect(find.byKey(const ValueKey('media-item-2')), findsNothing);
      fake.events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(minutes: 10),
          size: const Size(390, 844),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(fake.playing, isTrue);
      await t.tap(find.byIcon(Icons.volume_up_outlined));
      await t.pump();
      expect(fake.volume, 0);
      await t.tap(find.byKey(const ValueKey('media-item-0')));
      await t.pump();
      await t.pump();
      expect(fake.disposed, 1);
      expect(fake.urls, [other, clip]);
      expect(find.text('Шоурил'), findsOneWidget);
      fake.volume = 1;
      fake.events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 10),
          size: const Size(640, 480),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(fake.volume, 0);
      expect(find.byIcon(Icons.volume_off_outlined), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(fake.disposed, 2);
    },
  );
  // MED-01–03, the last old player. A casting reference clip opened a bare
  // black page: white buttons with no backing, a play button shown while
  // loading and after a failure that could not start a new load, and no
  // link between the button and what the player was doing. The clip now
  // opens in the same viewer as a profile clip.
  testWidgets('a casting reference clip opens in the viewer and can be '
      'retried', (t) async {
    final fake = useVideoStub();
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(
          path: '/start',
          builder: (_, _) => const Scaffold(body: Text('Casting')),
        ),
        ...appRoutes.whereType<GoRoute>().where(
          (r) => r.path == Routes.modelVideo,
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        locale: const Locale('ru'),
        theme: StudioPalette.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    );
    await t.pump();
    unawaited(router.push(Routes.modelVideoLocation('casting'), extra: clip));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.pump();

    expect(find.byType(StudioMediaGallery), findsOneWidget);
    expect(find.text('Видео 1 из 1'), findsOneWidget);
    expect(fake.urls, [clip]);
    // Loading: progress only, nothing that pretends to play or pause.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);

    fake.events.addError(
      PlatformException(code: 'VideoError', message: 'Test error'),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    await t.pump();
    expect(find.text('Не удалось открыть видео'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    await t.tap(find.text('Повторить'));
    await t.pump();
    expect(fake.urls, [clip, clip]);

    fake.events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 42),
        size: const Size(390, 844),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(fake.playing, isTrue);
    expect(find.byType(Slider), findsOneWidget);
    // The button follows the player.
    await t.tap(find.byIcon(Icons.pause_rounded));
    await t.pump();
    await t.pump();
    expect(fake.playing, isFalse);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    expect(find.text('Casting'), findsOneWidget);
    expect(fake.disposed, 2);
  });

  for (final mode in ['white', 'landscape', 'error']) {
    testWidgets('video $mode', (t) async {
      final fake = useVideoStub();
      final wide = mode == 'landscape';
      await _open(
        t,
        ProfileMediaViewer(portfolio: portfolio([], selected: clip)),
        wide ? 1440 : 390,
        dark: !wide,
        lang: wide ? 'en' : 'ru',
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
      if (!wide && mode == 'white') await _save(t, 'loading');
      if (mode == 'error') {
        fake.events.addError(
          PlatformException(code: 'VideoError', message: 'Test error'),
        );
      } else {
        fake.events.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: const Duration(seconds: 42),
            size: wide ? const Size(1920, 1080) : const Size(390, 844),
          ),
        );
      }
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      await t.pump();
      await _save(t, 'video-$mode');
      if (mode == 'error') {
        expect(find.byIcon(Icons.videocam_off_outlined), findsOneWidget);
        expect(fake.playing, isFalse);
        expect(find.byType(Slider), findsNothing);
        await t.tap(find.text('Повторить'));
        await t.pump();
        expect(fake.urls, [clip, clip]);
        fake.events.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: const Duration(seconds: 42),
            size: const Size(390, 844),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(fake.playing, isTrue);
        expect(find.byType(Slider), findsOneWidget);
      } else {
        expect(fake.playing, isTrue);
        await t.tap(find.byIcon(Icons.pause_rounded));
        await t.pump();
        expect(fake.playing, isFalse);
        await t.tap(find.byType(Slider));
        await t.pumpAndSettle();
        expect(fake.position.inSeconds, closeTo(21, 1));
        await t.tap(find.byIcon(Icons.volume_up_outlined));
        await t.pump();
        expect(fake.volume, 0);
        await t.tap(find.byIcon(Icons.play_arrow_rounded));
        await t.pump();
        expect(fake.playing, isTrue);
      }
      await t.tap(find.byIcon(Icons.close));
      await t.pumpAndSettle();
      expect(find.text('Profile'), findsOneWidget);
      expect(fake.disposed, mode == 'error' ? 2 : 1);
    });
  }
}
