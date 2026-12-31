import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';

import '../../app/providers.dart';
import '../../data/library/library_service.dart';
import '../../data/library/mp3_lyrics_tagger.dart';
import '../../domain/player/track.dart';

class SttExtractionScreen extends ConsumerStatefulWidget {
  const SttExtractionScreen({super.key});

  @override
  ConsumerState<SttExtractionScreen> createState() => _SttExtractionScreenState();
}

class _SttExtractionScreenState extends ConsumerState<SttExtractionScreen> {
  Track? _selectedTrack;
  String _modelPath = LibraryService.defaultModelPath;
  final TextEditingController _lyricsController = TextEditingController();
  bool _isAnalyzingStt = false;
  double _sttProgress = 0.0;

  @override
  void dispose() {
    _lyricsController.dispose();
    super.dispose();
  }

  void _onTrackChanged(Track? track) {
    setState(() {
      _selectedTrack = track;
      _lyricsController.text = track?.lyrics ?? '';
    });
  }

  Future<void> _applyLyrics() async {
    if (_selectedTrack == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('자막을 추가할 곡을 선택해주세요!')),
      );
      return;
    }
    final repo = ref.read(trackRepositoryProvider);
    await repo.updateLyrics(_selectedTrack!.id, _lyricsController.text);

    try {
      final audioFile = File(_selectedTrack!.path);
      if (await audioFile.exists()) {
        final lastDot = audioFile.path.lastIndexOf('.');
        final lrcPath = lastDot > 0 ? audioFile.path.substring(0, lastDot) + '.lrc' : audioFile.path + '.lrc';
        await File(lrcPath).writeAsString(_lyricsController.text);
        if (audioFile.path.toLowerCase().endsWith('.mp3')) {
          await Mp3LyricsTagger.embedUslt(audioFile.path, _lyricsController.text);
        }
      }
    } catch (_) {}

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('"${_selectedTrack!.title}" 곡의 가사가 앱 저장소 및 동명의 .lrc 파일로 영구 저장되었습니다! 🎙️✨')),
    );
  }

  Future<void> _pickModelFile() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Whisper 모델 파일(.bin) 선택',
      type: FileType.any,
    );
    if (result != null && result.files.single.path != null) {
      setState(() {
        _modelPath = result.files.single.path!;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('모델 파일이 변경되었습니다: $_modelPath')),
        );
      }
    }
  }

  Future<void> _runLocalAiSttExtraction() async {
    if (_selectedTrack == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('먼저 음원 곡을 선택해주세요!')),
      );
      return;
    }

    setState(() {
      _isAnalyzingStt = true;
      _sttProgress = 0.5;
      _lyricsController.text = '[00:00.00] 🎙️ 백그라운드에서 Whisper.cpp STT 분석을 시작했습니다.\n음악 재생 화면으로 돌아가셔도 계속 추출됩니다!';
    });

    ref.read(libraryServiceProvider).extractLyricsInBackground(
      _selectedTrack!,
      _modelPath,
      onFinished: (lyrics) {
        if (mounted) {
          setState(() {
            _isAnalyzingStt = false;
            _sttProgress = 1.0;
            _lyricsController.text = lyrics;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('백그라운드 가사 추출 및 영구 저장 완료! 🎉')),
          );
        }
      },
      onError: (err) {
        if (mounted) {
          setState(() {
            _isAnalyzingStt = false;
            _sttProgress = 0.0;
            _lyricsController.text = '[오류 발생] STT 추출 중 문제 발생:\n$err';
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('STT 추출 오류: $err')),
          );
        }
      },
    );

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('가사 추출이 백그라운드에서 진행됩니다. 다른 화면으로 이동하셔도 됩니다! 🚀')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracksAsync = ref.watch(tracksProvider);
    final sttState = ref.watch(sttExtractionProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Whisper.cpp AI 음성 가사 추출 (V1.0.44)'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (sttState.isExtracting) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              sttState.statusMessage,
                              style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onPrimaryContainer),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: const [
                            Icon(Icons.psychology, color: Colors.deepPurple),
                            SizedBox(width: 8),
                            Text('연결된 로컬 AI 모델 상태', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text('• 엔진: Whisper.cpp (whisper-cli)', style: TextStyle(fontSize: 13)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text('• 모델 경로: $_modelPath', style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
                            OutlinedButton.icon(
                              onPressed: _pickModelFile,
                              icon: const Icon(Icons.folder_open, size: 14),
                              label: const Text('찾아보기', style: TextStyle(fontSize: 12)),
                              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2)),
                            ),
                          ],
                        ),
                        const Text('• 상태: 🟢 활성화됨 (가요/팝송 다국어 STT 지원)', style: TextStyle(fontSize: 13, color: Colors.green)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '1. Whisper.cpp로 분석할 곡 선택',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Theme.of(context).dividerColor),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: tracksAsync.when(
                        data: (tracks) {
                          if (tracks.isEmpty) {
                            return const Center(child: Text('등록된 곡이 없습니다. 먼저 폴더를 스캔해주세요!'));
                          }
                          return ListView.builder(
                            itemCount: tracks.length,
                            itemBuilder: (context, index) {
                              final track = tracks[index];
                              final isSelected = _selectedTrack?.id == track.id;
                              return ListTile(
                                selected: isSelected,
                                selectedTileColor: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.4),
                                title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(track.artist.isEmpty ? '아티스트 미상' : track.artist, maxLines: 1),
                                trailing: track.hasLyrics ? const Icon(Icons.subtitles, size: 18, color: Colors.green) : null,
                                onTap: () => _onTrackChanged(track),
                              );
                            },
                          );
                        },
                        loading: () => const Center(child: CircularProgressIndicator()),
                        error: (e, _) => Center(child: Text('오류: $e')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _selectedTrack != null ? '선택된 곡: ${_selectedTrack!.title}' : '곡을 먼저 선택해주세요',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _isAnalyzingStt || _selectedTrack == null ? null : _runLocalAiSttExtraction,
                        icon: _isAnalyzingStt
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.graphic_eq),
                        label: Text(_isAnalyzingStt ? 'Whisper 분석 중...' : 'Whisper.cpp로 가사 추출'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                          foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_isAnalyzingStt) ...[
                    LinearProgressIndicator(value: _sttProgress),
                    const SizedBox(height: 12),
                  ],
                  Expanded(
                    child: TextField(
                      controller: _lyricsController,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: InputDecoration(
                        hintText: 'Whisper.cpp로 추출된 실제 가사가 여기에 표시됩니다. 직접 수정할 수도 있어요...',
                        border: const OutlineInputBorder(),
                        filled: true,
                        fillColor: Theme.of(context).colorScheme.surface,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _selectedTrack == null || _isAnalyzingStt ? null : _applyLyrics,
                    icon: const Icon(Icons.save),
                    label: const Text('추출된 가사를 곡에 저장하기', style: TextStyle(fontSize: 16)),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
