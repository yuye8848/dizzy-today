// Fake VideoPlayerPlatform for widget tests (build35).
//
// video_player has no test fake in this repo's suite (through
// build34 the ROI / replay tests covered the pure geometry only),
// so the build35 player-level regressions - the eye-zoom latch
// (item B) and the fullscreen route (item C) - bring their own.
// The fake reports one fixed clip (720x1280 display size, 90 s),
// emits the initialized event when the controller subscribes,
// and logs every call so tests can prove the SAME player served
// a whole flow (no second controller created behind a route).

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class FakeVideoPlayerPlatform extends VideoPlayerPlatform {
  int createCount = 0;
  final List<String> calls = [];
  Duration clipDuration = const Duration(seconds: 90);
  Size clipSize = const Size(720, 1280);
  final Map<int, StreamController<VideoEvent>> _events = {};
  final Map<int, Duration> _positions = {};
  int _nextId = 1;

  Duration positionOf(int playerId) => _positions[playerId] ?? Duration.zero;

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    createCount++;
    calls.add('create');
    final id = _nextId++;
    _positions[id] = Duration.zero;
    _events[id] = StreamController<VideoEvent>.broadcast();
    return id;
  }

  // The 6.x interface routes controller creation through
  // createWithOptions when a platform provides it; its default
  // body delegates to create(). Spelled out (without @override,
  // so the fake does not depend on which exact 6.x revision is
  // locked) to keep the delegation explicit.
  Future<int?> createWithOptions(VideoCreationOptions options) =>
      create(options.dataSource);

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final c = _events[playerId]!;
    var emitted = false;
    c.onListen = () {
      if (emitted) return;
      emitted = true;
      c.add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: clipDuration,
        size: clipSize,
        rotationCorrection: 0,
      ));
    };
    return c.stream;
  }

  // video_player 2.14's VideoPlayer widget builds its surface
  // through the platform's buildView - the interface's default
  // throws UnimplementedError, so the fake must provide one.
  @override
  Widget buildView(int playerId) => const SizedBox.expand();

  @override
  Future<void> play(int playerId) async => calls.add('play:$playerId');

  @override
  Future<void> pause(int playerId) async => calls.add('pause:$playerId');

  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      calls.add('looping:$playerId:$looping');

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add('volume:$playerId:$volume');

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      calls.add('speed:$playerId:$speed');

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    _positions[playerId] = position;
    calls.add('seek:$playerId:${position.inMilliseconds}');
  }

  @override
  Future<Duration> getPosition(int playerId) async => positionOf(playerId);

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async =>
      calls.add('mix:$mixWithOthers');

  @override
  Future<void> dispose(int playerId) async => calls.add('dispose:$playerId');
}
