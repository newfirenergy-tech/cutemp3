import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:cutemp3/src/data/library/library_service.dart';
import 'package:cutemp3/src/data/library/mp3_lyrics_tagger.dart';

void main() {
  test('Mp3LyricsTagger embeds standard ID3v2.3 USLT frame and preserves audio bytes', () {
    // Minimal fake MP3 frame bytes (no existing ID3 tag)
    final fakeAudio = Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06]);
    const lyrics = '[00:01.00] 안녕하세요\n[00:05.00] 테스트 가사';

    final tagged = Mp3LyricsTagger.embedUsltBytes(fakeAudio, lyrics);
    expect(tagged, isNotNull);
    // Starts with ID3v2.3 header
    expect(String.fromCharCodes(tagged!.sublist(0, 3)), 'ID3');
    expect(tagged[3], 3);
    // Contains USLT frame ID
    final taggedStr = String.fromCharCodes(tagged);
    expect(taggedStr.contains('USLT'), isTrue);
    expect(taggedStr.contains('kor'), isTrue);
    // Preserves trailing fake audio bytes
    expect(tagged.sublist(tagged.length - fakeAudio.length), fakeAudio);
    // Timestamps should be stripped from MP3 USLT tag
    expect(Mp3LyricsTagger.stripTimestamps(lyrics), '안녕하세요\n테스트 가사');
    expect(taggedStr.contains('00:01.00'), isFalse);

    // Re-embedding replaces previous USLT without duplicating
    final retagged = Mp3LyricsTagger.embedUsltBytes(tagged, '[00:02.00] 새 가사');
    expect(retagged, isNotNull);
    final retaggedStr = String.fromCharCodes(retagged!);
    expect('USLT'.allMatches(retaggedStr).length, 1);
  });

  test('Mp3LyricsTagger embeds and reads TIT2, TPE1, TALB, TCON, USLT frames', () {
    final fakeAudio = Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06]);
    final tagged = Mp3LyricsTagger.embedTagsBytes(
      fakeAudio,
      title: 'Unwind & Chill',
      artist: 'Infinite Round',
      album: 'After Work',
      genre: 'Lo-Fi',
      lyrics: '[00:12.00] Unwind and chill',
    );
    expect(tagged, isNotNull);
    final info = Mp3LyricsTagger.readTagsBytes(tagged!);
    expect(info, isNotNull);
    expect(info!.title, 'Unwind & Chill');
    expect(info.artist, 'Infinite Round');
    expect(info.album, 'After Work');
    expect(info.genre, 'Lo-Fi');
    expect(info.lyrics, 'Unwind and chill');
  });

  test('LibraryService.isHallucinationText detects repetitive intro loops', () {
    expect(LibraryService.isHallucinationText('O o o o o o o o o o'), isTrue);
    expect(LibraryService.isHallucinationText('Ooh, ooh, ooh, ooh, ooh'), isTrue);
    expect(LibraryService.isHallucinationText('Thank you for watching. Please subscribe'), isTrue);
    expect(LibraryService.isHallucinationText('Unwind and chill like the silence'), isFalse);
  });
}
