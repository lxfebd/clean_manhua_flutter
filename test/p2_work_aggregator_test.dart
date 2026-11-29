import 'package:flutter_test/flutter_test.dart';
import 'package:xingmanxia/models/comic_item.dart';
import 'package:xingmanxia/sources/comic_source.dart';
import 'package:xingmanxia/sources/video_source.dart';
import 'package:xingmanxia/ui/search_providers.dart';
import 'package:xingmanxia/ui/work_aggregator.dart';

class _Comic extends ComicSource {
  @override
  final String id;
  @override
  final String name;
  _Comic(this.id, this.name);
  @override
  Future<List<Category>> categories() async => [];
  @override
  Future<List<ComicItem>> listByCategory(String categoryId, int page) async => [];
  @override
  Future<List<ComicItem>> rank(int page) async => [];
  @override
  Future<List<ComicItem>> search(String keyword, int page) async => [];
  @override
  Future<ComicDetail> detail(String comicId) => throw UnimplementedError();
  @override
  Future<List<String>> chapterPics(String chapterId) async => [];
}

class _Video extends VideoSource {
  @override
  String get id => 'video';
  @override
  String get name => '视频源';
  @override
  Future<List<Category>> categories() async => [];
  @override
  Future<List<ComicItem>> listByCategory(String categoryId, int page) async => [];
  @override
  Future<List<ComicItem>> search(String keyword, int page) async => [];
  @override
  Future<VideoDetail> detail(String videoId) => throw UnimplementedError();
  @override
  Future<String> playUrl(String videoId, int season, int episode) async => '';
}

ComicItem item(String name, String? author) =>
    ComicItem('id', name, 'p')..author = author;

void main() {
  test('同标题同作者不同源可聚合', () {
    final groups = aggregateSearchResults([
      SourceResult(source: _Comic('a', '源 A'), items: [item('作品 名', '作者')]),
      SourceResult(source: _Comic('b', '源 B'), items: [item('作品名', ' 作者 ')]),
    ]);
    expect(groups.length, 1);
    expect(groups.single.candidates.length, 2);
    expect(groups.single.candidates.map((c) => c.result.sourceName),
        containsAll(['源 A', '源 B']));
  });

  test('同标题不同作者绝不合并', () {
    final groups = aggregateSearchResults([
      SourceResult(source: _Comic('a', '源 A'), items: [item('同名', '甲')]),
      SourceResult(source: _Comic('b', '源 B'), items: [item('同名', '乙')]),
    ]);
    expect(groups.length, 2);
    expect(groups.every((g) => g.candidates.length == 1), isTrue);
  });

  test('缺作者保持独立，不做同名猜测合并', () {
    final groups = aggregateSearchResults([
      SourceResult(source: _Comic('a', '源 A'), items: [item('同名', null)]),
      SourceResult(source: _Comic('b', '源 B'), items: [item('同名', '')]),
    ]);
    expect(groups.length, 2);
  });

  test('不同媒介不合并，章节和进度不在聚合数据里', () {
    final groups = aggregateSearchResults([
      SourceResult(source: _Comic('a', '漫画源'), items: [item('同名', '作者')]),
      SourceResult(videoSource: _Video(), items: [item('同名', '作者')]),
    ]);
    expect(groups.length, 2);
    expect(groups.first.candidates.single, isA<WorkCandidate>());
  });
}
