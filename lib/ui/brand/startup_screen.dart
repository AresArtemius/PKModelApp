import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Mounted once above the router, never as a route or on warm resume.
class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key, required this.ready, required this.child});

  final Future<void> ready;
  final Widget child;

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen>
    with WidgetsBindingObserver {
  static const _sound = MethodChannel('modelapp/intro');
  static const _canvas = Color(0xff161616);
  bool _ready = false;
  bool _done = false;
  bool _visible = false;
  bool _soundRequested = false;
  VideoPlayerController? _player;
  Timer? _deadline;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.ready.then((_) {
      if (mounted) setState(() => _ready = true);
    });
    _deadline = Timer(const Duration(milliseconds: 1000), _finish);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      _finish();
    } else if (WidgetsBinding.instance.lifecycleState ==
        AppLifecycleState.resumed) {
      _start();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else if (_player != null ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _finish();
    }
  }

  void _start() {
    if (_done || _player != null) return;
    final player = VideoPlayerController.asset(
      'assets/startup/pk-silk.mp4',
      videoPlayerOptions: defaultTargetPlatform == TargetPlatform.android
          ? VideoPlayerOptions(mixWithOthers: true)
          : null,
    );
    _player = player;
    player.addListener(_observe);
    unawaited(_play(player));
  }

  Future<void> _play(VideoPlayerController player) async {
    try {
      await player.setVolume(0);
      if (_done) return;
      await player.initialize();
      if (_done) return;
      // Configure the iOS session *after* video_player selects .playback.
      // Android checks the ringer mode and Do Not Disturb. Fail closed.
      _soundRequested = true;
      bool sound;
      try {
        sound = await _sound.invokeMethod<bool>('prepareSound') ?? false;
      } on Exception {
        sound = false;
      }
      if (_done) return;
      if (sound) await player.setVolume(1);
      if (_done) return;
      _deadline?.cancel();
      _deadline = Timer(const Duration(milliseconds: 2500), _finish);
      setState(() => _visible = true);
      // Let Flutter attach the texture before the first shutter click.
      await WidgetsBinding.instance.endOfFrame;
      if (!_done) await player.play();
    } catch (_) {
      _finish();
    }
  }

  void _observe() {
    final value = _player?.value;
    if (value != null && (value.isCompleted || value.hasError)) _finish();
  }

  void _finish() {
    if (_done) return;
    _release();
    if (mounted) setState(() {});
  }

  void _release() {
    _done = true;
    WidgetsBinding.instance.removeObserver(this);
    _deadline?.cancel();
    final player = _player;
    _player = null;
    if (player != null) {
      player.removeListener(_observe);
      unawaited(_close(player));
    }
  }

  Future<void> _close(VideoPlayerController player) async {
    try {
      await player.dispose().timeout(const Duration(milliseconds: 500));
    } catch (_) {
      // A missing decoder must never prevent navigation.
    }
    try {
      if (_soundRequested && defaultTargetPlatform == TargetPlatform.iOS) {
        await _sound.invokeMethod<void>('restoreSound');
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        // This option is global in the Android plugin, not per player.
        await VideoPlayerPlatform.instance.setMixWithOthers(false);
      }
    } catch (_) {
      // The platform channel might already be detached.
    }
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showIntro = !_done || !_ready;
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        if (_ready)
          ExcludeSemantics(
            excluding: showIntro,
            child: IgnorePointer(ignoring: showIntro, child: widget.child),
          ),
        if (showIntro)
          AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Semantics(
              label: 'PK Management',
              textDirection: TextDirection.ltr,
              child: ColoredBox(
                color: _canvas,
                child: LayoutBuilder(
                  builder: (context, size) {
                    final width = size.maxWidth;
                    final height = size.maxHeight;
                    // Fill phones. Limit cropping of the faces on wider screens.
                    final frameWidth = width / height <= 0.6
                        ? width.clamp(height * 1080 / 2340, double.infinity)
                        : height * 1080 / 2340;
                    if (_done) {
                      final side = frameWidth * 408 / 1080;
                      return Center(
                        child: Image.asset(
                          'assets/images/pk-logo-splash-512.png',
                          width: side,
                          height: side,
                          excludeFromSemantics: true,
                        ),
                      );
                    }
                    if (!_visible) return const SizedBox.expand();
                    return Center(
                      child: ClipRect(
                        child: OverflowBox(
                          minWidth: frameWidth,
                          maxWidth: frameWidth,
                          minHeight: frameWidth * 2340 / 1080,
                          maxHeight: frameWidth * 2340 / 1080,
                          child: VideoPlayer(_player!),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}
