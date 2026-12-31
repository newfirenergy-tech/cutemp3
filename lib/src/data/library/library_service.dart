import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../domain/player/track.dart' as domain;
import '../db/track_repository.dart';
import 'mp3_lyrics_tagger.dart';

final libraryServiceProvider = Provider<LibraryService>((ref) {
  return LibraryService(ref.watch(trackRepositoryProvider), ref);
});

final libraryQueryProvider = StateProvider<String>((ref) => '');
final favoritesOnlyProvider = StateProvider<bool>((ref) => false);

final tracksProvider = StreamProvider<List<domain.Track>>((ref) {
  final repo = ref.watch(trackRepositoryProvider);
  final query = ref.watch(libraryQueryProvider);
  final fav = ref.watch(favoritesOnlyProvider);
  return repo.watchAll(query: query, favoritesOnly: fav);
});

class SttExtractionState {
  final bool isExtracting;
  final String? trackTitle;
  final double progress;
  final String statusMessage;

  const SttExtractionState({
    this.isExtracting = false,
    this.trackTitle,
    this.progress = 0.0,
    this.statusMessage = '',
  });

  SttExtractionState copyWith({
    bool? isExtracting,
    String? trackTitle,
    double? progress,
    String? statusMessage,
  }) {
    return SttExtractionState(
      isExtracting: isExtracting ?? this.isExtracting,
      trackTitle: trackTitle ?? this.trackTitle,
      progress: progress ?? this.progress,
      statusMessage: statusMessage ?? this.statusMessage,
    );
  }
}

class SttNotifier extends StateNotifier<SttExtractionState> {
  SttNotifier() : super(const SttExtractionState());

  void start(String title) {
    state = SttExtractionState(
      isExtracting: true,
      trackTitle: title,
      progress: 0.0,
      statusMessage: '🎙️ [$title] 가사 추출 중... (0%)',
    );
  }

  void startWithMsg(String title, String msg) {
    state = SttExtractionState(
      isExtracting: true,
      trackTitle: title,
      progress: 0.0,
      statusMessage: msg,
    );
  }

  void updateProgress(double progress, String msg) {
    state = state.copyWith(
      progress: progress,
      statusMessage: msg,
    );
  }

  void finish(String msg) {
    state = SttExtractionState(
      isExtracting: false,
      trackTitle: null,
      progress: 1.0,
      statusMessage: msg,
    );
  }

  void error(String err) {
    state = SttExtractionState(
      isExtracting: false,
      trackTitle: null,
      progress: 0.0,
      statusMessage: err,
    );
  }
}

final sttExtractionProvider = StateNotifierProvider<SttNotifier, SttExtractionState>((ref) {
  return SttNotifier();
});

class LibraryService {
  LibraryService(this._repo, this._ref);
  final TrackRepository _repo;
  final Ref _ref;

  static const supported = {'.mp3', '.flac', '.m4a', '.wav', '.ogg'};

  // STT/Whisper 경로 설정 (기본값). 추후 설정 화면에서 사용자 지정 경로로 교체 권장.
  static const String defaultWhisperCliPath =
      '/mnt/hdd1tb/models/whisper.cpp/build/bin/whisper-cli';
  static const String defaultModelPath = '/mnt/hdd1tb/models/ggml-base.bin';

  bool _isExtracting = false;
  domain.Track? _extractingTrack;
  domain.Track? _pendingTrack;

