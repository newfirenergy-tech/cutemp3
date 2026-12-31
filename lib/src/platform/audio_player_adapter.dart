import '../domain/player/track.dart';

abstract class AudioPlayerAdapter {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<void> get completedStream;
  Stream<String> get errorStream;

  Future<void> open(Track track, {bool play = true});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume); // 0.0 - 1.0
  Future<void> dispose();
}
