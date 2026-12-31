import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/db/track_repository.dart';
import '../../data/library/library_service.dart';
import '../../platform/audio_player_adapter.dart';
import 'playback_state.dart';
import 'track.dart';

final playerControllerProvider = StateNotifierProvider<PlayerController, PlaybackState>((ref) {
  return PlayerController(ref);
});

class PlayerController extends StateNotifier<PlaybackState> {
  PlayerController(this._ref) : super(PlaybackState.initial) {
    _bind();
  }

  final Ref _ref;
  late final AudioPlayerAdapter _audio = _ref.read(audioAdapterProvider);
  late final TrackRepository _tracks = _ref.read(trackRepositoryProvider);
  final _rng = Random();

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<void>? _doneSub;
  StreamSubscription<String>? _errSub;

  void _bind() {
    _posSub = _audio.positionStream.listen((p) {
      state = state.copyWith(positionMs: p.inMilliseconds);
    });
    _durSub = _audio.durationStream.listen((d) {
      state = state.copyWith(durationMs: d.inMilliseconds);
      if (state.currentTrack != null && state.currentTrack!.durationMs <= 0 && d.inMilliseconds > 0) {
        _tracks.updateDuration(state.currentTrack!.id, d.inMilliseconds);
      }
    });
    _playingSub = _audio.playingStream.listen((playing) {
      if (state.status == PlayerStatus.loading || state.status == PlayerStatus.error) return;
      state = state.copyWith(status: playing ? PlayerStatus.playing : PlayerStatus.paused);
    });
    _doneSub = _audio.completedStream.listen((_) => _handleCompleted());
    _errSub = _audio.errorStream.listen((msg) {
      if (msg.contains('.lrc') || msg.contains('external file')) return;
      state = state.copyWith(status: PlayerStatus.error, errorMessage: msg);
    });
  }

  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    final nextQueue = queue ?? (state.queue.isEmpty ? [track] : state.queue);
    final index = nextQueue.indexWhere((t) => t.id == track.id);
    state = state.copyWith(
      status: PlayerStatus.loading,
      queue: nextQueue,
      currentIndex: index >= 0 ? index : 0,
      currentTrack: track,
      positionMs: 0,
      durationMs: track.durationMs,
      clearError: true,
    );
    try {
      await _audio.open(track);
      await _audio.setVolume(state.muted ? 0 : state.volume);
      state = state.copyWith(status: PlayerStatus.playing);
      await _tracks.saveAppState('last_track_hash', track.contentHash);

      final currentInRepo = await _tracks.getById(track.id);
      final hasLyrics = (currentInRepo?.lyrics != null && currentInRepo!.lyrics!.isNotEmpty) || currentInRepo?.hasLyrics == true;
      if (!hasLyrics) {
        _ref.read(libraryServiceProvider).extractLyricsInBackground(
          track,
          LibraryService.defaultModelPath,
        );
      }
    } catch (e) {
      state = state.copyWith(status: PlayerStatus.error, errorMessage: e.toString());
      await _tracks.markMissing(track.id, true);
    }
  }

  Future<void> playTracks(List<Track> tracks, {int startIndex = 0}) async {
    if (tracks.isEmpty) return;
    final index = startIndex.clamp(0, tracks.length - 1);
    await playTrack(tracks[index], queue: tracks);
  }

  Future<void> stop() async {
    await _audio.pause();
    state = state.copyWith(status: PlayerStatus.idle, clearCurrentTrack: true, positionMs: 0);
  }

  Future<void> togglePlayPause() async {
    if (!state.hasTrack) return;
    if (state.isPlaying) {
      await _audio.pause();
    } else {
      await _audio.play();
    }
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    if (state.repeatMode == RepeatMode.one && state.currentTrack != null) {
      await playTrack(state.currentTrack!, queue: state.queue);
      return;
    }
    final nextIndex = _nextIndex();
    if (nextIndex == null) {
      await _audio.pause();
      await _audio.seek(Duration.zero);
      state = state.copyWith(status: PlayerStatus.paused, positionMs: 0);
      return;
    }
    await playTrack(state.queue[nextIndex], queue: state.queue);
  }

  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    if (state.positionMs > 3000 && state.currentTrack != null) {
      await seek(Duration.zero);
      return;
    }
    final prev = state.shuffle
        ? _randomDifferentIndex()
        : (state.currentIndex - 1 >= 0 ? state.currentIndex - 1 : (state.repeatMode == RepeatMode.all ? state.queue.length - 1 : 0));
    await playTrack(state.queue[prev], queue: state.queue);
  }

  int? _nextIndex() {
    if (state.shuffle) return _randomDifferentIndex();
    final nextIndex = state.currentIndex + 1;
    if (nextIndex < state.queue.length) return nextIndex;
    if (state.repeatMode == RepeatMode.all) return 0;
    return null;
  }

  int _randomDifferentIndex() {
    if (state.queue.length <= 1) return state.currentIndex < 0 ? 0 : state.currentIndex;
    int idx;
    do {
      idx = _rng.nextInt(state.queue.length);
    } while (idx == state.currentIndex);
    return idx;
  }

  Future<void> seek(Duration position) async {
    await _audio.seek(position);
    state = state.copyWith(positionMs: position.inMilliseconds);
  }

  Future<void> setVolume(double value) async {
    final v = value.clamp(0.0, 1.0);
    state = state.copyWith(volume: v, muted: v == 0 ? state.muted : false);
    await _audio.setVolume(state.muted ? 0 : v);
  }

  Future<void> toggleMute() async {
    final muted = !state.muted;
    state = state.copyWith(muted: muted);
    await _audio.setVolume(muted ? 0 : state.volume);
  }

  void toggleShuffle() => state = state.copyWith(shuffle: !state.shuffle);

  void cycleRepeat() {
    final next = switch (state.repeatMode) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };
    state = state.copyWith(repeatMode: next);
  }

  void refreshTrack(Track updated) {
    final nextQueue = state.queue.map((t) => t.id == updated.id ? updated : t).toList();
    final isCurrent = state.currentTrack?.id == updated.id;
    state = state.copyWith(
      queue: nextQueue,
      currentTrack: isCurrent ? updated : null,
    );
  }

  Future<void> _handleCompleted() async {
    await next();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _playingSub?.cancel();
    _doneSub?.cancel();
    _errSub?.cancel();
    super.dispose();
  }
}
