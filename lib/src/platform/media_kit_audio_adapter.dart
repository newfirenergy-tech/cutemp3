import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart' as mk;

import '../domain/player/track.dart';
import 'audio_player_adapter.dart';

class MediaKitAudioAdapter implements AudioPlayerAdapter {
  MediaKitAudioAdapter() : _player = mk.Player();

  final mk.Player _player;

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration> get durationStream => _player.stream.duration;

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<void> get completedStream => _player.stream.completed.where((done) => done).map((_) {});

  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Future<void> open(Track track, {bool play = true}) async {
    final file = File(track.path);
    if (!await file.exists()) {
      throw StateError('파일을 찾을 수 없습니다: ${track.path}');
    }
    await _player.open(mk.Media(track.path), play: play);
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) => _player.setVolume((volume.clamp(0.0, 1.0) * 100));

  @override
  Future<void> dispose() => _player.dispose();
}
