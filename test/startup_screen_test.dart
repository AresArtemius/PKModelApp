import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/ui/brand/startup_screen.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _Player extends VideoPlayerPlatform {
  // Use a cancellation future created in the test zone, so Flutter's fake
  // clock can drain the platform dispose call without real-time sleeps.
  final events = StreamController<VideoEvent>(onCancel: () async {});
  final mix = <bool>[];
  final volumes = <double>[];
  int creates = 0;
  int releases = 0;
  int plays = 0;
  String? asset;
  bool stalled = false;

  @override
  Future<void> init() async {}

  @override
  Future<void> setMixWithOthers(bool value) async => mix.add(value);

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    creates++;
    asset = options.dataSource.asset;
    return 17;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    if (!stalled) {
      events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 2),
          size: const Size(1080, 2340),
        ),
      );
    }
    return events.stream;
  }

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      volumes.add(volume);

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> play(int playerId) async {
    plays++;
  }

  @override
  Future<void> dispose(int playerId) async {
    releases++;
  }

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.expand();

  void finish() => events.add(VideoEvent(eventType: VideoEventType.completed));
}

void main() {
  const sound = MethodChannel('modelapp/intro');
  const app = SizedBox(key: ValueKey('destination'));
  late _Player player;
  late Completer<void> ready;
  late List<String> calls;

  Future<void> start(
    WidgetTester tester, {
    bool? audible = false,
    bool reduced = false,
    bool waiting = false,
    bool stalled = false,
  }) async {
    ready = Completer<void>();
    if (!waiting) ready.complete();
    player = _Player()..stalled = stalled;
    calls = [];
    final original = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = player;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(sound, (call) async {
      calls.add(call.method);
      if (audible == null) throw PlatformException(code: 'unavailable');
      return audible;
    });
    addTearDown(() {
      VideoPlayerPlatform.instance = original;
      messenger.setMockMethodCallHandler(sound, null);
      debugDefaultTargetPlatformOverride = null;
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: StartupScreen(ready: ready.future, child: app),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets(
    'Cold start plays Silk once; app mounts under it and keeps its state',
    (tester) async {
      await start(tester, audible: true);
      expect(player.asset, 'assets/startup/pk-silk.mp4');
      expect(player.volumes, [0, 1]);
      expect(player.plays, 1);
      expect(find.byType(VideoPlayer), findsOneWidget);
      final destination = tester.element(find.byWidget(app));
      player.finish();
      await tester.pumpAndSettle();
      expect(find.byType(VideoPlayer), findsNothing);
      expect(tester.element(find.byWidget(app)), same(destination));
      expect(player.releases, 1);
      expect(player.mix, [true, false]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(player.creates, 1);
      expect(player.plays, 1);
    },
  );

  for (final sound in [false, null]) {
    testWidgets('Silent or unavailable sound policy ($sound) stays muted', (
      tester,
    ) async {
      await start(tester, audible: sound, waiting: true);
      expect(player.plays, 1);
      expect(player.volumes, [0]);
      expect(find.byWidget(app), findsNothing);
      player.finish();
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      ready.complete();
      await tester.pumpAndSettle();
      expect(find.byWidget(app), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });
  }

  testWidgets('Interrupting iOS playback restores session without replay', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await start(tester, audible: true, waiting: true);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    ready.complete();
    await tester.pumpAndSettle();
    expect(player.plays, 1);
    expect(player.releases, 1);
    expect(calls, ['prepareSound', 'restoreSound']);
    expect(find.byType(VideoPlayer), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Reduced motion never starts video or sound', (tester) async {
    await start(tester, reduced: true);
    expect(player.creates, 0);
    expect(calls, isEmpty);
    expect(find.byWidget(app), findsOneWidget);
  });

  for (final stalled in [true, false]) {
    testWidgets(
      'Timeout during ${stalled ? "initialization" : "playback"} releases the app',
      (tester) async {
        await start(tester, stalled: stalled);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(player.releases, 1);
        expect(find.byType(VideoPlayer), findsNothing);
        expect(find.byWidget(app), findsOneWidget);
      },
    );
  }
}
