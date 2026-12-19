import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class StudioVideoStub extends VideoPlayerPlatform {
  final streams = <int, StreamController<VideoEvent>>{};
  StreamController<VideoEvent> get events => streams.values.last;
  final urls = <String>[];
  Duration position = Duration.zero;
  double volume = 1;
  int disposed = 0;
  bool playing = false;
  String? portraitUrl;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    urls.add(options.dataSource.uri!);
    streams[urls.length] = StreamController<VideoEvent>(onCancel: () async {});
    return urls.length;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => streams[playerId]!.stream;
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      this.volume = volume;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> pause(int playerId) async => playing = false;
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> play(int playerId) async => playing = true;
  @override
  Future<void> dispose(int playerId) async {
    disposed++;
    await streams[playerId]!.close();
  }

  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      this.position = position;
  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => portraitUrl == null
      ? const ColoredBox(color: Colors.white, child: SizedBox.expand())
      : Image(
          image: CachedNetworkImageProvider(portraitUrl!),
          fit: BoxFit.contain,
        );
}

StudioVideoStub useVideoStub() {
  final previous = VideoPlayerPlatform.instance;
  final fake = StudioVideoStub();
  VideoPlayerPlatform.instance = fake;
  addTearDown(() async {
    VideoPlayerPlatform.instance = previous;
    for (final stream in fake.streams.values) {
      await stream.close();
    }
  });
  return fake;
}
