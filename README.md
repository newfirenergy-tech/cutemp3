# cutemp3

귀여운 로컬 MP3 플레이어 (Flutter) - 1단계 재생 기본기 부트스트랩.

## 현재 포함된 것 (1단계 골격)
- Flutter + Riverpod 앱 구조 (`lib/src/{app,domain,data,platform,ui}`)
- 로컬 폴더 스캔/인덱싱(확장자 필터, 샘플 해시 기반 `content_hash`, 한글 초성 검색 인덱스)
- 인메모리 라이브러리 저장소(Drift/SQLite 스키마는 2차로 연결 예정)
- 재생 코어: 재생/일시정지/이전·다음/탐색/볼륨/음소거/셔플/반복
- media_kit(libmpv) 기반 데스크탑 오디오 어댑터
- 기본 UI: 라이브러리 목록, 검색/좋아요 필터, 하단 Now Playing 바, 마스코트 자리표시자

## 실행
```bash
flutter pub get
flutter run -d linux   # 또는 windows / macos
```

## 다음 작업
- Drift(SQLite) 영속화 + `build_runner` 연결
- 태그/커버/가사 파싱, 커버 캐시
- 큐 편집, 재생목록, 이어듣기 복원
- 미디어 키/트레이/미니 플레이어
- 2단계: Rive 마스코트 상태머신 연동
