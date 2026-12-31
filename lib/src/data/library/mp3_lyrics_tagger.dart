import 'dart:io';
import 'dart:typed_data';

class Mp3TagInfo {
  const Mp3TagInfo({
    this.title = '',
    this.artist = '',
    this.album = '',
    this.genre = '',
    this.lyrics = '',
  });

  final String title;
  final String artist;
  final String album;
  final String genre;
  final String lyrics;
}

/// MP3 파일에 표준 ID3v2 프레임(USLT, TIT2, TPE1, TALB, TCON)을
/// 직접 바이너리 읽기/임베딩하는 헬퍼.
///
/// `ffmpeg -metadata USLT=...`는 모바일 플레이어가 인식하지 못하는 `TXXX:USLT`로
/// 기록되므로, 기존 ID3v2 태그(앨범아트 등)를 보존한 채
/// 표준 프레임(UTF-16LE + BOM)을 기록한다.
class Mp3LyricsTagger {
  static Future<Mp3TagInfo?> readTags(String mp3Path) async {
    final file = File(mp3Path);
    if (!await file.exists()) return null;
    if (!mp3Path.toLowerCase().endsWith('.mp3')) return null;
    final bytes = await file.readAsBytes();
    return readTagsBytes(bytes);
  }

  static Mp3TagInfo? readTagsBytes(Uint8List bytes) {
    if (bytes.length < 10) return null;
    if (bytes[0] != 0x49 || bytes[1] != 0x44 || bytes[2] != 0x33) {
      return const Mp3TagInfo();
    }
    final ver = bytes[3];
    if (ver != 3 && ver != 4) return const Mp3TagInfo();

    final flags = bytes[5];
    final tagSize = _decodeSynchsafe(bytes, 6);
    final audioStart = (10 + tagSize).clamp(10, bytes.length);
    int offset = 10;
    if ((flags & 0x40) != 0 && offset + 4 <= audioStart) {
      final extSize = ver == 4 ? _decodeSynchsafe(bytes, offset) : _decodeUint32BE(bytes, offset) + 4;
      offset += extSize;
    }

    String title = '';
    String artist = '';
    String album = '';
    String genre = '';
    String lyrics = '';

    while (offset + 10 <= audioStart) {
      if (bytes[offset] == 0) break;
      final frameId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final frameSize = ver == 4 ? _decodeSynchsafe(bytes, offset + 4) : _decodeUint32BE(bytes, offset + 4);
      if (frameSize <= 0 || offset + 10 + frameSize > audioStart) break;
      final payload = Uint8List.sublistView(bytes, offset + 10, offset + 10 + frameSize);

      if (frameId == 'TIT2') title = _decodeTextFrame(payload);
      if (frameId == 'TPE1') artist = _decodeTextFrame(payload);
      if (frameId == 'TALB') album = _decodeTextFrame(payload);
      if (frameId == 'TCON') genre = _decodeTextFrame(payload);
      if (frameId == 'USLT') lyrics = _decodeUsltFrame(payload);

      offset += 10 + frameSize;
    }
    return Mp3TagInfo(title: title, artist: artist, album: album, genre: genre, lyrics: lyrics);
  }

  static Future<bool> embedUslt(String mp3Path, String lyrics) async {
    return embedTags(mp3Path, lyrics: lyrics);
  }

  static Future<bool> embedTags(
    String mp3Path, {
    String? title,
    String? artist,
    String? album,
    String? genre,
    String? lyrics,
  }) async {
    final file = File(mp3Path);
    if (!await file.exists()) return false;
    if (!mp3Path.toLowerCase().endsWith('.mp3')) return false;

    final bytes = await file.readAsBytes();
    final updated = embedTagsBytes(
      bytes,
      title: title,
      artist: artist,
      album: album,
      genre: genre,
      lyrics: lyrics,
    );
    if (updated == null) return false;

    final tempFile = File('$mp3Path.tmp_tag');
    await tempFile.writeAsBytes(updated, flush: true);
    await tempFile.rename(mp3Path);
    return true;
  }

  /// 테스트 및 메모리 처리를 위한 바이트 단위 USLT 임베딩.
  /// MP3 태그에는 타임스탬프(`[00:12.34]`)를 제거한 순수 가사만 저장한다.
  static Uint8List? embedUsltBytes(Uint8List bytes, String lyrics) {
    return embedTagsBytes(bytes, lyrics: lyrics);
  }

