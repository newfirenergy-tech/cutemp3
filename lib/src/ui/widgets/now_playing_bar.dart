import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../domain/player/player_controller.dart';
import '../../domain/player/playback_state.dart';

final equalizerSpeedProvider = StateProvider<double>((ref) => 1.0);

class NowPlayingBar extends ConsumerStatefulWidget {
  const NowPlayingBar({super.key, required this.state});
  final PlaybackState state;

  @override
  ConsumerState<NowPlayingBar> createState() => _NowPlayingBarState();
}

class _NowPlayingBarState extends ConsumerState<NowPlayingBar> with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  static final Map<String, List<double>> _envelopeCache = {};
  static final Set<String> _loadingEnvelopes = {};

  final List<double> _smoothedBands = List<double>.filled(42, 0.15);
  int _lastPositionMs = 0;
  final Stopwatch _posStopwatch = Stopwatch();

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );
    _lastPositionMs = widget.state.positionMs;
    if (widget.state.isPlaying) {
      _posStopwatch.start();
      _animController.repeat();
    }
    _ensureEnvelope(widget.state.currentTrack?.path);
    _loadEqSpeed();
  }

  Future<void> _loadEqSpeed() async {
    try {
      final saved = await ref.read(trackRepositoryProvider).readAppState('eq_speed');
      if (saved != null && mounted) {
        final v = double.tryParse(saved);
        if (v != null) {
          ref.read(equalizerSpeedProvider.notifier).state = v.clamp(0.3, 3.0);
        }
      }
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant NowPlayingBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.positionMs != oldWidget.state.positionMs) {
      _lastPositionMs = widget.state.positionMs;
      _posStopwatch
        ..reset()
        ..start();
    }
    if (widget.state.currentTrack?.path != oldWidget.state.currentTrack?.path) {
      _ensureEnvelope(widget.state.currentTrack?.path);
    }
    if (widget.state.isPlaying != oldWidget.state.isPlaying) {
      if (widget.state.isPlaying) {
        _posStopwatch
          ..reset()
          ..start();
        _animController.repeat();
      } else {
        _posStopwatch.stop();
        _animController.stop();
      }
    }
  }

  Future<void> _ensureEnvelope(String? path) async {
    if (path == null || path.isEmpty) return;
    if (_envelopeCache.containsKey(path) || _loadingEnvelopes.contains(path)) return;
    _loadingEnvelopes.add(path);
    try {
      if (!await File(path).exists()) return;
      final res = await Process.run(
        'ffmpeg',
        ['-v', 'error', '-i', path, '-vn', '-ac', '1', '-ar', '8000', '-f', 's16le', 'pipe:1'],
        stdoutEncoding: null,
      );
      if (res.exitCode != 0 || res.stdout is! List<int>) return;
      final raw = Uint8List.fromList(res.stdout as List<int>);
      final bd = ByteData.sublistView(raw);
      // 8000 Hz * 50 ms = 400 samples = 800 bytes per bin
      const samplesPerBin = 400;
      const bytesPerBin = samplesPerBin * 2;
      final binCount = raw.length ~/ bytesPerBin;
      if (binCount <= 0) return;

      final rmsList = List<double>.filled(binCount, 0.0);
      double maxRms = 1e-6;
      for (int b = 0; b < binCount; b++) {
        double sumSq = 0;
        final baseByte = b * bytesPerBin;
        for (int s = 0; s < samplesPerBin; s++) {
          final sample = bd.getInt16(baseByte + s * 2, Endian.little) / 32768.0;
          sumSq += sample * sample;
        }
        final rms = sqrt(sumSq / samplesPerBin);
        rmsList[b] = rms;
        if (rms > maxRms) maxRms = rms;
      }

      final normalized = List<double>.generate(
        binCount,
        (i) => pow((rmsList[i] / maxRms).clamp(0.0, 1.0), 0.75).toDouble(),
      );

      if (_envelopeCache.length >= 20) {
        _envelopeCache.remove(_envelopeCache.keys.first);
      }
      _envelopeCache[path] = normalized;
      if (mounted) setState(() {});
    } catch (_) {
    } finally {
      _loadingEnvelopes.remove(path);
    }
  }

  double _interpolatedPositionMs(int duration) {
    if (!widget.state.isPlaying) return widget.state.positionMs.toDouble();
    final extra = _posStopwatch.isRunning ? _posStopwatch.elapsedMilliseconds : 0;
    return (_lastPositionMs + extra).clamp(0, duration).toDouble();
  }

  @override
  void dispose() {
    _posStopwatch.stop();
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = ref.read(playerControllerProvider.notifier);
    final eqSpeed = ref.watch(equalizerSpeedProvider);
    final state = widget.state;
    final duration = state.durationMs > 0 ? state.durationMs : 1;
    final position = state.positionMs.clamp(0, duration);
    final trackId = state.currentTrack?.id ?? 0;

    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final trackInfo = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.currentTrack?.title ?? '재생 중인 곡 없음',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      state.currentTrack?.artist.isNotEmpty == true ? state.currentTrack!.artist : '아티스트 미상',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ],
                );

                final controls = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '이전',
                      icon: const Icon(Icons.skip_previous),
                      onPressed: ctrl.previous,
                    ),
                    IconButton.filled(
                      tooltip: state.isPlaying ? '일시정지' : '재생',
                      icon: Icon(state.isPlaying ? Icons.pause : Icons.play_arrow),
                      onPressed: ctrl.togglePlayPause,
                    ),
                    IconButton(
                      tooltip: '다음',
                      icon: const Icon(Icons.skip_next),
                      onPressed: ctrl.next,
                    ),
                    IconButton(
                      tooltip: '반복: ${state.repeatMode.name}',
                      icon: IconTheme(
                        data: IconThemeData(color: state.repeatMode == RepeatMode.off ? null : Theme.of(context).colorScheme.primary),
                        child: _repeatIconWidget(context, state.repeatMode),
                      ),
                      onPressed: ctrl.cycleRepeat,
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: state.muted ? '음소거 해제' : '음소거',
                      icon: Icon(state.muted || state.volume == 0 ? Icons.volume_off : Icons.volume_up),
                      onPressed: ctrl.toggleMute,
                    ),
                    SizedBox(
                      width: 100,
                      child: Slider(
                        value: state.muted ? 0 : state.volume,
                        onChanged: ctrl.setVolume,
                      ),
                    ),
                  ],
                );

                if (constraints.maxWidth >= 420) {
                  return Row(
                    children: [
                      Expanded(child: trackInfo),
                      controls,
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    trackInfo,
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.center,
                      child: controls,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(_fmt(position), style: Theme.of(context).textTheme.bodySmall),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final maxDur = duration > 0 ? duration : 1;
                      final progress = (position / maxDur).clamp(0.0, 1.0);
                      final playedWidth = constraints.maxWidth * progress;
                      return GestureDetector(
                        onTapDown: (details) {
                          if (!state.hasTrack) return;
                          final dx = details.localPosition.dx;
                          final newRatio = (dx / constraints.maxWidth).clamp(0.0, 1.0);
                          ctrl.seek(Duration(milliseconds: (newRatio * maxDur).round()));
                        },
                        onHorizontalDragUpdate: (details) {
                          if (!state.hasTrack) return;
                          final dx = details.localPosition.dx;
                          final newRatio = (dx / constraints.maxWidth).clamp(0.0, 1.0);
                          ctrl.seek(Duration(milliseconds: (newRatio * maxDur).round()));
                        },
                        child: Container(
                          height: 40,
                          alignment: Alignment.center,
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              // Background unplayed progress line (clean grey track)
                              Positioned(
                                bottom: 6,
                                left: 0,
                                right: 0,
                                child: Container(
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(2.5),
                                  ),
                                ),
                              ),
                              // Played portion progress line
                              Positioned(
                                bottom: 6,
                                left: 0,
                                child: Container(
                                  width: playedWidth,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.6),
                                    borderRadius: BorderRadius.circular(2.5),
                                  ),
                                ),
                              ),
                              // True music-reactive frequency spectrum Hz band visualizer positioned HIGHER above the progress bar with 50% opacity
                              Positioned(
                                bottom: 12,
                                left: 0,
                                right: 0,
                                height: 28,
                                child: AnimatedBuilder(
                                  animation: _animController,
                                  builder: (context, child) {
                                    final livePosMs = _interpolatedPositionMs(duration);
                                    final envelope = _envelopeCache[state.currentTrack?.path];
                                    return CustomPaint(
                                      painter: _FrequencySpectrumBarPainter(
                                        progress: progress,
                                        positionMs: livePosMs,
                                        trackId: trackId,
                                        activeColor: Theme.of(context).colorScheme.primary,
                                        isPlaying: state.isPlaying,
                                        envelope: envelope,
                                        smoothedBands: _smoothedBands,
                                        speed: eqSpeed,
                                      ),
                                    );
                                  },
                                ),
                              ),
                              // Seek handle thumb
                              Positioned(
                                bottom: 1,
                                left: (constraints.maxWidth * progress - 7).clamp(0.0, constraints.maxWidth - 14),
                                child: Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.primary,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.3),
                                        blurRadius: 4,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Text(_fmt(state.durationMs), style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
            if (state.errorMessage != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(state.errorMessage!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
    );
  }

  static Widget _repeatIconWidget(BuildContext context, RepeatMode mode) {
    if (mode == RepeatMode.one) {
      return Stack(
        alignment: Alignment.center,
        children: [
          const Icon(Icons.repeat),
          Positioned(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 0),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).colorScheme.primary, width: 1.5),
                borderRadius: BorderRadius.circular(2),
              ),
              child: const Text('1', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      );
    }
    return Icon(mode == RepeatMode.off ? Icons.repeat : Icons.repeat_on);
  }

  static String _fmt(int ms) {
    if (ms <= 0) return '0:00';
    final d = Duration(milliseconds: ms);
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return m.toString() + ':' + s.toString().padLeft(2, '0');
  }
}

class _FrequencySpectrumBarPainter extends CustomPainter {
  final double progress;
  final double positionMs;
  final int trackId;
  final Color activeColor;
  final bool isPlaying;
  final List<double>? envelope;
  final List<double> smoothedBands;
  final double speed;

  _FrequencySpectrumBarPainter({
    required this.progress,
    required this.positionMs,
    required this.trackId,
    required this.activeColor,
    required this.isPlaying,
    required this.envelope,
    required this.smoothedBands,
    required this.speed,
  });

  double _sampleEnvelope(double ms) {
    final env = envelope;
    if (env == null || env.isEmpty) return -1.0;
    final exactIdx = ms / 50.0;
    final idx0 = exactIdx.floor().clamp(0, env.length - 1);
    final idx1 = (idx0 + 1).clamp(0, env.length - 1);
    final frac = (exactIdx - idx0).clamp(0.0, 1.0);
    return env[idx0] * (1.0 - frac) + env[idx1] * frac;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!isPlaying) return;

    const bandCount = 42;
    final barWidth = (size.width / bandCount) - 1.5;

    final timeSec = positionMs / 1000.0;
    final realEnergy = _sampleEnvelope(positionMs);
    final hasRealAudio = realEnergy >= 0.0;
    final spd = speed.clamp(0.3, 3.0);
    final lerpFactor = (0.16 * spd).clamp(0.04, 0.65);

    // 실제 오디오 에너지가 있으면 그 값에 맞춰 반응하고, 없으면 부드러운 기본 리듬 사용
    final baseEnergy = hasRealAudio
        ? realEnergy
        : (0.35 + 0.20 * sin(timeSec * 2.2 * spd).abs());

    for (int i = 0; i < bandCount; i++) {
      final x = i * (barWidth + 1.5);
      final barCenter = x + barWidth / 2;
      final isPlayed = (barCenter / size.width) <= progress;

      if (!isPlayed) continue;

      final barSeed = ((trackId + i * 37) % 999) * 0.017;
      // 대역별 느리고 유기적인 위상 변화 (사용자 설정 반응 속도 반영)
      final bandWave = 0.5 + 0.5 * sin(timeSec * 2.4 * spd + i * 0.38 + barSeed);

      double targetFactor;
      if (i < 10) {
        // 저역(Bass): 실제 에너지 중심의 묵직한 반응
        targetFactor = 0.14 + baseEnergy * (0.55 + 0.30 * bandWave);
      } else if (i < 30) {
        // 중역(Vocal/Mid): 보컬/멜로디 흐름에 맞춘 부드러운 파형
        final midWave = 0.5 + 0.5 * cos(timeSec * 2.0 * spd + i * 0.28 + barSeed);
        targetFactor = 0.12 + baseEnergy * (0.42 + 0.38 * midWave);
      } else {
        // 고역(Treble): 잔잔하고 섬세한 반짝임
        final trebleWave = 0.5 + 0.5 * sin(timeSec * 2.8 * spd + i * 0.52 + barSeed);
        targetFactor = 0.08 + baseEnergy * (0.30 + 0.42 * trebleWave);
      }

      // 프레임 간 지수 평활(LERP)로 급격한 튐 방지
      final prev = smoothedBands[i];
      final smoothed = prev + (targetFactor.clamp(0.08, 0.98) - prev) * lerpFactor;
      smoothedBands[i] = smoothed;

      final barHeight = (size.height * smoothed).clamp(3.0, size.height);

      final paint = Paint()
        ..color = activeColor.withValues(alpha: 0.5)
        ..strokeWidth = barWidth
        ..strokeCap = StrokeCap.round;

      final y = size.height - barHeight;
      canvas.drawLine(
        Offset(barCenter, size.height),
        Offset(barCenter, y.clamp(0.0, size.height)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FrequencySpectrumBarPainter oldDelegate) => true;
}
