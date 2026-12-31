import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../app/providers.dart';
import '../../data/library/library_service.dart';
import '../../domain/player/player_controller.dart';
import '../widgets/mascot_panel.dart';
import '../widgets/now_playing_bar.dart';
import '../widgets/track_detail_dialog.dart';
import '../widgets/track_list.dart';
import 'settings_screen.dart';
import 'stt_extraction_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _isMiniPlayer = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(libraryServiceProvider).autoLoadLastFolder();
    });
  }
  double _leftFlex = 7.0; // Resizable split ratio

  Future<void> _toggleMiniPlayer() async {
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return;
    try {
      setState(() {
        _isMiniPlayer = !_isMiniPlayer;
      });
      if (_isMiniPlayer) {
        await windowManager.setSize(const Size(380, 560));
        await windowManager.setAlwaysOnTop(true);
      } else {
        await windowManager.setSize(const Size(1100, 700));
        await windowManager.setAlwaysOnTop(false);
        await windowManager.center();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final tracksAsync = ref.watch(tracksProvider);
    final playback = ref.watch(playerControllerProvider);
    final favoritesOnly = ref.watch(favoritesOnlyProvider);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Text('cutemp3'),
            SizedBox(width: 4),
            Text(
              'V1.0.51',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _isMiniPlayer ? '일반 창 모드' : '미니 플레이어 모드',
            icon: Icon(_isMiniPlayer ? Icons.fullscreen : Icons.picture_in_picture_alt),
            onPressed: _toggleMiniPlayer,
          ),
          IconButton(
            tooltip: favoritesOnly ? '전체 보기' : '좋아요만 보기',
            icon: Icon(favoritesOnly ? Icons.favorite : Icons.favorite_border),
            onPressed: () => ref.read(favoritesOnlyProvider.notifier).state = !favoritesOnly,
          ),
          IconButton(
            tooltip: '폴더 추가/스캔',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: () => _scan(context, ref),
          ),
          IconButton(
            tooltip: 'AI 음성 추출',
            icon: const Icon(Icons.mic),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => SttExtractionScreen()),
              );
            },
          ),
          IconButton(
            tooltip: '설정',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isMiniPlayer
          ? Column(
              children: [
                const Expanded(child: MascotPanel()),
                const Divider(height: 1),
                NowPlayingBar(state: playback),
              ],
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                return Row(
                  children: [
                    SizedBox(
                      width: constraints.maxWidth * (_leftFlex / 10),
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                            child: TextField(
                              onChanged: (v) => ref.read(libraryQueryProvider.notifier).state = v,
                              decoration: const InputDecoration(
                                hintText: '제목/아티스트/앨범 검색 (초성 지원)',
                                prefixIcon: Icon(Icons.search),
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          Expanded(
                            child: tracksAsync.when(
                              data: (tracks) => TrackList(
                                tracks: tracks,
                                currentTrackId: playback.currentTrack?.id,
                                onPlay: (track) => ref.read(playerControllerProvider.notifier).playTrack(track, queue: tracks),
                                onToggleFavorite: (track) => ref.read(libraryServiceProvider).toggleFavorite(track),
                                onShowDetails: (track) => showTrackDetailDialog(context, ref, track),
                                onDelete: (track) async {
                                  await ref.read(trackRepositoryProvider).deleteTrack(track.id);
                                  if (!context.mounted) return;
                                  final playback = ref.read(playerControllerProvider);
                                  if (playback.currentTrack?.id == track.id) {
                                    await ref.read(playerControllerProvider.notifier).stop();
                                  }
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('"${track.title}" 곡을 리스트에서 삭제했습니다.')),
                                    );
                                  }
                                },
                                onDeleteSelected: (selectedTracks) async {
                                  final ids = selectedTracks.map((t) => t.id).toList();
                                  await ref.read(trackRepositoryProvider).deleteTracks(ids);
                                  if (!context.mounted) return;
                                  final playback = ref.read(playerControllerProvider);
                                  if (ids.contains(playback.currentTrack?.id)) {
                                    await ref.read(playerControllerProvider.notifier).stop();
                                  }
                                  final names = selectedTracks.map((t) => t.title).join(', ');
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('${selectedTracks.length}곡(' + names + ')을(를) 리스트에서 삭제했습니다.'),
                                      ),
                                    );
                                  }
                                },
                              ),
                              loading: () => const Center(child: CircularProgressIndicator()),
                              error: (e, _) => Center(child: Text('라이브러리 오류: $e')),
                            ),
                          ),
                        ],
                      ),
                    ),
                    MouseRegion(
                      cursor: SystemMouseCursors.resizeColumn,
                      child: GestureDetector(
                        onPanUpdate: (details) {
                          setState(() {
                            final delta = details.delta.dx / constraints.maxWidth * 10;
                            _leftFlex = (_leftFlex + delta).clamp(3.0, 8.5);
                          });
                        },
                        child: Container(
                          width: 8,
                          color: Theme.of(context).dividerColor.withValues(alpha: 0.5),
                          child: const Center(
                            child: SizedBox(
                              width: 2,
                              height: 24,
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: Colors.grey),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          const Expanded(child: MascotPanel()),
                          const Divider(height: 1),
                          NowPlayingBar(state: playback),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }

  Future<void> _scan(BuildContext context, WidgetRef ref) async {
    final count = await ref.read(libraryServiceProvider).pickAndScanFolder();
    if (!context.mounted) return;
    final msg = count == 0 ? '스캔한 곡이 없거나 취소했습니다.' : '$count곡을 인덱싱했습니다.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}