  static Uint8List? embedTagsBytes(
    Uint8List bytes, {
    String? title,
    String? artist,
    String? album,
    String? genre,
    String? lyrics,
  }) {
    if (bytes.length < 10) return null;

    final replaceIds = <String>{
      if (title != null) 'TIT2',
      if (artist != null) 'TPE1',
      if (album != null) 'TALB',
      if (genre != null) 'TCON',
      if (lyrics != null) 'USLT',
    };

    int majorVersion = 3;
    int audioStart = 0;
    final keptFrames = <Uint8List>[];

    if (bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) {
      // 기존 ID3v2 헤더 파싱
      final ver = bytes[3];
      if (ver == 3 || ver == 4) {
        majorVersion = ver;
        final flags = bytes[5];
        final tagSize = _decodeSynchsafe(bytes, 6);
        audioStart = (10 + tagSize).clamp(10, bytes.length);

        int offset = 10;
        if ((flags & 0x40) != 0 && offset + 4 <= audioStart) {
          final extSize = majorVersion == 4
              ? _decodeSynchsafe(bytes, offset)
              : _decodeUint32BE(bytes, offset) + 4;
          offset += extSize;
        }

        while (offset + 10 <= audioStart) {
          if (bytes[offset] == 0) break;

          final frameId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
          final frameSize = majorVersion == 4
              ? _decodeSynchsafe(bytes, offset + 4)
              : _decodeUint32BE(bytes, offset + 4);

          if (frameSize <= 0 || offset + 10 + frameSize > audioStart) {
            break;
          }

          final totalFrameLen = 10 + frameSize;
          if (!replaceIds.contains(frameId)) {
            keptFrames.add(Uint8List.sublistView(bytes, offset, offset + totalFrameLen));
          }
          offset += totalFrameLen;
        }
      }
    }

    if (title != null) keptFrames.add(_buildTextFrame('TIT2', title, majorVersion));
    if (artist != null) keptFrames.add(_buildTextFrame('TPE1', artist, majorVersion));
    if (album != null) keptFrames.add(_buildTextFrame('TALB', album, majorVersion));
    if (genre != null) keptFrames.add(_buildTextFrame('TCON', genre, majorVersion));
    if (lyrics != null) {
      final plainLyrics = stripTimestamps(lyrics);
      final hasKorean = RegExp(r'[\uAC00-\uD7A3\u1100-\u11FF\u3130-\u318F]').hasMatch(plainLyrics);
      final langBytes = (hasKorean ? 'kor' : 'eng').codeUnits;
      keptFrames.add(_buildUsltFrame(
        lyrics: plainLyrics,
        langBytes: langBytes,
        majorVersion: majorVersion,
      ));
    }

    final bodyBuilder = BytesBuilder(copy: false);
    for (final frame in keptFrames) {
      bodyBuilder.add(frame);
    }
    // 약간의 패딩 추가
    bodyBuilder.add(Uint8List(64));
    final tagBody = bodyBuilder.toBytes();

    final header = Uint8List(10);
    header[0] = 0x49; // 'I'
    header[1] = 0x44; // 'D'
    header[2] = 0x33; // '3'
    header[3] = majorVersion;
    header[4] = 0x00;
    header[5] = 0x00; // flags cleared
    _encodeSynchsafe(header, 6, tagBody.length);

    final out = BytesBuilder(copy: false);
    out.add(header);
    out.add(tagBody);
    out.add(Uint8List.sublistView(bytes, audioStart));
    return out.toBytes();
  }

  /// LRC/세그먼트 타임스탬프(`[00:12.34]`, `[00:12.345 --> 00:15.678]`)를 제거해 순수 가사만 반환한다.
  static String stripTimestamps(String raw) {
    final segRegex = RegExp(r'\[\s*\d{2}:\d{2}[\.,]\d{3}\s*-->\s*\d{2}:\d{2}[\.,]\d{3}\s*\]');
    final lrcRegex = RegExp(r'\[\d{2}:\d{2}(?:[\.,]\d{2,3})?\]');
    final lines = <String>[];
    for (final line in raw.split('\n')) {
      final cleaned = line.replaceAll(segRegex, '').replaceAll(lrcRegex, '').trim();
      if (cleaned.isNotEmpty) {
        lines.add(cleaned);
      }
    }
    return lines.join('\n');
  }

  static Uint8List _buildUsltFrame({
    required String lyrics,
    required List<int> langBytes,
    required int majorVersion,
  }) {
    // Payload:
    // [0] encoding = 0x01 (UTF-16 with BOM - ID3v2.3 & v2.4 모두 호환)
    // [1..3] language (3 bytes)
    // [4..7] empty content descriptor with BOM (0xFF, 0xFE, 0x00, 0x00)
    // [8..] BOM (0xFF, 0xFE) + UTF-16LE lyrics
    final payload = BytesBuilder(copy: false);
    payload.addByte(0x01);
    payload.add(langBytes);
    payload.addByte(0xFF);
    payload.addByte(0xFE);
    payload.addByte(0x00);
    payload.addByte(0x00);
    payload.addByte(0xFF);
    payload.addByte(0xFE);
    for (final unit in lyrics.codeUnits) {
      payload.addByte(unit & 0xFF);
      payload.addByte((unit >> 8) & 0xFF);
    }
    final payloadBytes = payload.toBytes();

    final frameHeader = Uint8List(10);
    frameHeader.setRange(0, 4, 'USLT'.codeUnits);
    if (majorVersion == 4) {
      _encodeSynchsafe(frameHeader, 4, payloadBytes.length);
    } else {
      _encodeUint32BE(frameHeader, 4, payloadBytes.length);
    }
    frameHeader[8] = 0x00;
    frameHeader[9] = 0x00;

    final frame = BytesBuilder(copy: false);
    frame.add(frameHeader);
    frame.add(payloadBytes);
    return frame.toBytes();
  }

