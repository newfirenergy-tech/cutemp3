import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/player/player_controller.dart';
import '../../domain/player/playback_state.dart';
import '../../domain/player/track.dart';
import '../../app/providers.dart';
import '../../data/library/library_service.dart';

class MascotPanel extends ConsumerStatefulWidget {
  const MascotPanel({super.key});

  @override
  ConsumerState<MascotPanel> createState() => _MascotPanelState();
}

class _LyricLine {
  final int timeMs;
  final String text;
  _LyricLine({required this.timeMs, required this.text});
}

class _MascotPanelState extends ConsumerState<MascotPanel>
    with TickerProviderStateMixin {
  late final AnimationController _floatController;
  late final AnimationController _pulseController;
  
  Timer? _sleepTimer;
  bool _isSleeping = false;
  String _bubbleText = '안녕! 음악을 들려줘 🐣';
  bool _showBubble = true;
  bool _showLyricsView = false;
  int _lastActiveIdx = -1;
  int _syncOffsetMs = 0;
  
  // Floating particles on tap
  final List<_Particle> _particles = [];
  final Random _rng = Random();

  final ScrollController _lyricsScrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};

  @override
  void initState() {
    super.initState();
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    _resetSleepTimer();
  }

  @override
  void dispose() {
    _floatController.dispose();
    _pulseController.dispose();
    _sleepTimer?.cancel();
    _lyricsScrollController.dispose();
    super.dispose();
  }

  void _resetSleepTimer() {
    _sleepTimer?.cancel();
    if (_isSleeping) {
      setState(() {
        _isSleeping = false;
        _bubbleText = '일어났어! 반가워 ✨';
        _showBubble = true;
      });
      _hideBubbleAfter(3);
    }
    _sleepTimer = Timer(const Duration(seconds: 30), () {
      final state = ref.read(playerControllerProvider);
      if (state.status == PlayerStatus.paused || state.status == PlayerStatus.idle) {
        setState(() {
          _isSleeping = true;
          _bubbleText = 'Zzz... 😴 (심심해요)';
          _showBubble = true;
        });
      }
    });
  }

  void _hideBubbleAfter(int seconds) {
    Future.delayed(Duration(seconds: seconds), () {
      if (mounted) {
        setState(() {
          _showBubble = false;
        });
      }
    });
  }

  List<_LyricLine> _parseLyrics(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    final lines = raw.split('\n');
    final result = <_LyricLine>[];
    
    final segmentRegex = RegExp(r'\[\s*(\d{2}):(\d{2})[\.,](\d{3})\s*-->\s*(\d{2}):(\d{2})[\.,](\d{3})\s*\](.*)');
    final lrcRegex = RegExp(r'\[(\d{2}):(\d{2})(?:\.(\d{2,3}))?\](.*)');

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('🎙️') || trimmed.startsWith('대상 파일') || trimmed.startsWith('[오류')) {
        continue;
      }

      final segMatch = segmentRegex.firstMatch(trimmed);
      if (segMatch != null) {
        final min = int.parse(segMatch.group(1)!);
        final sec = int.parse(segMatch.group(2)!);
        final ms = int.parse(segMatch.group(3)!);
        final timeMs = min * 60000 + sec * 1000 + ms;
        final text = segMatch.group(7)!.trim();
        if (text.isNotEmpty) {
          result.add(_LyricLine(timeMs: timeMs, text: text));
        }
        continue;
      }

      final lrcMatch = lrcRegex.firstMatch(trimmed);
      if (lrcMatch != null) {
        final min = int.parse(lrcMatch.group(1)!);
        final sec = int.parse(lrcMatch.group(2)!);
        final msStr = lrcMatch.group(3);
        final ms = msStr != null ? int.parse(msStr.padRight(3, '0').substring(0, 3)) : 0;
        final timeMs = min * 60000 + sec * 1000 + ms;
        final text = lrcMatch.group(4)!.trim();
        if (text.isNotEmpty) {
          result.add(_LyricLine(timeMs: timeMs, text: text));
        }
        continue;
      }

      final cleanText = trimmed.replaceAll(RegExp(r'\[.*?\]'), '').trim();
      if (cleanText.isNotEmpty) {
        result.add(_LyricLine(timeMs: -1, text: cleanText));
      }
    }
    return result;
  }

  void _spawnParticle() {
    setState(() {
      _particles.add(_Particle(
        id: _rng.nextInt(10000),
        x: _rng.nextDouble() * 100 - 50,
        y: _rng.nextDouble() * 20 - 10,
        color: Colors.primaries[_rng.nextInt(Colors.primaries.length)],
        symbol: ['❤️', '✨', '🎵', '🐥', '⭐'][_rng.nextInt(5)],
      ));
    });
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted && _particles.isNotEmpty) {
        setState(() {
          _particles.removeAt(0);
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // 트랙 변경 및 재생 상태 변경 리스너 (build 내에서 등록해야 함)
    ref.listen(tracksProvider, (previous, next) {
      if (!mounted) return;
      final state = ref.read(playerControllerProvider);
      if (state.currentTrack != null) {
        try {
          final tracks = next.value;
          if (tracks != null) {
            final updatedTrack = tracks.firstWhere((t) => t.id == state.currentTrack!.id);
            if (updatedTrack.lyrics != null && updatedTrack.lyrics!.isNotEmpty && !_showLyricsView) {
              setState(() {
                _showLyricsView = true;
              });
            }
          }
        } catch (_) {}
      }
    });

    ref.listen(playerControllerProvider, (previous, next) {
      if (!mounted) return;
      final prevTrackId = previous?.currentTrack?.id;
      final nextTrackId = next.currentTrack?.id;
      final restartedSameTrack = prevTrackId == nextTrackId &&
          nextTrackId != null &&
          ((previous?.status != PlayerStatus.loading && next.status == PlayerStatus.loading) ||
              (previous != null && previous.positionMs > 3000 && next.positionMs < 1000));

      if (prevTrackId != nextTrackId || restartedSameTrack) {
        if (prevTrackId != nextTrackId) {
          _lineKeys.clear();
        }
        _lastActiveIdx = -1;
        if (_lyricsScrollController.hasClients) {
          _lyricsScrollController.jumpTo(0.0);
        }
        if (next.currentTrack != null) {
          final tracks = ref.read(tracksProvider).value;
          Track resolved = next.currentTrack!;
          if (tracks != null) {
            try {
              resolved = tracks.firstWhere((t) => t.id == resolved.id);
            } catch (_) {}
          }
          _syncOffsetMs = resolved.syncOffsetMs;
          if (prevTrackId != nextTrackId) {
            _bubbleText = '🎵 ${resolved.title} 재생 중!';
            _showBubble = true;
            _hideBubbleAfter(4);
          }
          _resetSleepTimer();
        }
      }
      if (next.status == PlayerStatus.playing && _isSleeping) {
        _resetSleepTimer();
      }
    });

    final state = ref.watch(playerControllerProvider);
    final tracksAsync = ref.watch(tracksProvider);
    final sttState = ref.watch(sttExtractionProvider);
    
    Track? currentTrack = state.currentTrack;
    if (currentTrack != null && tracksAsync.hasValue) {
      try {
        currentTrack = tracksAsync.value!.firstWhere((t) => t.id == currentTrack!.id);
      } catch (_) {}
    }

    final mascotStatusLabel = switch (state.status) {
      PlayerStatus.playing => _isSleeping ? '꾸벅꾸벅...' : '신나게 댄스 중! 💃',
      PlayerStatus.paused => _isSleeping ? '꿀잠 자는 중 😴' : '잠깐 휴식 중 ☕',
      PlayerStatus.loading => '음악 가져오는 중 🌀',
      PlayerStatus.error => '앗! 재생 불가 🥲',
      PlayerStatus.idle => '함께 음악을 들어요 🐣',
    };

    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      padding: const EdgeInsets.all(20),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Floating particles
          ..._particles.map((p) => Positioned(
                key: ValueKey(p.id),
                bottom: 180 + p.y * 3,
                left: 150 + p.x,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 1000),
                  builder: (context, val, child) {
                    return Opacity(
                      opacity: (1.0 - val).clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: Offset(0, -val * 60),
                        child: Text(p.symbol, style: const TextStyle(fontSize: 24)),
                      ),
                    );
                  },
                ),
              )),

          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (sttState.isExtracting)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Theme.of(context).colorScheme.primary),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              sttState.statusMessage,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onPrimaryContainer),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(value: sttState.progress > 0 ? sttState.progress : null),
                    ],
                  ),
                ),

              // Top Action Row (Lyrics Toggle if available)
              if (currentTrack?.lyrics != null && currentTrack!.lyrics!.isNotEmpty)
                Align(
                  alignment: Alignment.topRight,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _showLyricsView = !_showLyricsView),
                    icon: Icon(_showLyricsView ? Icons.pets : Icons.subtitles, size: 16),
                    label: Text(_showLyricsView ? '마스코트 보기' : '가사 보기 🎤'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      backgroundColor: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              const Spacer(),

              // Content View: Either Mascot or Lyrics
              Expanded(
                flex: 5,
                child: _showLyricsView && currentTrack?.lyrics != null
                    ? Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Text('🎤 가사', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                    const SizedBox(width: 4),
                                    SizedBox(
                                      height: 24,
                                      child: OutlinedButton(
                                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 0)),
                                        onPressed: () {
                                          setState(() => _syncOffsetMs -= 500);
                                          if (currentTrack != null) {
                                            ref.read(trackRepositoryProvider).updateSyncOffset(currentTrack.id, _syncOffsetMs);
                                          }
                                        },
                                        child: const Text('-0.5s', style: TextStyle(fontSize: 9)),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 3),
                                      child: Text('${(_syncOffsetMs / 1000).toStringAsFixed(1)}s', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                    ),
                                    SizedBox(
                                      height: 24,
                                      child: OutlinedButton(
                                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 0)),
                                        onPressed: () {
                                          setState(() => _syncOffsetMs += 500);
                                          if (currentTrack != null) {
                                            ref.read(trackRepositoryProvider).updateSyncOffset(currentTrack.id, _syncOffsetMs);
                                          }
                                        },
                                        child: const Text('+0.5s', style: TextStyle(fontSize: 9)),
                                      ),
                                    ),
                                  ],
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close, size: 16),
                                  onPressed: () => setState(() => _showLyricsView = false),
                                  tooltip: '닫기',
                                ),
                              ],
                            ),
                            const Divider(height: 4),
                            Expanded(
                              child: Builder(
                                builder: (context) {
                                  final parsed = _parseLyrics(currentTrack!.lyrics);
                                  final pos = state.positionMs + _syncOffsetMs;
                                  int activeIdx = -1;
                                  final hasTimestamps = parsed.any((l) => l.timeMs >= 0);
                                  if (hasTimestamps) {
                                    for (int i = 0; i < parsed.length; i++) {
                                      if (parsed[i].timeMs >= 0 && parsed[i].timeMs <= pos) {
                                        activeIdx = i;
                                      }
                                    }
                                  } else if (parsed.isNotEmpty) {
                                    final duration = state.durationMs > 0 ? state.durationMs : 1;
                                    final progress = (pos / duration).clamp(0.0, 1.0);
                                    activeIdx = (progress * (parsed.length - 1)).round().clamp(0, parsed.length - 1);
                                  }
                                  if (parsed.isEmpty) {
                                    return const Center(child: Text('가사 데이터가 없습니다.'));
                                  }

                                  if (activeIdx == -1 && _lastActiveIdx != -1) {
                                    _lastActiveIdx = -1;
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      if (!mounted) return;
                                      if (_lyricsScrollController.hasClients) {
                                        _lyricsScrollController.animateTo(
                                          0.0,
                                          duration: const Duration(milliseconds: 250),
                                          curve: Curves.easeInOut,
                                        );
                                      }
                                    });
                                  } else if (activeIdx >= 0 && _lastActiveIdx != activeIdx) {
                                    _lastActiveIdx = activeIdx;
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      if (!mounted) return;
                                      final ctx = _lineKeys[activeIdx]?.currentContext;
                                      if (ctx != null) {
                                        Scrollable.ensureVisible(
                                          ctx,
                                          alignment: 0.5,
                                          duration: const Duration(milliseconds: 250),
                                          curve: Curves.easeInOut,
                                        );
                                      } else if (_lyricsScrollController.hasClients && parsed.isNotEmpty) {
                                        // ListView.builder 가상화로 대상 항목이 아직 빌드되지 않은 경우 대략 위치로 점프 후 중앙 정렬 재시도
                                        final maxExt = _lyricsScrollController.position.maxScrollExtent;
                                        final targetOffset = ((activeIdx / parsed.length) * maxExt).clamp(0.0, maxExt);
                                        _lyricsScrollController.jumpTo(targetOffset);
                                        WidgetsBinding.instance.addPostFrameCallback((_) {
                                          if (!mounted) return;
                                          final retryCtx = _lineKeys[activeIdx]?.currentContext;
                                          if (retryCtx != null) {
                                            Scrollable.ensureVisible(
                                              retryCtx,
                                              alignment: 0.5,
                                              duration: const Duration(milliseconds: 200),
                                              curve: Curves.easeInOut,
                                            );
                                          }
                                        });
                                      }
                                    });
                                  }

                                  return ListView.builder(
                                    controller: _lyricsScrollController,
                                    padding: const EdgeInsets.symmetric(vertical: 70),
                                    itemCount: parsed.length,
                                    itemBuilder: (context, index) {
                                      final item = parsed[index];
                                      final isActive = index == activeIdx;
                                      final key = _lineKeys.putIfAbsent(index, () => GlobalKey());
                                      return Container(
                                        key: key,
                                        alignment: Alignment.center,
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                        margin: const EdgeInsets.symmetric(vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isActive ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.85) : Colors.transparent,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          item.text,
                                          style: TextStyle(
                                            fontSize: isActive ? 16 : 13,
                                            fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                                            color: isActive ? Theme.of(context).colorScheme.onPrimaryContainer : Theme.of(context).colorScheme.onSurfaceVariant,
                                            height: 1.3,
                                          ),
                                          textAlign: TextAlign.center,
                                          softWrap: true,
                                        ),
                                      );
                                    },
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      )
                    : GestureDetector(
                        onTap: () {
                          _resetSleepTimer();
                          _spawnParticle();
                          setState(() {
                            _isSleeping = false;
                            _bubbleText = ['삐약! 🐥', '좋은 음악이네용! ✨', '쓰담쓰담 해줘서 기뻐요 ❤️', '라라라~ 🎶'][_rng.nextInt(4)];
                            _showBubble = true;
                          });
                          _hideBubbleAfter(2);
                          _pulseController.forward(from: 0).then((_) => _pulseController.reverse());
                        },
                        onLongPress: () {
                          _resetSleepTimer();
                          ref.read(playerControllerProvider.notifier).togglePlayPause();
                        },
                        onPanUpdate: (details) {
                          _resetSleepTimer();
                          if (details.delta.dx > 15) {
                            ref.read(playerControllerProvider.notifier).previous();
                            _showQuickBubble('이전 곡으로 👈');
                          } else if (details.delta.dx < -15) {
                            ref.read(playerControllerProvider.notifier).next();
                            _showQuickBubble('다음 곡으로 👉');
                          } else if (details.delta.dy.abs() > 5) {
                            final newVol = (state.volume - details.delta.dy * 0.01).clamp(0.0, 1.0);
                            ref.read(playerControllerProvider.notifier).setVolume(newVol);
                            _showQuickBubble('볼륨: ${(newVol * 100).toInt()}% 🔊');
                          }
                        },
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                            // Speech Bubble
                            AnimatedOpacity(
                              opacity: _showBubble ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 300),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.05),
                                      blurRadius: 8,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Text(
                                  _bubbleText,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),

                            // Animated Mascot Character
                            AnimatedBuilder(
                              animation: Listenable.merge([_floatController, _pulseController]),
                              builder: (context, child) {
                                final floatOffset = sin(_floatController.value * 2 * pi) * 8.0;
                                final pulseScale = 1.0 + (_pulseController.value * 0.15) + (state.isPlaying && !_isSleeping ? 0.04 * sin(_floatController.value * 4 * pi) : 0.0);
                                return Transform.translate(
                                  offset: Offset(0, floatOffset),
                                  child: Transform.scale(
                                    scale: pulseScale,
                                    child: child,
                                  ),
                                );
                              },
                              child: Container(
                                width: 130,
                                height: 130,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                                  border: Border.all(
                                    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.4),
                                    width: 3,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.2),
                                      blurRadius: 20,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: ClipOval(
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Image.asset(
                                      'assets/cutemp3_icon_chick.png',
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const Center(
                                        child: Text('🐣', style: TextStyle(fontSize: 64)),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                          ),
                        ),
                      ),
              ),

              const Spacer(),

              // Status Label
              Text(
                mascotStatusLabel,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 6),

              // Current Track Info
              Text(
                currentTrack?.title ?? '재생 중인 곡이 없어요',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),

              // Guide hint for Stage 2 gestures
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: Text(
                  currentTrack?.lyrics != null && currentTrack!.lyrics!.isNotEmpty
                      ? '💡 팁: [가사 보기] 버튼을 누르면 추출된 가사를 볼 수 있어요!'
                      : '💡 팁: 마스코트를 탭하거나, 위·아래(볼륨) / 좌·우(곡 이동)로 밀어보세요!',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showQuickBubble(String text) {
    setState(() {
      _bubbleText = text;
      _showBubble = true;
    });
    _hideBubbleAfter(2);
  }
}

class _Particle {
  final int id;
  final double x;
  final double y;
  final Color color;
  final String symbol;

  _Particle({
    required this.id,
    required this.x,
    required this.y,
    required this.color,
    required this.symbol,
  });
}
