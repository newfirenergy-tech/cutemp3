import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/app_database.dart';
import '../data/db/track_repository.dart';
import '../platform/audio_player_adapter.dart';
import '../platform/media_kit_audio_adapter.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final trackRepositoryProvider = Provider<TrackRepository>((ref) {
  final repo = TrackRepository(ref.watch(databaseProvider));
  ref.onDispose(repo.dispose);
  return repo;
});

final audioAdapterProvider = Provider<AudioPlayerAdapter>((ref) {
  final adapter = MediaKitAudioAdapter();
  ref.onDispose(adapter.dispose);
  return adapter;
});

final buildHistoryProvider = Provider((ref) => [
  '• V1.0.51: 이퀄라이저 반응 속도 조절 범위 최대 3.0x까지 확장, 재생 목록 우클릭 메뉴에 MP3 곡 상세정보 확인 및 태그(제목/아티스트/앨범/장르/가사) 직접 수정·저장 기능 추가',
  '• V1.0.50: MP3 파일 ID3v2 USLT 태그 저장 시 LRC 타임스탬프를 제거해 순수 가사만 저장(.lrc 파일·앱 내 싱크 가사는 유지), 설정 메뉴에 재생바 이퀄라이저 반응 속도(0.3x~2.0x) 조절 및 영구 저장 기능 추가',
  '• V1.0.49: 인트로 반주로 인한 Whisper 초반 30초 반복 환각(O o o 등) 자동 감지 및 보컬 대역 강조(160Hz~4.5kHz)·에너지 온셋 기반 재추출 복구 적용, ID3v2 USLT UTF-16 디스크립터 BOM 보정',
  '• V1.0.48: 모바일 호환 표준 ID3v2 USLT 바이너리 가사 태그 임베딩(Mp3LyricsTagger) 적용, 재생바 이퀄라이저 실제 오디오 에너지 연동 및 속도 안정화, 한곡 반복 재생 시 가사 하이라이트 중앙 스크롤 보정',
  '• V1.0.47: 스모크 테스트 오류 수정(MascotPanel ref.listen 위치, NowPlayingBar 좁은 폭 오버플로우), Whisper.cpp 가사 추출 앞부분 누락 및 싱크 밀림 개선(ffmpeg 16kHz WAV 선변환, -nth 0.85/-sns 적용, 왜곡 스케일링 제거)',
  '• V1.0.46: 설정 메뉴에 프로그램 소개와 Whisper.cpp / ggml-base.bin 다운로드 링크, 음성 가사 추출 AI 사용 방법 안내 추가',
  '• V1.0.45: 재생 리스트에서 Ctrl(맥 Cmd)+클릭으로 여러 곡을 다중 선택하고 한 번에 리스트에서 삭제하는 기능 추가',
  '• V1.0.44: 핸드폰 및 모바일 플레이어 완벽 호환을 위해 순수 Python 기반 ID3v2 USLT(Unsynchronized Lyrics) 바이너리 태그 직접 임베딩 방식으로 MP3 가사 저장 개선',
  '• V1.0.43: VLC 등 데스크톱 플레이어 호환을 위해 동명의 .lrc 파일 생성 기능 복원 (MP3 태그 내장 및 .lrc 파일 동시 지원으로 완벽한 호환성 확보)',
  '• V1.0.42: MP3 파일 내 가사 임베딩 시 모바일 음악 플레이어 표준 ID3v2 USLT(Unsynchronized Lyrics) 태그(-metadata USLT) 추가 지원으로 핸드폰 재생 시 가사 연동 호환성 완성',
  '• V1.0.41: 이퀄라이저 비주얼라이저의 애니메이션 속도를 약 30% 더 부드럽고 여유롭게(2초 주기) 조정',
  '• V1.0.40: Whisper.cpp 네이티브 LRC 생성 옵션(-olrc 및 -of)을 적용하여 싱크 정확도와 타임스탬프 일치율을 최고 수준으로 향상',
  '• V1.0.39: 재생바 상단 이퀄라이저 비주얼라이저를 더 위로 배치하고 투명도 50%(0.5 opacity)를 적용하여 시각적 자연스러움 개선',
  '• V1.0.38: 재생되지 않은 미반주/회색 영역의 이퀄라이저 숨김 처리, 베이스 드럼 타격(Beat Hit), 보컬(Mid), 하이햇(Treble) 대역별 특성을 살린 실감형 음악 반응형 스펙트럼 비주얼라이저 고도화',
  '• V1.0.37: 이퀄라이저 비주얼라이저를 실제 음악 재생 위치(positionMs) 및 곡별 박자(Beat Pulse)와 직접 연동하여 음악에 맞춰 반응하도록 대폭 개선 (애니메이션 주기 1.5초 및 위치 싱크)',
  '• V1.0.36: 이퀄라이저 비주얼라이저의 애니메이션 속도를 부드럽고 자연스럽게 늦추고 대역별 위상(Phase)을 차등 적용하여 음악에 맞춘 유기적인 움직임으로 개선',
  '• V1.0.35: 기본 컬러 테마를 민트(Mint, 0xFF4CAF50)로 변경, 이퀄라이저 비주얼라이저를 실제 음악 재생 위치 및 대역별 리듬에 반응하는 동적 스펙트럼으로 고도화',
  '• V1.0.34: 재생바 영역을 실제 음역 Hz 대역별 높이를 반영한 주파수 스펙트럼 이퀄라이저 비주얼라이저로 교체 (재생바가 진행됨에 따라 활성 주파수 영역이 시작점부터 확장)',
  '• V1.0.33: 재생 리스트 카드 세로 폭 컴팩트(절반) 축소, 재생바 상단 영역에 재생 진행 위치를 따라 이동하며 상하로 움직이는 이퀄라이저 비주얼라이저 추가',
  '• V1.0.32: 아티스트/앨범 태그가 없는 곡의 경우 빈 서브타이틀(subtitle) 공간을 제거하여 곡 제목이 카드 세로 정중앙에 정확히 오도록 개선',
  '• V1.0.31: 설정 메뉴 컬러 테마 변경 값 영구 저장(Persistent Theme Color), 재생 리스트 제목 세로 중앙 정렬(Center 래핑) 보완, 재생바 이퀄라이저 웨이브 효과를 바 위(상단)에 입체적으로 표시되도록 개선',
  '• V1.0.30: 재생 리스트 카드 세로 중앙 정렬 완벽 구현, 재생바 이퀄라이저 웨이브 애니메이션 컨트롤러 적용, 가사 창 활성 줄 중앙 정렬(EnsureVisible + Fallback) 보완',
  '• V1.0.29: 설정 메뉴 컬러 테마 변경 기능 추가, 재생 리스트 카드 제목 세로 정렬(중앙) 개선, 재생바 재생된 영역 위 애니메이티드 이퀄라이저 웨이브 효과 추가',
  '• V1.0.28: 1곡 반복 모드 아이콘에 숫자 1을 네모 상자 안에 표시하도록 개선 및 곡별 싱크 미세조정 값 영구 저장(Persistent Track-Specific Sync Offset) 기능 추가',
  '• V1.0.27: 가사 싱크 누적 밀림(Drift) 현상을 자동으로 교정하기 위한 오디오 길이 비례 선형 타임스탬프 스케일링(Time-Scale Drift Correction) 알고리즘 적용',
  '• V1.0.26: 가사 뷰 스크롤 시 멀티라인 가사 높이 오차를 해결하기 위해 Scrollable.ensureVisible(alignment: 0.5) 방식을 적용하여 활성 가사가 항상 중앙에 정확히 오도록 개선',
  '• V1.0.25: 재생 리스트 곡 항목 우클릭 시 팝업 메뉴를 통해 리스트에서 곡을 간편하게 삭제하는 기능 추가 및 TrackRepository.deleteTrack 구현',
  '• V1.0.24: Whisper.cpp DTW 프리셋 인자 오류 수정 (모델 파일 경로 대신 base/small 등 올바른 프리셋 전달) 및 MP3 태그(ID3 lyrics) 임베딩 방식 확인',
  '• V1.0.23: Whisper.cpp -ml 35 및 -sow 옵션 적용으로 가사 줄바꿈 단축, 싱크 미세조정 버튼 UI 개선 및 가사 뷰 활성 줄 중앙 자동 정렬(센터링) 적용',
  '• V1.0.22: Whisper.cpp DTW(Dynamic Time Warping) 토큰/단어 단위 정밀 타임스탬프 알고리즘 적용 및 가사 뷰 싱크 수동/자동 미세조정(±0.5초) 기능 추가',
  '• V1.0.21: AI 가사 추출 시 오디오 타임스탬프 기반 실시간 퍼센트(%) 프로그레스 계산 적용으로 정확한 진행률 표시 개선',
  '• V1.0.20: 가사 추출 결과 파일을 별도 .lrc가 아닌 MP3 파일 자체에 ID3 태그(USLT lyrics)로 직접 삽입하도록 변경, 동일 곡 중복 추출 방지 및 미존재 .lrc 파일 에러 필터링',
  '• V1.0.19: AI 가사 추출 시 stderr 진행률 파싱 추가 및 Process.start 인자 직접 전달로 파일 경로 오류(Can not open external file) 해결',
  '• V1.0.18: AI 가사 추출 진행률(%) 실시간 표시, 순차 큐(Queue) 처리로 다중 추출 방지 및 nice/쓰레드 제한을 통한 프로그램 속도 저하(렉) 개선',
  '• V1.0.17: 재생 리스트 음악 길이 시간 표시 및 재생 시 미보유 가사 자동 AI(Whisper.cpp) 추출 후 우측 마스코트 창 가사 자동 표시 기능 추가',
  '• V1.0.16: AI 음성 추출 기능을 폴더 스캔과 설정 메뉴 사이 전용 버튼으로 분리 및 설정 화면 간소화(빌드 히스토리만 유지)',
  '• V1.0.15: AI 음성 추출 버튼 추가 (설정 메뉴 between 폴더 스캔 및 설정), Whisper.cpp STT 기능은 별도 메뉴로 이동',
  '• V1.0.14: 긴 가사 줄바꿈(멀티라인 래핑) 지원 및 생략 방지 개선',
  '• V1.0.13: Whisper.cpp 세그먼트 타이밍 정밀 파싱 적용, 타임스탬프 완벽 제거 및 가사 편집/수정 지원',
  '• V1.0.12: 설정 화면 및 음악 재생(마스코트) 화면 전역에서 실시간 STT 추출 현황 표시 기능 추가',
  '• V1.0.11: 화면을 벗어나도 멈추지 않는 백그라운드 STT 가사 추출 기능 추가',
  '• V1.0.10: 타임스탬프 완벽 제거 및 5줄 카라오케 중앙 하이라이트 스크롤 고정 버그 수정',
  '• V1.0.9: 다른 기기 이동 시에도 호환되는 동명 .lrc 파일 자동 생성(영구 휴대) 기능 추가',
  '• V1.0.8: 타임스탬프 제거된 5줄 슬라이드 카라오케 가사 뷰, 가사 영구 저장 버그 수정',
  '• V1.0.7: 가사 영구 저장(JSON 캐시), 이전 음악 폴더 자동 로드, 빌드 히스토리 메뉴 추가',
  '• V1.0.6: 가사 뷰 타임스탬프 제거 및 실시간 하이라이트, Whisper 모델 파일 변경(찾아보기) 추가',
  '• V1.0.5: Whisper.cpp AI STT 가사 추출 기능 및 마스코트 가사 보기 연동',
  '• V1.0.4: 미니 플레이어 모드 및 창 항상 위에 / 크기 조절 기능 추가',
  '• V1.0.3: Whisper.cpp 연동 및 UI 다듬기',
  '• V1.0.2: 갭리스 재생 및 미디어 키/트레이 지원',
  '• V1.0.1: 프로젝트 초기 골격 및 Rive 마스코트 댄스 연동',
]);
