import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// P2-08：拆分必须只是代码归位，不能顺手造出第二套播放生命周期。
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('面板 / 手势 / 剧集组件各归其位', () {
    final main = read('lib/ui/native_player_page.dart');
    final controls = read('lib/ui/native_player_controls.dart');
    final gestures = read('lib/ui/native_player_gestures.dart');
    final episodes = read('lib/ui/native_player_episodes.dart');

    expect(main.contains("part 'native_player_controls.dart';"), isTrue);
    expect(main.contains("part 'native_player_panels.dart';"), isTrue);
    expect(read('lib/ui/native_player_panels.dart').contains('void _showEpisodePanel'), isTrue);
    expect(main.contains("part 'native_player_gestures.dart';"), isTrue);
    expect(main.contains("part 'native_player_episodes.dart';"), isTrue);

    expect(controls.contains('Widget _topBar()'), isTrue);
    expect(controls.contains('Widget _bottomBar()'), isTrue);
    expect(controls.contains('Widget _belowPanel()'), isTrue);
    expect(gestures.contains('void _onVerticalStart'), isTrue);
    expect(gestures.contains('void _onDoubleTap'), isTrue);
    expect(episodes.contains('Widget _episodeTile'), isTrue);
    expect(episodes.contains('Widget _groupHeader'), isTrue);

    expect(main.contains('Widget _topBar()'), isFalse);
    expect(main.contains('void _onVerticalStart'), isFalse);
  });

  test('新拆出的文件不持有 Player / VideoController 生命周期', () {
    for (final path in const [
      'lib/ui/native_player_controls.dart',
      'lib/ui/native_player_panels.dart',
      'lib/ui/native_player_gestures.dart',
      'lib/ui/native_player_episodes.dart',
    ]) {
      final src = read(path);
      expect(src.contains('Player('), isFalse, reason: path);
      expect(src.contains('VideoController('), isFalse, reason: path);
      expect(src.contains('.dispose()'), isFalse,
          reason: '$path 不应释放宿主播放资源');
    }
  });
}
