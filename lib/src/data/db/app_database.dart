// 1단계 부트스트랩: Drift(SQLite) 연동은 2차로 연결할 예정이며,
// pubspec에 drift / build_runner 의존성을 추가한 후
// `dart run build_runner build`로 코드를 생성할 계획이다.
// 현재는 앱이 Flutter 환경 없이도 구조를 검증할 수 있도록
// 인메모리 저장소(TrackRepository)를 기본으로 사용한다.

class AppDatabase {
  Future<void> close() async {}
}
