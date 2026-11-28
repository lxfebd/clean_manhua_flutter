/// 纵向阅读器的高度索引（P2-05）。
///
/// 旧实现每次滚动都从第 0 页累加，定位是 O(n)；每次图片高度回填又会从
/// 第 0 页重算一遍前缀，连续加载时累计接近 O(n²)。
///
/// 这里保留两份增量数据：
/// - `_prefix`：所有页的前缀和（未知高度按旧逻辑计 0），滚动定位用二分；
/// - `_contiguousKnown`：从第 0 页起连续已知高度的页数，精确跳页只使用
///   这一段，后续未知页仍回退 640px，语义与旧 `_indexOffsetCache` 一致。
class ReaderVerticalLayout {
  final Map<int, double> _heights = {};
  final List<double> _prefix = [0.0];
  int _contiguousKnown = 0;

  int get length => _heights.length;

  void clear() {
    _heights.clear();
    _prefix
      ..clear()
      ..add(0.0);
    _contiguousKnown = 0;
  }

  /// 记录一页的真实高度。
  ///
  /// 常见的顺序加载（0、1、2…）只在尾部追加，单次 O(1)；
  /// 修改已经回填过的中间页只需调整后续前缀，不再从第 0 页重算。
  void observe(int index, double height) {
    if (index < 0) return;
    final oldLength = _prefix.length - 1;
    final previous = _heights[index];
    _heights[index] = height;

    if (index >= oldLength) {
      var sum = _prefix[oldLength];
      for (var k = oldLength; k < index; k++) {
        sum += _heights[k] ?? 0.0;
        _prefix.add(sum);
      }
      _prefix.add(sum + height);
    } else {
      final delta = height - (previous ?? 0.0);
      for (var k = index + 1; k < _prefix.length; k++) {
        _prefix[k] += delta;
      }
    }

    // 只有连续已知区间的尾部发生变化才需要推进/重算；
    // 对更靠后的稀疏回填，精确跳页区间不变。
    if (index <= _contiguousKnown) {
      var k = index;
      while (k < _heights.length && _heights[k] != null) {
        k++;
      }
      _contiguousKnown = k;
    }
  }

  /// 只读连续已知区间的偏移；未知时返回 null，由调用方决定自己的回退值。
  double? knownOffsetOrNull(int index) {
    if (index < 0 || index >= _contiguousKnown) return null;
    return _prefix[index];
  }

  /// 精确跳页偏移；未知高度页保持旧的 640px 回退。
  double offsetForIndex(int index) {
    if (index < 0) return 0.0;
    return knownOffsetOrNull(index) ?? index * 640.0;
  }

  /// 当前页定位。
  ///
  /// 返回值与旧逐页扫描完全一致：找第一页满足
  /// `off < 页底 && off + visH * 0.5 > 页顶` 的页。
  /// 用二分找到「页底第一次大于 off」的候选，再执行第二个条件，
  /// 不再每次滚动都从第 0 页累加。
  int? pageAt(double off, double viewportHeight) {
    var lo = 0;
    var hi = length; // 在 [lo, hi) 中找第一个 prefix[k + 1] > off 的 k
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_prefix[mid + 1] > off) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    for (var k = lo; k < length; k++) {
      final bottom = _prefix[k + 1];
      final h = bottom - _prefix[k];
      if (off < bottom && off + viewportHeight * 0.5 > bottom - h) {
        return k;
      }
    }
    return null;
  }
}
