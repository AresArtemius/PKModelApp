import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../ui/brand/studio_theme.dart';

class ProfileVideoPlayer extends StatefulWidget {
  const ProfileVideoPlayer({
    super.key,
    required this.url,
    required this.clean,
    required this.muted,
    required this.onMuteChanged,
  });
  final String url;
  final bool clean;
  final bool muted;
  final ValueChanged<bool> onMuteChanged;
  @override
  State<ProfileVideoPlayer> createState() => _ProfileVideoPlayerState();
}

class _ProfileVideoPlayerState extends State<ProfileVideoPlayer> {
  VideoPlayerController? player;
  Timer? deadline;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    start();
  }

  @override
  void dispose() {
    deadline?.cancel();
    player?.dispose();
    super.dispose();
  }

  void fail(VideoPlayerController controller) {
    if (!mounted || controller != player) return;
    deadline?.cancel();
    player = null;
    controller.dispose();
    setState(() => failed = true);
  }

  Future<void> start() async {
    final url = Uri.tryParse(widget.url);
    if (url == null) {
      failed = true;
      return;
    }
    final controller = VideoPlayerController.networkUrl(url);
    player = controller;
    deadline = Timer(const Duration(seconds: 30), () => fail(controller));
    try {
      await controller.initialize();
      if (!mounted || player != controller) return;
      deadline?.cancel();
      await controller.setLooping(true);
      if (!mounted || player != controller) return;
      if (widget.muted) await controller.setVolume(0);
      if (!mounted || player != controller) return;
      try {
        await controller.play();
      } catch (_) {
        // A browser may require a separate user action to start playback.
        if (mounted && player == controller) await controller.pause();
      }
    } catch (_) {
      fail(controller);
    }
  }

  void retry() {
    deadline?.cancel();
    player?.dispose();
    setState(() {
      failed = false;
    });
    start();
  }

  Future<void> command(Future<void> Function() action) async {
    final current = player;
    if (current == null) return;
    try {
      await action();
    } catch (_) {
      fail(current);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final controller = player;
    final error = MediaLoadFailure(video: true, retry: retry);
    if (failed || controller == null) return error;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      child: IgnorePointer(child: VideoPlayer(controller)),
      builder: (context, value, video) {
        if (value.hasError) return error;
        if (!value.isInitialized) {
          return Center(child: CircularProgressIndicator(color: c.accent));
        }
        return Column(
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: value.aspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      video!,
                      if (value.isBuffering)
                        const Center(
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            backgroundColor: Colors.black54,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (!widget.clean)
              Container(
                margin: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                constraints: const BoxConstraints(maxWidth: 580),
                decoration: BoxDecoration(
                  color: c.veil,
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: value.isPlaying
                          ? (ru ? 'Пауза' : 'Pause')
                          : (ru ? 'Воспроизвести' : 'Play'),
                      icon: Icon(
                        value.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: c.ink,
                      ),
                      onPressed: () => command(
                        value.isPlaying ? controller.pause : controller.play,
                      ),
                    ),
                    Expanded(
                      child: _Timeline(
                        value: value,
                        seek: (at) => command(() => controller.seekTo(at)),
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        widget.muted
                            ? Icons.volume_off_outlined
                            : Icons.volume_up_outlined,
                        color: c.ink,
                        size: 21,
                      ),
                      tooltip: widget.muted
                          ? (ru ? 'Включить звук' : 'Unmute')
                          : (ru ? 'Выключить звук' : 'Mute'),
                      onPressed: () {
                        final muted = !widget.muted;
                        widget.onMuteChanged(muted);
                        command(() => controller.setVolume(muted ? 0 : 1));
                      },
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Timeline extends StatefulWidget {
  const _Timeline({required this.value, required this.seek});
  final VideoPlayerValue value;
  final ValueChanged<Duration> seek;
  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  double? drag;
  String stamp(double ms) {
    final d = Duration(milliseconds: ms.round());
    return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final max = widget.value.duration.inMilliseconds.toDouble();
    final value = (drag ?? widget.value.position.inMilliseconds.toDouble())
        .clamp(0.0, max);
    final style = TextStyle(
      color: c.ink,
      fontSize: 12,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      children: [
        Text(stamp(value), style: style),
        Expanded(
          flex: 5,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              min: 0,
              max: max,
              value: value,
              activeColor: c.accent,
              inactiveColor: c.muted.withValues(alpha: .42),
              semanticFormatterCallback: stamp,
              onChanged: (v) => setState(() => drag = v),
              onChangeEnd: (v) {
                widget.seek(Duration(milliseconds: v.round()));
                setState(() => drag = null);
              },
            ),
          ),
        ),
        Text(stamp(max), style: style),
      ],
    );
  }
}

class MediaLoadFailure extends StatelessWidget {
  const MediaLoadFailure({super.key, required this.video, required this.retry});
  final bool video;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              video ? Icons.videocam_off_outlined : Icons.broken_image_outlined,
              size: 32,
              color: c.muted,
            ),
            const SizedBox(height: 10),
            Text(
              video
                  ? (ru ? 'Не удалось открыть видео' : 'Could not load video')
                  : (ru ? 'Не удалось открыть фото' : 'Could not load photo'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.ink,
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh),
              label: Text(ru ? 'Повторить' : 'Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