  Future<int> pickAndScanFolder() async {
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: '음악 폴더 선택');
    if (dir == null) return 0;
    return scanDirectory(dir);
  }

  Future<void> autoLoadLastFolder() async {
    final lastFolder = await _repo.readAppState('last_folder');
    if (lastFolder != null && lastFolder.isNotEmpty) {
      if (await Directory(lastFolder).exists()) {
        await scanDirectory(lastFolder);
      }
    }
  }

  Future<void> extractLyricsInBackground(
    domain.Track track,
    String modelPath, {
    void Function(String)? onFinished,
    void Function(String)? onError,
  }) async {
    if (_extractingTrack?.id == track.id) {
      return;
    }
    if (_isExtracting) {
      _pendingTrack = track;
      _ref.read(sttExtractionProvider.notifier).startWithMsg(track.title, '⏳ 대기 중 (현재 추출 완료 후 시작)...');
      return;
    }
    _isExtracting = true;
    _extractingTrack = track;
    _runExtraction(track, modelPath, onFinished: onFinished, onError: onError);
  }

  Future<void> _runExtraction(
    domain.Track track,
    String modelPath, {
    void Function(String)? onFinished,
    void Function(String)? onError,
  }) async {
    _ref.read(sttExtractionProvider.notifier).start(track.title);
    Timer? progressTimer;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final tempWavPath = '/tmp/cutemp3_stt_$stamp.wav';
    bool createdTempWav = false;

    try {
      final cliPath = defaultWhisperCliPath;
      final audioPath = track.path;

      if (!await File(cliPath).exists() || !await File(modelPath).exists() || !await File(audioPath).exists()) {
        throw Exception('whisper-cli 바이너리, 모델 파일 또는 오디오 파일을 찾을 수 없습니다.');
      }

      // 16kHz 모노 PCM WAV(보컬 대역 강조 필터 적용)로 선변환하여 MP3 디코딩 오류 및 반주에 의한 환각 방지
      String inputPathForWhisper = audioPath;
      try {
        _ref.read(sttExtractionProvider.notifier).updateProgress(0.03, '🎙️ [${track.title}] 오디오 전처리 중...');
        final wavRes = await Process.run('ffmpeg', [
          '-y',
          '-i',
          audioPath,
          '-vn',
          '-af',
          'highpass=f=160,lowpass=f=4500,dynaudnorm',
          '-ar',
          '16000',
          '-ac',
          '1',
          '-c:a',
          'pcm_s16le',
          tempWavPath,
        ]);
        if (wavRes.exitCode == 0 && await File(tempWavPath).exists()) {
          inputPathForWhisper = tempWavPath;
          createdTempWav = true;
        }
      } catch (_) {}

      int probedDurationMs = track.durationMs;
      if (probedDurationMs <= 0) {
        try {
          final probe = await Process.run('ffprobe', [
            '-v',
            'error',
            '-show_entries',
            'format=duration',
            '-of',
            'default=noprint_wrappers=1:nokey=1',
            inputPathForWhisper,
          ]);
          if (probe.exitCode == 0) {
            final secs = double.tryParse(probe.stdout.toString().trim());
            if (secs != null && secs > 0) {
              probedDurationMs = (secs * 1000).round();
            }
          }
        } catch (_) {}
      }

      String dtwPreset = 'base';
      if (modelPath.contains('small')) {
        dtwPreset = 'small';
      } else if (modelPath.contains('medium')) {
        dtwPreset = 'medium';
      } else if (modelPath.contains('large')) {
        dtwPreset = 'large';
      } else if (modelPath.contains('tiny')) {
        dtwPreset = 'tiny';
      }

      final tempOutBase = '/tmp/cutemp3_lrc_$stamp';
      final process = await Process.start(
        'nice',
        [
          '-n',
          '19',
          cliPath,
          '-t',
          '4',
          '-pp',
          '-ml',
          '35',
          '-sow',
          '-mc',
          '0',
          '-sns',
          '-m',
          modelPath,
          '-dtw',
          dtwPreset,
          '-olrc',
          '-of',
          tempOutBase,
          '-f',
          inputPathForWhisper,
          '-l',
          'auto',
        ],
        environment: {
          'LD_LIBRARY_PATH': '/mnt/hdd1tb/models/whisper.cpp/build/bin',
        },
      );

      final stdoutBuf = StringBuffer();
      final stderrBuf = StringBuffer();

      final totalMs = probedDurationMs > 0 ? probedDurationMs : 180000;
      double currentProgress = 0.05;
      _ref.read(sttExtractionProvider.notifier).updateProgress(currentProgress, '🎙️ [${track.title}] 가사 추출 중... 5%');

      final timestampRegex = RegExp(r'-->\s*(\d{2}):(\d{2}):(\d{2})[\.,](\d{3})|-->\s*(\d{2}):(\d{2})[\.,](\d{3})');

      void parseProgress(String data) {
        for (final line in data.split('\n')) {
          final match = timestampRegex.firstMatch(line);
          if (match != null) {
            int currentMs = 0;
            if (match.group(1) != null) {
              final h = int.parse(match.group(1)!);
              final m = int.parse(match.group(2)!);
              final s = int.parse(match.group(3)!);
              final ms = int.parse(match.group(4)!);
              currentMs = h * 3600000 + m * 60000 + s * 1000 + ms;
            } else if (match.group(5) != null) {
              final m = int.parse(match.group(5)!);
              final s = int.parse(match.group(6)!);
              final ms = int.parse(match.group(7)!);
              currentMs = m * 60000 + s * 1000 + ms;
            }
            if (currentMs > 0) {
              final prog = (currentMs / totalMs).clamp(0.05, 0.98);
              if (prog > currentProgress) {
                currentProgress = prog;
                final pct = (currentProgress * 100).toInt();
                _ref.read(sttExtractionProvider.notifier).updateProgress(currentProgress, '🎙️ [${track.title}] 가사 추출 중... $pct%');
              }
            }
          }
        }
      }

      progressTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (currentProgress < 0.90) {
          currentProgress = (currentProgress + 0.02).clamp(0.05, 0.90);
          final pct = (currentProgress * 100).toInt();
          _ref.read(sttExtractionProvider.notifier).updateProgress(currentProgress, '🎙️ [${track.title}] 가사 추출 중... $pct%');
        }
      });

      process.stdout.transform(const Utf8Decoder()).listen((data) {
        stdoutBuf.write(data);
        parseProgress(data);
      });

      process.stderr.transform(const Utf8Decoder()).listen((data) {
        stderrBuf.write(data);
        parseProgress(data);
      });

      final exitCode = await process.exitCode;

      if (exitCode != 0) {
        throw Exception('whisper-cli 실행 실패: ' + stderrBuf.toString());
      }

      String rawOutput = '';
      final lrcFile = File('$tempOutBase.lrc');
      if (await lrcFile.exists()) {
        rawOutput = await lrcFile.readAsString();
        try { await lrcFile.delete(); } catch (_) {}
      } else {
        rawOutput = stdoutBuf.toString();
      }
      final cleanOutput = rawOutput
          .split('\n')
          .where((l) => !l.contains('progress =') && !l.contains('main: processing') && !l.contains('[by:whisper.cpp]'))
          .join('\n')
          .trim();

      // 초반 0~30초 구간에서 인트로 반주로 인해 반복 환각(O o o 등)이 발생했거나 가사가 누락된 경우
      // 보컬 에너지 상승 지점(onset)부터 30초까지 재추출하여 복구
      final recoveredOutput = createdTempWav
          ? await _recoverIntroIfHallucinated(
              cleanOutput: cleanOutput,
              wavPath: tempWavPath,
              cliPath: cliPath,
              modelPath: modelPath,
              dtwPreset: dtwPreset,
              stamp: stamp,
              trackTitle: track.title,
            )
          : cleanOutput;

      // 16kHz WAV 전처리로 원본 타임스탬프가 실제 재생 시간과 1:1 일치하므로
      // 아웃트로 길이로 인한 누적 밀림을 유발하던 선형 스케일링을 제거하고 원본 타임스탬프 유지
      final formattedLyrics = recoveredOutput.isNotEmpty
          ? recoveredOutput
          : '[00:00.00] 🎙️ 음성 인식 결과가 비어있거나 보컬을 감지하지 못했습니다.';

      await _repo.updateLyrics(track.id, formattedLyrics);

      try {
        final audioFile = File(track.path);
        if (await audioFile.exists()) {
          final lastDot = audioFile.path.lastIndexOf('.');
          final lrcPath = lastDot > 0 ? audioFile.path.substring(0, lastDot) + '.lrc' : audioFile.path + '.lrc';
          await File(lrcPath).writeAsString(formattedLyrics);

          if (audioFile.path.toLowerCase().endsWith('.mp3')) {
            await Mp3LyricsTagger.embedUslt(audioFile.path, formattedLyrics);
          }
        }
      } catch (_) {}

      _ref.read(sttExtractionProvider.notifier).finish('🎉 [' + track.title + '] 가사 추출 및 저장 완료!');
      if (onFinished != null) onFinished(formattedLyrics);
    } catch (e) {
      _ref.read(sttExtractionProvider.notifier).error('❌ [' + track.title + '] 추출 실패: $e');
      if (onError != null) onError(e.toString());
    } finally {
      progressTimer?.cancel();
      if (createdTempWav) {
        try {
          await File(tempWavPath).delete();
        } catch (_) {}
      }
      _isExtracting = false;
      _extractingTrack = null;
      if (_pendingTrack != null) {
        final nextTrack = _pendingTrack!;
        _pendingTrack = null;
        if (_extractingTrack?.id != nextTrack.id) {
          extractLyricsInBackground(nextTrack, modelPath);
        }
      }
    }
  }

  Future<int> scanDirectory(String rootPath) async {
    await _repo.saveAppState('last_folder', rootPath);
    final root = Directory(rootPath);
    if (!await root.exists()) return 0;
    var imported = 0;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final ext = _ext(entity.path);
      if (!supported.contains(ext)) continue;
      try {
        final stat = await entity.stat();
        final hash = await _contentHash(entity, stat.size);
        final title = _basenameWithoutExt(entity.path);
        final searchIndex = buildSearchIndex(title, '', '');
        await _repo.upsertByHash(
          contentHash: hash,
          path: entity.path,
          title: title,
          searchIndex: searchIndex,
        );
        imported++;
      } catch (_) {}
    }
    return imported;
  }

  Future<void> toggleFavorite(domain.Track track) => _repo.toggleFavorite(track.id, !track.isFavorite);

  /// 초반 0~30초 구간에 반복 환각이 있거나 가사가 비어있으면 보컬 에너지 시작점부터 30초까지 재추출한다.
  Future<String> _recoverIntroIfHallucinated({
    required String cleanOutput,
    required String wavPath,
    required String cliPath,
    required String modelPath,
    required String dtwPreset,
    required int stamp,
    required String trackTitle,
  }) async {
    final lrcLineRegex = RegExp(r'^\[(\d{2}):(\d{2})(?:\.(\d{2,3}))?\]\s*(.*)$');
    final lines = cleanOutput.split('\n');
    final introLines = <({int ms, String text})>[];
    final restLines = <String>[];

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final m = lrcLineRegex.firstMatch(line);
      if (m == null) {
        restLines.add(line);
        continue;
      }
      final min = int.parse(m.group(1)!);
      final sec = int.parse(m.group(2)!);
      final msPart = m.group(3);
      final ms = msPart != null ? int.parse(msPart.padRight(3, '0').substring(0, 3)) : 0;
      final totalMs = min * 60000 + sec * 1000 + ms;
      final text = m.group(4)!.trim();
      if (totalMs < 30000) {
        introLines.add((ms: totalMs, text: text));
      } else {
        restLines.add(line);
      }
    }

    final hasHallucination = introLines.any((e) => isHallucinationText(e.text));
    final missingIntro = introLines.isEmpty && restLines.isNotEmpty;
    if (!hasHallucination && !missingIntro) {
      return cleanOutput;
    }

    // 0~30초 구간에서 인트로 직후 보컬 시작 추정 지점 탐색 (기본 10초, 또는 에너지 상승 지점)
    final onsetMs = await _estimateVocalOnsetMs(wavPath);
    if (onsetMs >= 26000) {
      final keptIntro = introLines.where((e) => !isHallucinationText(e.text)).map((e) => _formatLrcLine(e.ms, e.text));
      return [...keptIntro, ...restLines].join('\n');
    }

    final slicePath = '/tmp/cutemp3_intro_$stamp.wav';
    final sliceOutBase = '/tmp/cutemp3_intro_lrc_$stamp';
    try {
      _ref.read(sttExtractionProvider.notifier).updateProgress(0.95, '🎙️ [$trackTitle] 초반 가사 정밀 재추출 중...');
      final onsetSec = (onsetMs / 1000.0).toStringAsFixed(2);
      final durSec = ((30500 - onsetMs) / 1000.0).toStringAsFixed(2);
      final cutRes = await Process.run('ffmpeg', [
        '-y',
        '-v',
        'error',
        '-ss',
        onsetSec,
        '-i',
        wavPath,
        '-t',
        durSec,
        '-c',
        'copy',
        slicePath,
      ]);
      if (cutRes.exitCode != 0 || !await File(slicePath).exists()) {
        final keptIntro = introLines.where((e) => !isHallucinationText(e.text)).map((e) => _formatLrcLine(e.ms, e.text));
        return [...keptIntro, ...restLines].join('\n');
      }

      // 본문 가사에서 언어 힌트 추정 (한글이 없으면 영어 등, 있으면 auto)
      final restText = restLines.join(' ');
      final hasKorean = RegExp(r'[\uAC00-\uD7A3]').hasMatch(restText);
      final langArg = (!hasKorean && RegExp(r'[A-Za-z]{3,}').hasMatch(restText)) ? 'en' : 'auto';

      final proc = await Process.run(
        'nice',
        [
          '-n',
          '19',
          cliPath,
          '-t',
          '4',
          '-ml',
          '35',
          '-sow',
          '-mc',
          '0',
          '-sns',
          '-m',
          modelPath,
          '-dtw',
          dtwPreset,
          '-olrc',
          '-of',
          sliceOutBase,
          '-f',
          slicePath,
          '-l',
          langArg,
        ],
        environment: {
          'LD_LIBRARY_PATH': '/mnt/hdd1tb/models/whisper.cpp/build/bin',
        },
      );

      final recoveredIntro = <String>[];
      final lrcFile = File('$sliceOutBase.lrc');
      if (proc.exitCode == 0 && await lrcFile.exists()) {
        final sliceLrc = await lrcFile.readAsString();
        for (final rawLine in sliceLrc.split('\n')) {
          final m = lrcLineRegex.firstMatch(rawLine.trim());
          if (m == null) continue;
          final min = int.parse(m.group(1)!);
          final sec = int.parse(m.group(2)!);
          final msPart = m.group(3);
          final ms = msPart != null ? int.parse(msPart.padRight(3, '0').substring(0, 3)) : 0;
          final text = m.group(4)!.trim();
          if (text.isEmpty || isHallucinationText(text)) continue;
          final shiftedMs = onsetMs + min * 60000 + sec * 1000 + ms;
          if (shiftedMs < 30500) {
            recoveredIntro.add(_formatLrcLine(shiftedMs, text));
          }
        }
      }

      if (recoveredIntro.isEmpty) {
        final keptIntro = introLines.where((e) => !isHallucinationText(e.text)).map((e) => _formatLrcLine(e.ms, e.text));
        return [...keptIntro, ...restLines].join('\n');
      }
      return [...recoveredIntro, ...restLines].join('\n');
    } catch (_) {
      final keptIntro = introLines.where((e) => !isHallucinationText(e.text)).map((e) => _formatLrcLine(e.ms, e.text));
      return [...keptIntro, ...restLines].join('\n');
    } finally {
      try { await File(slicePath).delete(); } catch (_) {}
      try { await File('$sliceOutBase.lrc').delete(); } catch (_) {}
    }
  }

  /// 16kHz 모노 WAV의 앞 28초에서 인트로 이후 에너지가 본격적으로 올라가는 지점(ms)을 추정한다.
  static Future<int> _estimateVocalOnsetMs(String wavPath) async {
    try {
      final file = File(wavPath);
      final raf = await file.open();
      try {
        // WAV 44바이트 헤더 이후 최대 28초 (28 * 16000 * 2 = 896000 bytes)
        await raf.setPosition(44);
        final raw = await raf.read(896000);
        if (raw.length < 16000 * 2 * 6) return 10000;
        // 500ms 단위(8000샘플 = 16000바이트) RMS 계산
        const bytesPerBin = 16000;
        final bins = raw.length ~/ bytesPerBin;
        final rms = List<double>.filled(bins, 0.0);
        double maxRms = 0.0;
        for (int b = 0; b < bins; b++) {
          double sumSq = 0.0;
          final base = b * bytesPerBin;
          for (int i = 0; i < bytesPerBin; i += 2) {
            int s = raw[base + i] | (raw[base + i + 1] << 8);
            if (s >= 0x8000) s -= 0x10000;
            final norm = s / 32768.0;
            sumSq += norm * norm;
          }
          rms[b] = sumSq / (bytesPerBin / 2);
          if (rms[b] > maxRms) maxRms = rms[b];
        }
        // 초반 4초 평균 대비 에너지가 유의미하게 상승하는 첫 구간 탐색 (최소 6초~최대 16초)
        final earlyAvg = rms.take(8).fold<double>(0.0, (a, b) => a + b) / 8.0;
        final threshold = (earlyAvg * 1.45).clamp(maxRms * 0.15, maxRms * 0.6);
        for (int b = 12; b < bins && b <= 32; b++) {
          if (rms[b] >= threshold) {
            return (b * 500 - 500).clamp(6000, 15000);
          }
        }
      } finally {
        await raf.close();
      }
    } catch (_) {}
    return 11000;
  }

  static bool isHallucinationText(String text) {
    final lower = text.trim().toLowerCase();
    if (lower.isEmpty) return true;
    if (lower.contains('thank you for watching') ||
        lower.contains('subscribe and like') ||
        lower.contains('please subscribe')) {
      return true;
    }
    // 동일 1~2글자 토큰이 4회 이상 반복되는 경우 (예: "O o o o o", "ooh ooh ooh")
    final tokens = lower.replaceAll(RegExp(r'[^a-z0-9가-힣\s]'), ' ').split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.length >= 4) {
      final unique = tokens.toSet();
      if (unique.length == 1 && tokens.first.length <= 3) return true;
      if (unique.length <= 2 && tokens.length >= 6) return true;
    }
    return false;
  }

  static String _formatLrcLine(int ms, String text) {
    final m = (ms ~/ 60000).toString().padLeft(2, '0');
    final s = ((ms % 60000) ~/ 1000).toString().padLeft(2, '0');
    final cs = ((ms % 1000) ~/ 10).toString().padLeft(2, '0');
    return '[$m:$s.$cs] $text';
  }

  static String _ext(String path) {
    final normalized = path.replaceAll('\\', '/');
    final name = normalized.split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot < 0) return '';
    return name.substring(dot).toLowerCase();
  }

  static String _basenameWithoutExt(String path) {
    final normalized = path.replaceAll('\\', '/');
    final name = normalized.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? name : name.substring(0, dot);
  }

  static Future<String> _contentHash(File file, int size) async {
    final raf = await file.open();
    try {
      const sampleSize = 64 * 1024;
      final headLen = size < sampleSize ? size : sampleSize;
      final head = await raf.read(headLen);
      final tailStart = size > sampleSize ? size - sampleSize : 0;
      await raf.setPosition(tailStart);
      final tail = await raf.read(size - tailStart);
      final digest = sha1.convert([size & 0xff, (size >> 8) & 0xff, ...head, ...tail]);
      return digest.toString();
    } finally {
      await raf.close();
    }
  }

  static String buildSearchIndex(String title, String artist, String album) {
    final base = ('$title $artist $album').toLowerCase();
    final initial = _koreanInitials(title);
    return '$base $initial';
  }

  static String _koreanInitials(String input) {
    const initials = [
      'ㄱ','ㄲ','ㄴ','ㄷ','ㄸ','ㄹ','ㅁ','ㅂ','ㅃ','ㅅ','ㅆ','ㅇ','ㅈ','ㅉ','ㅊ','ㅋ','ㅌ','ㅍ','ㅎ'
    ];
    final buf = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0xAC00 && rune <= 0xD7A3) {
        final index = ((rune - 0xAC00) / 588).floor();
        buf.write(initials[index]);
      } else {
        buf.writeCharCode(rune);
      }
    }
    return buf.toString().toLowerCase();
  }
}
