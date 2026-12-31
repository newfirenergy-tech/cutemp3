import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

import '../../domain/player/track.dart' as domain;

class TrackRepository {
  TrackRepository(this._db) {
    _loadAsync();
  }

  final Object _db;
  final List<domain.Track> _tracks = [];
  final _controller = StreamController<List<domain.Track>>.broadcast();
  final Map<String, String> _state = {};
  int _nextId = 1;
  File? _dataFile;

  Future<void> _loadAsync() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _dataFile = File('${dir.path}/cutemp3_library.json');
      if (await _dataFile!.exists()) {
        final content = await _dataFile!.readAsString();
        final data = jsonDecode(content) as Map<String, dynamic>;
        if (data['tracks'] is List) {
          _tracks.clear();
          for (final item in data['tracks']) {
            _tracks.add(domain.Track.fromMap(item));
            if (_tracks.last.id >= _nextId) {
              _nextId = _tracks.last.id + 1;
            }
          }
        }
        if (data['state'] is Map) {
          _state.addAll(Map<String, String>.from(data['state']));
        }
        _emit();
      }
    } catch (_) {}
  }

  Future<void> _saveAsync() async {
    try {
      if (_dataFile == null) {
        final dir = await getApplicationSupportDirectory();
        _dataFile = File('${dir.path}/cutemp3_library.json');
      }
      final data = {
        'tracks': _tracks.map((t) => t.toMap()).toList(),
        'state': _state,
      };
      await _dataFile!.writeAsString(jsonEncode(data));
    } catch (_) {}
  }

  Stream<List<domain.Track>> watchAll({String query = '', bool favoritesOnly = false}) {
    return Stream<List<domain.Track>>.multi((sink) {
      void emit() => sink.add(_filtered(query: query, favoritesOnly: favoritesOnly));
      emit();
      final sub = _controller.stream.listen((_) => emit());
      sink.onCancel = sub.cancel;
    });
  }

  List<domain.Track> _filtered({String query = '', bool favoritesOnly = false}) {
    final q = query.trim().toLowerCase();
    final list = _tracks.where((t) {
      if (favoritesOnly && !t.isFavorite) return false;
      if (q.isEmpty) return true;
      final hay = '${t.title} ${t.artist} ${t.album} ${t.searchIndexHint}'.toLowerCase();
      return hay.contains(q);
    }).toList();
    list.sort((a, b) => (b.addedAt ?? DateTime(0)).compareTo(a.addedAt ?? DateTime(0)));
    return list;
  }

  void _emit() {
    _controller.add(List.unmodifiable(_tracks));
    _saveAsync();
  }

  Future<domain.Track?> getById(int id) async {
    for (final t in _tracks) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<int> upsertByHash({
    required String contentHash,
    required String path,
    required String title,
    String artist = '',
    String album = '',
    int durationMs = 0,
    bool isMissing = false,
    String searchIndex = '',
  }) async {
    final idx = _tracks.indexWhere((t) => t.contentHash == contentHash);
    if (idx >= 0) {
      final existing = _tracks[idx];
      _tracks[idx] = existing.copyWith(
        path: path,
        title: title,
        artist: artist,
        album: album,
        durationMs: durationMs,
        isMissing: isMissing,
        searchIndexHint: searchIndex,
        lyrics: existing.lyrics,
        hasLyrics: existing.hasLyrics,
      );
      _emit();
      return existing.id;
    }
    final track = domain.Track(
      id: _nextId++,
      contentHash: contentHash,
      path: path,
      title: title,
      artist: artist,
      album: album,
      durationMs: durationMs,
      isMissing: isMissing,
      searchIndexHint: searchIndex,
      addedAt: DateTime.now(),
    );
    _tracks.add(track);
    _emit();
    return track.id;
  }

  Future<void> toggleFavorite(int id, bool value) async {
    final idx = _tracks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    _tracks[idx] = _tracks[idx].copyWith(isFavorite: value);
    _emit();
  }

  Future<void> markMissing(int id, bool missing) async {
    final idx = _tracks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    _tracks[idx] = _tracks[idx].copyWith(isMissing: missing);
    _emit();
  }

  Future<void> updateDuration(int id, int durationMs) async {
    final idx = _tracks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    if (_tracks[idx].durationMs == durationMs) return;
    _tracks[idx] = _tracks[idx].copyWith(durationMs: durationMs);
    _emit();
  }

  Future<void> deleteTrack(int id) async {
    _tracks.removeWhere((t) => t.id == id);
    _emit();
  }

  Future<void> deleteTracks(Iterable<int> ids) async {
    final idSet = ids.toSet();
    _tracks.removeWhere((t) => idSet.contains(t.id));
    _emit();
  }

  Future<void> updateSyncOffset(int id, int offsetMs) async {
    final idx = _tracks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    _tracks[idx] = _tracks[idx].copyWith(syncOffsetMs: offsetMs);
    _emit();
  }

  Future<void> updateLyrics(int id, String lyrics) async {
    final idx = _tracks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    _tracks[idx] = _tracks[idx].copyWith(lyrics: lyrics, hasLyrics: lyrics.isNotEmpty);
    _emit();
  }

  Future<void> updateMetadata(
    int id, {
    required String title,
    required String artist,
    required String album,
    String? genre,
    String? lyrics,
    String? searchIndex,
  }) async {
    final idx = _tracks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    _tracks[idx] = _tracks[idx].copyWith(
      title: title,
      artist: artist,
      album: album,
      genre: genre,
      lyrics: lyrics,
      hasLyrics: lyrics != null ? lyrics.isNotEmpty : _tracks[idx].hasLyrics,
      searchIndexHint: searchIndex ?? _tracks[idx].searchIndexHint,
    );
    _emit();
  }

  Future<void> saveAppState(String key, String value) async {
    _state[key] = value;
    await _saveAsync();
  }

  Future<String?> readAppState(String key) async => _state[key];

  void dispose() {
    _controller.close();
  }
}
