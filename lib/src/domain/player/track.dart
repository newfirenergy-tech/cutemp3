class Track {
  const Track({
    required this.id,
    required this.contentHash,
    required this.path,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    this.genre,
    this.coverCachePath,
    this.hasLyrics = false,
    this.isFavorite = false,
    this.isMissing = false,
    this.addedAt,
    this.searchIndexHint = '',
    this.lyrics,
    this.syncOffsetMs = 0,
  });

  final int id;
  final String contentHash;
  final String path;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String? genre;
  final String? coverCachePath;
  final bool hasLyrics;
  final bool isFavorite;
  final bool isMissing;
  final DateTime? addedAt;
  final String searchIndexHint;
  final String? lyrics;
  final int syncOffsetMs;

  Map<String, dynamic> toMap() => {
        'id': id,
        'contentHash': contentHash,
        'path': path,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': durationMs,
        'genre': genre,
        'coverCachePath': coverCachePath,
        'hasLyrics': hasLyrics,
        'isFavorite': isFavorite,
        'isMissing': isMissing,
        'addedAt': addedAt?.toIso8601String(),
        'searchIndexHint': searchIndexHint,
        'lyrics': lyrics,
        'syncOffsetMs': syncOffsetMs,
      };

  factory Track.fromMap(Map<String, dynamic> map) => Track(
        id: map['id'] ?? 0,
        contentHash: map['contentHash'] ?? '',
        path: map['path'] ?? '',
        title: map['title'] ?? '',
        artist: map['artist'] ?? '',
        album: map['album'] ?? '',
        durationMs: map['durationMs'] ?? 0,
        genre: map['genre'],
        coverCachePath: map['coverCachePath'],
        hasLyrics: map['hasLyrics'] ?? false,
        isFavorite: map['isFavorite'] ?? false,
        isMissing: map['isMissing'] ?? false,
        addedAt: map['addedAt'] != null ? DateTime.parse(map['addedAt']) : null,
        searchIndexHint: map['searchIndexHint'] ?? '',
        lyrics: map['lyrics'],
        syncOffsetMs: map['syncOffsetMs'] ?? 0,
      );

  Track copyWith({
    String? path,
    String? title,
    String? artist,
    String? album,
    int? durationMs,
    String? genre,
    String? coverCachePath,
    bool? hasLyrics,
    bool? isFavorite,
    bool? isMissing,
    DateTime? addedAt,
    String? searchIndexHint,
    String? lyrics,
    int? syncOffsetMs,
  }) {
    return Track(
      id: id,
      contentHash: contentHash,
      path: path ?? this.path,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      durationMs: durationMs ?? this.durationMs,
      genre: genre ?? this.genre,
      coverCachePath: coverCachePath ?? this.coverCachePath,
      hasLyrics: hasLyrics ?? (lyrics != null || (this.hasLyrics)),
      isFavorite: isFavorite ?? this.isFavorite,
      isMissing: isMissing ?? this.isMissing,
      addedAt: addedAt ?? this.addedAt,
      searchIndexHint: searchIndexHint ?? this.searchIndexHint,
      lyrics: lyrics ?? this.lyrics,
      syncOffsetMs: syncOffsetMs ?? this.syncOffsetMs,
    );
  }
}
