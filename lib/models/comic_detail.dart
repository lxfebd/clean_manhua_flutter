import 'comic_item.dart';
import 'library_models.dart';

/// 漫画详情与章节模型（P2-07）。原 `sources/comic_source.dart` re-export。
class Chapter {
  final String id;
  final String title;
  Chapter(this.id, this.title);
}

class ComicDetail {
  ComicItem comic;
  List<Chapter> chapters;
  String? description;
  String? author;
  String? area;
  String? type;
  String? status;
  /// 所属源 id。书架统一视图由 BookshelfStore 填充（存储里每本书自带 sourceId），
  /// UI 直接用它定位源，不要用 comicId 全局反查——跨源同名 id 会取错源。
  String? sourceId;
  /// 标签/分类（如 恋爱 / 搞笑 / 冒险），详情页标签云展示用。
  List<String> tags;
  /// 年份（如「2024」），详情页信息块展示用。
  String? year;
  /// 源站更新时间（原样字符串，如「2024-05-01」），详情页信息块展示用。
  String? updatedAt;
  /// 人气/点击数（源站原样字符串），详情页信息块展示用。
  String? hits;
  ComicDetail(
    this.comic,
    this.chapters, {
    this.description,
    this.author,
    this.area,
    this.type,
    this.status,
    this.sourceId,
    this.tags = const [],
    this.year,
    this.updatedAt,
    this.hits,
  });

  String get id => comic.id;
  String get name => comic.name;
  String? get pic => comic.pic.isEmpty ? null : comic.pic;

  /// 本作品对应的收藏/历史条目（详情页历史查找/记录用统一构造）。
  /// 作者来自详情页抓取结果（[author]），优于条目自身可能为空的值。
  Bookmark bookmarkFor(String sourceId) =>
      Bookmark.fromComic(sourceId, comic).copyWith(author: author);
}
