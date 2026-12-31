import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/player/track.dart';

class TrackList extends StatefulWidget {
  const TrackList({
    super.key,
    required this.tracks,
    required this.currentTrackId,
    required this.onPlay,
    required this.onToggleFavorite,
    required this.onDelete,
    required this.onDeleteSelected,
    this.onShowDetails,
  });

  final List<Track> tracks;
  final int? currentTrackId;
  final ValueChanged<Track> onPlay;
  final ValueChanged<Track> onToggleFavorite;
  final ValueChanged<Track> onDelete;
  final ValueChanged<List<Track>> onDeleteSelected;
  final ValueChanged<Track>? onShowDetails;

  @override
  _TrackListState createState() => _TrackListState();
}

class _TrackListState extends State<TrackList> {
  final Set<int> _selectedIds = {};

  bool get _modifierPressed {
    final hk = HardwareKeyboard.instance;
    return hk.isControlPressed || hk.isMetaPressed;
  }

  bool _isSelected(int id) => _selectedIds.contains(id);

  void _toggleSelection(int id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _clearSelection() {
    if (_selectedIds.isNotEmpty) {
      setState(() => _selectedIds.clear());
    }
  }

  List<Track> _selectedTracks() {
    return widget.tracks.where((t) => _selectedIds.contains(t.id)).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tracks.isEmpty) {
      return const Center(
        child: Text('곡이 없어요. 오른쪽 위 폴더 버튼으로 음악 폴더를 추가해 주세요.'),
      );
    }
    return ListView.separated(
      itemCount: widget.tracks.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final track = widget.tracks[index];
        final isPlaying = track.id == widget.currentTrackId;
        final isSelected = _isSelected(track.id);
        final rowSelected = isPlaying || isSelected;

        final subtitleText = [
          if (track.artist.isNotEmpty) track.artist,
          if (track.album.isNotEmpty) track.album,
          if (track.isMissing) '파일을 찾을 수 없음',
        ].join(' · ');

        return GestureDetector(
          onTap: () {
            if (track.isMissing) return;
            if (_modifierPressed) {
              _toggleSelection(track.id);
            } else {
              _clearSelection();
              widget.onPlay(track);
            }
          },
          onSecondaryTapUp: (details) async {
            final position = details.globalPosition;
            final selectedTracks = _selectedTracks();
            final result = await showMenu<String>(
              context: context,
              position: RelativeRect.fromRect(
                Rect.fromPoints(position, position),
                Offset.zero & MediaQuery.of(context).size,
              ),
              items: [
                if (widget.onShowDetails != null)
                  const PopupMenuItem(
                    value: 'details',
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, size: 18),
                        SizedBox(width: 8),
                        Text('곡 상세정보 / 태그 수정'),
                      ],
                    ),
                  ),
                if (selectedTracks.isNotEmpty)
                  PopupMenuItem(
                    value: 'delete_selected',
                    child: Row(
                      children: [
                        const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          '선택한 ${selectedTracks.length}곡을 리스트에서 삭제',
                          style: const TextStyle(color: Colors.red),
                        ),
                      ],
                    ),
                  )
                else
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, color: Colors.red, size: 18),
                        SizedBox(width: 8),
                        Text('리스트에서 삭제', style: TextStyle(color: Colors.red)),
                      ],
                    ),
                  ),
              ],
            );
            if (result == 'details') {
              widget.onShowDetails?.call(track);
            } else if (result == 'delete_selected') {
              widget.onDeleteSelected(selectedTracks);
              _selectedIds.clear();
              if (mounted) setState(() {});
            } else if (result == 'delete') {
              widget.onDelete(track);
            }
          },
          child: Material(
            color: rowSelected
                ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.2)
                : Colors.transparent,
            child: ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
              selected: rowSelected,
              selectedTileColor: Colors.transparent,
              leading: isSelected
                  ? const Icon(Icons.check_circle, color: Colors.blueAccent, size: 20)
                  : Icon(
                      isPlaying ? Icons.equalizer : Icons.music_note_outlined,
                      color: track.isMissing ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.primary,
                      size: 20,
                    ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: track.isMissing ? Theme.of(context).colorScheme.error : null,
                ),
              ),
              subtitle: subtitleText.isEmpty
                  ? null
                  : Text(
                      subtitleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isSelected) const Icon(Icons.check_circle_outline, color: Colors.blueAccent, size: 16),
                  Text(_fmtMs(track.durationMs), style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11)),
                  IconButton(
                    icon: Icon(track.isFavorite ? Icons.favorite : Icons.favorite_border,
                        color: track.isFavorite ? Colors.pinkAccent : null, size: 18),
                    onPressed: () => widget.onToggleFavorite(track),
                    tooltip: '좋아요',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static String _fmtMs(int ms) {
    if (ms <= 0) return '--:--';
    final total = Duration(milliseconds: ms);
    final m = total.inMinutes;
    final s = total.inSeconds % 60;
    return m.toString() + ':' + s.toString().padLeft(2, '0');
  }
}
