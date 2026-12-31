import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/library/library_service.dart';
import '../../data/library/mp3_lyrics_tagger.dart';
import '../../domain/player/player_controller.dart';
import '../../domain/player/track.dart';

Future<void> showTrackDetailDialog(BuildContext context, WidgetRef ref, Track track) {
  return showDialog<void>(
    context: context,
    builder: (_) => _TrackDetailDialog(ref: ref, track: track),
  );
}

class _TrackDetailDialog extends StatefulWidget {
  const _TrackDetailDialog({required this.ref, required this.track});

  final WidgetRef ref;
  final Track track;

  @override
  State<_TrackDetailDialog> createState() => _TrackDetailDialogState();
}

class _TrackDetailDialogState extends State<_TrackDetailDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  late final TextEditingController _albumCtrl;
  late final TextEditingController _genreCtrl;
  late final TextEditingController _lyricsCtrl;

  String _fileInfoText = '파일 정보를 불러오는 중...';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.track.title);
    _artistCtrl = TextEditingController(text: widget.track.artist);
    _albumCtrl = TextEditingController(text: widget.track.album);
    _genreCtrl = TextEditingController(text: widget.track.genre ?? '');
    _lyricsCtrl = TextEditingController(text: widget.track.lyrics ?? '');
    _loadDetails();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    _genreCtrl.dispose();
    _lyricsCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDetails() async {
    final file = File(widget.track.path);
    final infoParts = <String>[];
    try {
      if (await file.exists()) {
        final stat = await file.stat();
        final sizeMb = (stat.size / (1024 * 1024)).toStringAsFixed(2);
        infoParts.add('크기: ${sizeMb}MB');
      } else {
        infoParts.add('파일을 찾을 수 없음');
      }
    } catch (_) {}

    if (widget.track.durationMs > 0) {
      infoParts.add('길이: ${_fmtMs(widget.track.durationMs)}');
    }

    // MP3 실제 ID3v2 태그 읽어오기 (비어있는 필드 보완)
    try {
      final tags = await Mp3LyricsTagger.readTags(widget.track.path);
      if (tags != null && mounted) {
        if (_titleCtrl.text.trim().isEmpty && tags.title.isNotEmpty) _titleCtrl.text = tags.title;
        if (_artistCtrl.text.trim().isEmpty && tags.artist.isNotEmpty) _artistCtrl.text = tags.artist;
        if (_albumCtrl.text.trim().isEmpty && tags.album.isNotEmpty) _albumCtrl.text = tags.album;
        if (_genreCtrl.text.trim().isEmpty && tags.genre.isNotEmpty) _genreCtrl.text = tags.genre;
        if (_lyricsCtrl.text.trim().isEmpty && tags.lyrics.isNotEmpty) _lyricsCtrl.text = tags.lyrics;
      }
    } catch (_) {}

    // ffprobe로 비트레이트/샘플레이트 조회
    try {
      final res = await Process.run('ffprobe', [
        '-v',
        'quiet',
        '-print_format',
        'json',
        '-show_format',
        '-show_streams',
        widget.track.path,
      ]);
      if (res.exitCode == 0) {
        final data = jsonDecode(res.stdout.toString()) as Map<String, dynamic>;
        final streams = data['streams'] as List<dynamic>?;
        final audioStream = streams?.cast<Map<String, dynamic>>().firstWhere(
              (s) => s['codec_type'] == 'audio',
              orElse: () => <String, dynamic>{},
            );
        if (audioStream != null && audioStream.isNotEmpty) {
          final codec = audioStream['codec_name']?.toString().toUpperCase();
          final sr = audioStream['sample_rate']?.toString();
          final ch = audioStream['channels']?.toString();
          if (codec != null) infoParts.add('코덱: $codec');
          if (sr != null) infoParts.add('샘플레이트: ${sr}Hz');
          if (ch != null) infoParts.add('채널: ${ch}ch');
        }
        final fmt = data['format'] as Map<String, dynamic>?;
        final bitRateStr = fmt?['bit_rate']?.toString();
        if (bitRateStr != null) {
          final kbps = (int.tryParse(bitRateStr) ?? 0) ~/ 1000;
          if (kbps > 0) infoParts.add('비트레이트: ${kbps}kbps');
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _fileInfoText = infoParts.isEmpty ? '상세 정보 없음' : infoParts.join(' · ');
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final title = _titleCtrl.text.trim().isEmpty ? widget.track.title : _titleCtrl.text.trim();
    final artist = _artistCtrl.text.trim();
    final album = _albumCtrl.text.trim();
    final genre = _genreCtrl.text.trim();
    final lyrics = _lyricsCtrl.text;

    try {
      final isMp3 = widget.track.path.toLowerCase().endsWith('.mp3');
      if (isMp3) {
        await Mp3LyricsTagger.embedTags(
          widget.track.path,
          title: title,
          artist: artist,
          album: album,
          genre: genre,
          lyrics: lyrics.isNotEmpty ? lyrics : null,
        );
      }

      final searchIndex = LibraryService.buildSearchIndex(title, artist, album);
      await widget.ref.read(trackRepositoryProvider).updateMetadata(
            widget.track.id,
            title: title,
            artist: artist,
            album: album,
            genre: genre.isEmpty ? null : genre,
            lyrics: lyrics.isEmpty ? null : lyrics,
            searchIndex: searchIndex,
          );

      final updated = await widget.ref.read(trackRepositoryProvider).getById(widget.track.id);
      if (updated != null) {
        widget.ref.read(playerControllerProvider.notifier).refreshTrack(updated);
      }

      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('"$title" 태그 정보를 저장했습니다.${isMp3 ? ' (MP3 파일 태그 반영 완료)' : ''}')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('태그 저장 실패: $e')),
        );
      }
    }
  }

  static String _fmtMs(int ms) {
    final d = Duration(milliseconds: ms);
    return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.audiotrack),
          SizedBox(width: 8),
          Text('곡 상세정보 및 태그 수정', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.track.path,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _fileInfoText,
                      style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(labelText: '제목 (Title)', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _artistCtrl,
                      decoration: const InputDecoration(labelText: '아티스트 (Artist)', border: OutlineInputBorder(), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _albumCtrl,
                      decoration: const InputDecoration(labelText: '앨범 (Album)', border: OutlineInputBorder(), isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _genreCtrl,
                decoration: const InputDecoration(labelText: '장르 (Genre)', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _lyricsCtrl,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: '가사 (USLT 저장 시 시간 태그 자동 제거)',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.save, size: 18),
          label: const Text('저장'),
        ),
      ],
    );
  }
}
