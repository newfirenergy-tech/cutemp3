content = """name: cutemp3
description: A cute local MP3 player with a music-reactive mascot.
publish_to: "none"
version: 1.0.1+1

environment:
  sdk: ">=3.3.0 <4.0.0"

dependencies:
  flutter:
    sdk: flutter
  flutter_riverpod: ^2.5.1
  path_provider: ^2.1.4
  path: ^1.9.0
  file_picker: ^8.1.2
  media_kit: ^1.1.10
  media_kit_libs_linux: ^1.1.3
  media_kit_libs_windows_audio: ^1.0.9
  media_kit_libs_macos_audio: ^1.1.4
  audio_service: ^0.18.15
  rive: ^0.13.13
  collection: ^1.18.0
  crypto: ^3.0.5
  uuid: ^4.5.1
  window_manager: ^0.4.2
  meta: ^1.15.0

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^4.0.0

icon: assets/cutemp3_icon.png

flutter:
  uses-material-design: true
  assets:
    - assets/cutemp3_icon_chick.png
"""

with open('/mnt/hdd1tb/myapp/cutemp3/pubspec.yaml', 'w') as f:
    f.write(content)
print('Done: pubspec.yaml restored')