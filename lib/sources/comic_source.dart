import '../models/comic_item.dart';
import '../models/comic_detail.dart';

export '../models/comic_detail.dart';
import '../net/bookshelf_store.dart';
import 'source_base.dart';

/// 漫画数据源统一接口（多源聚合核心契约）。
abstract class ComicSource extends AppSource {
  /// 分类列表。
  Future<List<Category>> categories();

  /// 按分类分页列表。
  Future<List<ComicItem>> listByCategory(String categoryId, int page);

  /// 排行榜。
  Future<List<ComicItem>> rank(int page);

  /// 搜索。
  Future<List<ComicItem>> search(String keyword, int page);

  /// 详情：返回章节列表。
  Future<ComicDetail> detail(String comicId);

  /// 章节图片 URL 列表。
  Future<List<String>> chapterPics(String chapterId);

  // 书架统一走本地存储，按 sourceId 分组。
  Future<void> toggleBookshelf(ComicDetail detail) async {
    if (BookshelfStore.contains(id, detail.id)) {
      BookshelfStore.remove(id, detail.id);
    } else {
      BookshelfStore.add(id, detail);
    }
  }

  Future<List<ComicDetail>> bookshelf() async => BookshelfStore.listBySource(id);

  Future<bool> isInBookshelf(String comicId) async =>
      BookshelfStore.contains(id, comicId);
}

