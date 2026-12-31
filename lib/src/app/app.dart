import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ui/screens/home_screen.dart';
import '../ui/theme/app_theme.dart';

class CuteMp3App extends ConsumerWidget {
  const CuteMp3App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final seedColor = ref.watch(themeSeedColorProvider);
    return MaterialApp(
      title: 'cutemp3',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(seedColor),
      darkTheme: AppTheme.dark(seedColor),
      themeMode: themeMode,
      home: const HomeScreen(),
    );
  }
}
