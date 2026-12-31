import 'track.dart';

enum PlayerStatus { idle, loading, playing, paused, error }

enum RepeatMode { off, one, all }

class PlaybackState {
  const PlaybackState({
    this.status = PlayerStatus.idle,
    this.currentTrack,
    this.queue = const [],
    this.currentIndex = -1,
    this.positionMs = 0,
    this.durationMs = 0,
    this.volume = 1.0,
    this.muted = false,
    this.repeatMode = RepeatMode.off,
    this.shuffle = false,
    this.errorMessage,
  });

  final PlayerStatus status;
  final Track? currentTrack;
  final List<Track> queue;
  final int currentIndex;
  final int positionMs;
  final int durationMs;
  final double volume;
  final bool muted;
  final RepeatMode repeatMode;
  final bool shuffle;
  final String? errorMessage;

  bool get hasTrack => currentTrack != null;
  bool get isPlaying => status == PlayerStatus.playing;

  PlaybackState copyWith({
    PlayerStatus? status,
    Track? currentTrack,
    bool clearCurrentTrack = false,
    List<Track>? queue,
    int? currentIndex,
    int? positionMs,
    int? durationMs,
    double? volume,
    bool? muted,
    RepeatMode? repeatMode,
    bool? shuffle,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PlaybackState(
      status: status ?? this.status,
      currentTrack: clearCurrentTrack ? null : (currentTrack ?? this.currentTrack),
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      volume: volume ?? this.volume,
      muted: muted ?? this.muted,
      repeatMode: repeatMode ?? this.repeatMode,
      shuffle: shuffle ?? this.shuffle,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  static const initial = PlaybackState();
}