  static Uint8List _buildTextFrame(String frameId, String text, int majorVersion) {
    final payload = BytesBuilder(copy: false);
    payload.addByte(0x01); // UTF-16 with BOM
    payload.addByte(0xFF);
    payload.addByte(0xFE);
    for (final unit in text.codeUnits) {
      payload.addByte(unit & 0xFF);
      payload.addByte((unit >> 8) & 0xFF);
    }
    final payloadBytes = payload.toBytes();

    final frameHeader = Uint8List(10);
    frameHeader.setRange(0, 4, frameId.codeUnits);
    if (majorVersion == 4) {
      _encodeSynchsafe(frameHeader, 4, payloadBytes.length);
    } else {
      _encodeUint32BE(frameHeader, 4, payloadBytes.length);
    }
    frameHeader[8] = 0x00;
    frameHeader[9] = 0x00;

    final frame = BytesBuilder(copy: false);
    frame.add(frameHeader);
    frame.add(payloadBytes);
    return frame.toBytes();
  }

  static String _decodeTextFrame(Uint8List payload) {
    if (payload.isEmpty) return '';
    return _decodeEncodedString(payload[0], Uint8List.sublistView(payload, 1)).replaceAll('\x00', '').trim();
  }

  static String _decodeUsltFrame(Uint8List payload) {
    if (payload.length < 4) return '';
    final enc = payload[0];
    int pos = 4; // skip encoding (1) + lang (3)
    if (enc == 1 || enc == 2) {
      while (pos + 1 < payload.length) {
        if (payload[pos] == 0 && payload[pos + 1] == 0) {
          pos += 2;
          break;
        }
        pos += 2;
      }
    } else {
      while (pos < payload.length) {
        if (payload[pos] == 0) {
          pos += 1;
          break;
        }
        pos += 1;
      }
    }
    if (pos >= payload.length) return '';
    return _decodeEncodedString(enc, Uint8List.sublistView(payload, pos)).replaceAll('\x00', '').trim();
  }

  static String _decodeEncodedString(int enc, Uint8List data) {
    if (data.isEmpty) return '';
    if (enc == 1 || enc == 2) {
      bool bigEndian = (enc == 2);
      int start = 0;
      if (data.length >= 2) {
        if (data[0] == 0xFF && data[1] == 0xFE) {
          bigEndian = false;
          start = 2;
        } else if (data[0] == 0xFE && data[1] == 0xFF) {
          bigEndian = true;
          start = 2;
        }
      }
      final units = <int>[];
      for (int i = start; i + 1 < data.length; i += 2) {
        final u = bigEndian ? ((data[i] << 8) | data[i + 1]) : (data[i] | (data[i + 1] << 8));
        units.add(u);
      }
      return String.fromCharCodes(units);
    }
    if (enc == 3) {
      return String.fromCharCodes(data);
    }
    return String.fromCharCodes(data);
  }

  static int _decodeSynchsafe(Uint8List b, int offset) {
    return ((b[offset] & 0x7F) << 21) |
        ((b[offset + 1] & 0x7F) << 14) |
        ((b[offset + 2] & 0x7F) << 7) |
        (b[offset + 3] & 0x7F);
  }

  static void _encodeSynchsafe(Uint8List b, int offset, int value) {
    b[offset] = (value >> 21) & 0x7F;
    b[offset + 1] = (value >> 14) & 0x7F;
    b[offset + 2] = (value >> 7) & 0x7F;
    b[offset + 3] = value & 0x7F;
  }

  static int _decodeUint32BE(Uint8List b, int offset) {
    return (b[offset] << 24) |
        (b[offset + 1] << 16) |
        (b[offset + 2] << 8) |
        b[offset + 3];
  }

  static void _encodeUint32BE(Uint8List b, int offset, int value) {
    b[offset] = (value >> 24) & 0xFF;
    b[offset + 1] = (value >> 16) & 0xFF;
    b[offset + 2] = (value >> 8) & 0xFF;
    b[offset + 3] = value & 0xFF;
  }
}
