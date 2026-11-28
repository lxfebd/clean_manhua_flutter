import '../models/comic_item.dart';
import '../models/novel_models.dart';

export '../models/novel_models.dart';
import '../net/novel_shelf_store.dart';
import 'source_base.dart';

/// 小说数据源统一接口（多源聚合核心契约）。
///
/// 与 [ComicSource] 对齐：条目复用 [ComicItem]，详情/章节模型定义在同文件内。
/// 唯一的语义差异是漫画按「图片页」阅读，小说按「文本段落」阅读，
/// 因此 [chapterContent] 返回 [NovelContent]（段落列表 + 上下章导航）而非图片 URL。
abstract class NovelSource extends AppSource {
  /// 分类列表。
  Future<List<Category>> categories();

  /// 按分类分页列表。
  Future<List<ComicItem>> listByCategory(String categoryId, int page);

  /// 排行榜。
  Future<List<ComicItem>> rank(int page);

  /// 搜索。
  Future<List<ComicItem>> search(String keyword, int page);

  /// 详情：返回章节列表。
  Future<NovelDetail> detail(String novelId);

  /// 章节正文：返回段落列表与上下章导航。
  Future<NovelContent> chapterContent(String chapterId);

  // 书架统一走本地存储，按 sourceId 分组。
  Future<void> toggleBookshelf(NovelDetail detail) async {
    if (NovelShelfStore.contains(id, detail.id)) {
      NovelShelfStore.remove(id, detail.id);
    } else {
      NovelShelfStore.add(id, detail);
    }
  }

  Future<List<NovelDetail>> bookshelf() async => NovelShelfStore.listBySource(id);

  Future<bool> isInBookshelf(String novelId) async =>
      NovelShelfStore.contains(id, novelId);
}

/// 小说章节（id 由具体源定义，通常是章节序号或 slug）。
