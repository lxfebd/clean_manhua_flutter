import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingmanxia/ui/reader_vertical_layout.dart';

/// P2-05：1000 页随机高度，新算法必须与旧扫描结果一致。
void main() {
  test('1000 页随机高度：定位与跳页结果和旧算法一致', () {
    final rnd = Random(20261129);
    final heights = <int, double?>{};
    for (var i = 0; i < 1000; i++) {
      // 少量页尚未回填高度，覆盖「未知高度按 0 参与定位、跳页回退 640」。
      heights[i] = rnd.nextInt(20) == 0 ? null : 200.0 + rnd.nextInt(1800);
    }

    final layout = ReaderVerticalLayout();
    final order = List<int>.generate(1000, (i) => i)..shuffle(rnd);
    final observed = <int, double>{};

    for (final i in order) {
      final h = heights[i];
      if (h == null) continue;
      layout.observe(i, h);
      observed[i] = h;
    }

    // 旧实现：每次滚动从第 0 页累加。
    int? oldPageAt(double off, double visH) {
      var acc = 0.0;
      for (var k = 0; k < observed.length; k++) {
        final h = observed[k] ?? 0.0;
        acc += h;
        if (off < acc && off + visH * 0.5 > acc - h) return k;
      }
      return null;
    }

    // 旧实现：只缓存连续已知高度的偏移。
    final oldOffsets = <int, double>{};
    var sum = 0.0;
    for (var k = 0; k < observed.length; k++) {
      final h = observed[k];
      if (h == null) break;
      oldOffsets[k] = sum;
      sum += h;
    }

    for (var i = 0; i < 1000; i++) {
      expect(layout.knownOffsetOrNull(i), oldOffsets[i],
          reason: '第 $i 页跳页偏移与旧算法不一致');
      expect(layout.offsetForIndex(i), oldOffsets[i] ?? i * 640.0);
    }
    for (var i = 0; i < 500; i++) {
      final off = rnd.nextDouble() * 800000;
      final visH = 600.0 + rnd.nextInt(500);
      expect(layout.pageAt(off, visH), oldPageAt(off, visH),
          reason: 'off=$off visH=$visH 定位不一致');
    }
  });

  test('中间页高度变化只增量大改前缀，结果仍与旧算法一致', () {
    final layout = ReaderVerticalLayout();
    for (var i = 0; i < 100; i++) {
      layout.observe(i, 400.0 + i);
    }
    layout.observe(50, 999.0);
    // 0..49 的原始高度之和 + 修改后的第 50 页高度。
    final expected = List<double>.generate(50, (i) => 400.0 + i)
            .reduce((a, b) => a + b) +
        999.0;
    expect(layout.offsetForIndex(51), closeTo(expected, 1e-9));
    expect(layout.pageAt(layout.offsetForIndex(99), 800), 99);
  });

  test('1000 页定位性能：p95 < 1ms', () {
    final layout = ReaderVerticalLayout();
    for (var i = 0; i < 1000; i++) {
      layout.observe(i, 300.0 + (i % 17) * 31);
    }
    final rnd = Random(7);
    final offsets = List<double>.generate(2000, (_) => rnd.nextDouble() * 400000);
    final times = <int>[];
    for (final off in offsets) {
      final sw = Stopwatch()..start();
      layout.pageAt(off, 800);
      sw.stop();
      times.add(sw.elapsedMicroseconds);
    }
    times.sort();
    final p95 = times[(times.length * 0.95).floor()];
    expect(p95, lessThan(1000),
        reason: '1000 页二分定位 p95=${p95}us，应低于 1ms');
  });
}
