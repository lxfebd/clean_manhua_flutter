import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingmanxia/models/comic_detail.dart';
import 'package:xingmanxia/models/comic_item.dart';
import 'package:xingmanxia/ui/bookshelf_filter.dart';
import 'package:xingmanxia/ui/widgets/debounced_search_field.dart';

/// P2-06：过滤管线性能与搜索框局部状态。
void main() {
  List<ComicDetail> makeItems(int n) => [
        for (var i = 0; i < n; i++)
          ComicDetail(
            ComicItem('c$i', 'common-name-${i.toString().padLeft(8, '0')}', 'p')
              ..author = i == 999 ? 'special-author' : 'author-$i',
            const [],
            author: i == 999 ? 'special-author' : 'author-$i',
            status: i.isEven ? '连载中' : '已完结',
          ),
      ];

  test('1000 条数据、20 字符过滤：p95 < 50ms', () {
    final items = makeItems(1000);
    final times = <int>[];
    List<ComicDetail> result = const [];
    for (var i = 0; i < 30; i++) {
      final sw = Stopwatch()..start();
      result = filterShelfItems(
        items: items,
        recent: const [],
        query: 'common-name-00000999',
        sortMode: 2,
      );
      sw.stop();
      times.add(sw.elapsedMilliseconds);
    }
    times.sort();
    final p95 = times[(times.length * 0.95).floor()];
    expect(result.length, 1);
    expect(result.single.id, 'c999');
    expect(p95, lessThan(50), reason: '实测 p95=${p95}ms');
  });

  test('标题 / 作者 / 状态过滤语义不变', () {
    final items = makeItems(1000);
    expect(
        filterShelfItems(
            items: items,
            recent: const [],
            query: 'special-author',
            sortMode: 2).single.id,
        'c999');
    expect(
        filterShelfItems(
            items: items,
            recent: const [],
            statusFilter: '已完结',
            sortMode: 2).length,
        500);
  });

  testWidgets('搜索框局部维护清除按钮，输入防抖、清除立即回调', (tester) async {
    final values = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DebouncedSearchField(
          hintText: '搜索收藏',
          onChanged: values.add,
        ),
      ),
    ));
    expect(find.byIcon(Icons.close_rounded), findsNothing);

    await tester.enterText(find.byType(TextField), 'abcdefgh');
    await tester.pump();
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(values, isEmpty, reason: '防抖窗口内不应触发父页面过滤');

    await tester.pump(const Duration(milliseconds: 150));
    expect(values, ['abcdefgh']);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    expect(values, ['abcdefgh', ''], reason: '清除必须立即生效');
    expect(find.byIcon(Icons.close_rounded), findsNothing);
  });
}
