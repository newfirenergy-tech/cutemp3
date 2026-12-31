import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cutemp3/src/app/app.dart';
import 'package:cutemp3/src/app/providers.dart';
import 'package:cutemp3/src/domain/player/track.dart';
import 'package:cutemp3/src/platform/audio_player_adapter.dart';

class _FakeAudio implements AudioPlayerAdapter {
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Stream<bool> get playingStream => const Stream.empty();
  @override
  Stream<void> get completedStream => const Stream.empty();
  @override
  Stream<String> get errorStream => const Stream.empty();
  @override
  Future<void> dispose() async {}
  @override
  Future<void> open(Track track, {bool play = true}) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setVolume(double volume) async {}
}

void main() {
  testWidgets('app boots to home screen', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [audioAdapterProvider.overrideWithValue(_FakeAudio())],
      child: const CuteMp3App(),
    ));
    await tester.pump();
    expect(find.text('cutemp3'), findsOneWidget);
  });
}
