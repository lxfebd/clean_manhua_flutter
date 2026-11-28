import 'comic_item.dart';

/// 小说详情 / 章节 / 正文模型（P2-07）。原 `sources/novel_source.dart` re-export。
class NovelChapter {
  final String id;
  final String title;
  final int index;
  NovelChapter(this.id, this.title, {this.index = 0});
}

/// 小说详情：封面/元信息 + 章节目录。
class NovelDetail {
  ComicItem comic;
  List<NovelChapter> chapters;
  String? description;
  String? author;
  String? area;
  String? type;
  String? status;
  /// 所属源 id。书架统一视图由 NovelShelfStore 填充（存储里每本自带 sourceId），
  /// UI 直接用它定位源，不要从 id 拆复合 key——listAll 返回的是解包后的纯 id。
  String? sourceId;
  NovelDetail(
    this.comic,
    this.chapters, {
    this.description,
    this.author,
    this.area,
    this.type,
    this.status,
    this.sourceId,
  });

  String get id => comic.id;
  String get name => comic.name;
  String? get pic => comic.pic.isEmpty ? null : comic.pic;
}

/// 章节正文：段落列表 + 上下章导航，供阅读器渲染。
class NovelContent {
  final String chapterId;
  final String title;
  final List<String> paragraphs;
  final String? prevChapterId;
  final String? nextChapterId;
  NovelContent(
    this.chapterId,
    this.title,
    this.paragraphs, {
    this.prevChapterId,
    this.nextChapterId,
  });
}
