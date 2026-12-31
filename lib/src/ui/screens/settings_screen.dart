import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/now_playing_bar.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _launchUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Widget _boxedSection(BuildContext context, {required String title, required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _linkTile(BuildContext context, {required IconData icon, required String title, required String subtitle, required String url}) {
    return ListTile(
      leading: Icon(icon, color: Colors.blue),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      trailing: const Icon(Icons.open_in_new, size: 16),
      contentPadding: EdgeInsets.zero,
      onTap: () => _launchUrl(url),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buildHistory = ref.watch(buildHistoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('설정'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 프로그램 소개 (처음 하는 분들을 위한 안내)
              _boxedSection(
                context,
                title: '프로그램 소개 (처음 하는 분들께)',
                children: [
                  const Text(
                    'cutemp3는 귀여운 로컬 MP3 플레이어입니다.\n'
                    '음악 폴더를 추가하면 곡이 자동으로 인덱싱되고, 재생 목록에서 골라 들을 수 있습니다.\n\n'
                    '• 폴더 추가: 오른쪽 위의 폴더 버튼으로 음악 폴더를 선택하세요.\n'
                    '• 곡 재생: 목록에서 곡을 클릭하면 재생됩니다.\n'
                    '• 다중 삭제: Ctrl(맥은 Cmd) 키를 누른 채 여러 곡을 클릭해 선택한 뒤, 우클릭 메뉴에서 한 번에 삭제할 수 있습니다.\n'
                    '• 가사 추출: STT(음성 추출) 버튼으로 AI 가사 추출을 사용할 수 있습니다.',
                    style: TextStyle(fontSize: 13, height: 1.6),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              // Color Theme Picker
              const Text('컬러 테마 (Color Theme)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _colorOption(context, ref, '핑크 🌸', const Color(0xFFFF8FB1)),
                  _colorOption(context, ref, '퍼플 💜', const Color(0xFF9C27B0)),
                  _colorOption(context, ref, '블루 💙', const Color(0xFF2196F3)),
                  _colorOption(context, ref, '민트 💚', const Color(0xFF4CAF50)),
                  _colorOption(context, ref, '오렌지 🧡', const Color(0xFFFF9800)),
                  _colorOption(context, ref, '옐로우 💛', const Color(0xFFFFEB3B)),
                ],
              ),
              const SizedBox(height: 24),
              // Equalizer Reaction Speed
              _boxedSection(
                context,
                title: '재생바 이퀄라이저 반응 속도',
                children: [
                  Builder(
                    builder: (context) {
                      final eqSpeed = ref.watch(equalizerSpeedProvider);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('느리게 (0.3x)  ↔  빠르게 (3.0x)', style: TextStyle(fontSize: 13)),
                              Text(
                                '${eqSpeed.toStringAsFixed(1)}x',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: eqSpeed.clamp(0.3, 3.0),
                            min: 0.3,
                            max: 3.0,
                            divisions: 27,
                            label: '${eqSpeed.toStringAsFixed(1)}x',
                            onChanged: (val) {
                              final rounded = double.parse(val.toStringAsFixed(1));
                              ref.read(equalizerSpeedProvider.notifier).state = rounded;
                              ref.read(trackRepositoryProvider).saveAppState('eq_speed', rounded.toString());
                            },
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final preset in [
                                (0.5, '차분하게 0.5x'),
                                (1.0, '기본 1.0x'),
                                (1.5, '경쾌하게 1.5x'),
                                (2.0, '빠르게 2.0x'),
                                (3.0, '최대 3.0x'),
                              ])
                                ChoiceChip(
                                  label: Text(preset.$2, style: const TextStyle(fontSize: 12)),
                                  selected: (eqSpeed - preset.$1).abs() < 0.05,
                                  onSelected: (_) {
                                    ref.read(equalizerSpeedProvider.notifier).state = preset.$1;
                                    ref.read(trackRepositoryProvider).saveAppState('eq_speed', preset.$1.toString());
                                  },
                                ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 24),
              // 음성 가사 추출 AI (Whisper.cpp) 섹션
              _boxedSection(
                context,
                title: '음성 가사 추출 AI (Whisper.cpp)',
                children: [
                  _linkTile(
                    context,
                    icon: Icons.download,
                    title: 'Whisper.cpp 다운로드',
                    subtitle: '음성 인식 엔진 소스 및 실행 파일',
                    url: 'https://github.com/ggerganov/whisper.cpp',
                  ),
                  _linkTile(
                    context,
                    icon: Icons.file_download,
                    title: 'ggml-base.bin 모델 다운로드',
                    subtitle: '기본 영어/다국어 가사 추출 모델 파일',
                    url: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin',
                  ),
                  const SizedBox(height: 12),
                  const Text('사용 방법', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 6),
                  const Text(
                    '1. 위 링크에서 Whisper.cpp를 다운로드해 설치합니다.\n'
                    '2. ggml.base.bin 모델 파일을 다운로드해 적절한 폴더에 저장합니다.\n'
                    '3. STT(음성 추출) 화면에서 모델 경로를 지정합니다.\n'
                    '4. 음악을 재생하면 AI가 가사를 자동으로 추출해 보여줍니다.',
                    style: TextStyle(fontSize: 13, height: 1.6),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              // Build History ExpansionTile
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Theme.of(context).dividerColor),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ExpansionTile(
                  leading: const Icon(Icons.history, color: Colors.blue),
                  title: const Text('앱 빌드 히스토리 (Build History)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  children: ListTile.divideTiles(
                    context: context,
                    tiles: buildHistory.map((item) => ListTile(
                      dense: true,
                      title: Text(item),
                    )).toList(),
                  ).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _colorOption(BuildContext context, WidgetRef ref, String label, Color color) {
    final currentSeed = ref.watch(themeSeedColorProvider);
    final isSelected = currentSeed.value == color.value;
    return InkWell(
      onTap: () {
        ref.read(themeSeedColorProvider.notifier).state = color;
        ref.read(trackRepositoryProvider).saveAppState('theme_seed_color', color.value.toString());
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isSelected ? 0.3 : 0.1),
          border: Border.all(color: isSelected ? color : Theme.of(context).dividerColor, width: isSelected ? 2 : 1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      ),
    );
  }
}
