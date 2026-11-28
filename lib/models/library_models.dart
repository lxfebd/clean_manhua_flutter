/// 书架 / 历史 / 下载等领域的纯模型（P2-07）。
///
/// 这些类型只做字段与序列化，不依赖 ui/net/sources。
/// JSON key 与旧 `local_store.dart` 完全一致；旧路径通过 re-export 兼容。
library;

import 'comic_item.dart';
/// 收藏/历史记录条目。
class Bookmark {
  final String sourceId;
  final String comicId;
  final String name;
  final String pic;
  final String author;

  const Bookmark({
    required this.sourceId,
    required this.comicId,
    required this.name,
    required this.pic,
    this.author = '',
  });

  Map<String, dynamic> toMap() => {
        'sourceId': sourceId,
        'comicId': comicId,
        'name': name,
        'pic': pic,
        'author': author,
      };

  factory Bookmark.fromMap(Map<String, dynamic> m) => Bookmark(
        sourceId: (m['sourceId'] as String?) ?? '',
        comicId: (m['comicId'] as String?) ?? '',
        name: (m['name'] as String?) ?? '',
        pic: (m['pic'] as String?) ?? '',
        author: (m['author'] as String?) ?? '',
      );

  /// 作品唯一 key（`sourceId/comicId`）。全项目统一 `/` 分隔（P2-15），
  /// 与下载任务 key（`DownloadManager.taskKeyOf`）同构，不再有 `::`/`/` 互转。
  String get key => '$sourceId/$comicId';

  /// 从源条目构造（统一「ComicItem → Bookmark」的字段映射，避免各调用点
  /// 手拼 sourceId/comicId/name/pic/author）。作者来自条目自身；
  /// ComicDetail 的 author（来自详情页）由调用点 `copyWith(author:)` 补齐。
  factory Bookmark.fromComic(
    String sourceId,
    ComicItem item, {
    String? name,
    String? pic,
  }) =>
      Bookmark(
        sourceId: sourceId,
        comicId: item.id,
        name: name ?? item.name,
        pic: pic ?? item.pic,
        author: item.author ?? '',
      );

  /// 替换元信息（书名/封面/作者），保留作品身份（sourceId/comicId）——
  /// 下载重试/详情页历史查找等「保留 key、补齐展示字段」场景用。
  Bookmark copyWith({String? name, String? pic, String? author}) => Bookmark(
        sourceId: sourceId,
        comicId: comicId,
        name: name ?? this.name,
        pic: pic ?? this.pic,
        author: author ?? this.author,
      );

  ComicItem toComic() => ComicItem(comicId, name, pic)..author = author;
}

/// 历史记录：记录看过的漫画 + 上次读到哪一话（+ 读到第几页）。
class HistoryEntry {
  final Bookmark book;
  final String chapterId;
  final String chapterTitle;
  final int timestamp;

  /// 上次读到的页码（0 基），-1 表示未知（旧数据）。
  final int pageIndex;

  /// 该章节总页数（0 表示未知），用于书架进度条精确计算。
  final int chapterTotalPages;

  /// 纵向滚动模式下的精确滚动偏移（像素），用于续读精确定位。
  /// 仅纵向模式写入；横向模式为 0（页码已够用）。
  final double scrollOffset;

  const HistoryEntry({
    required this.book,
    required this.chapterId,
    required this.chapterTitle,
    required this.timestamp,
    this.pageIndex = -1,
    this.chapterTotalPages = 0,
    this.scrollOffset = 0,
  });

  bool get hasPage => pageIndex >= 0;

  Map<String, dynamic> toMap() => {
        ...book.toMap(),
        'chapterId': chapterId,
        'chapterTitle': chapterTitle,
        'timestamp': timestamp,
        'pageIndex': pageIndex,
        'chapterTotalPages': chapterTotalPages,
        'scrollOffset': scrollOffset,
      };

  factory HistoryEntry.fromMap(Map<String, dynamic> m) => HistoryEntry(
        book: Bookmark.fromMap(m),
        chapterId: (m['chapterId'] as String?) ?? '',
        chapterTitle: (m['chapterTitle'] as String?) ?? '',
        timestamp: (m['timestamp'] as int?) ?? 0,
        pageIndex: (m['pageIndex'] as num?)?.toInt() ?? -1,
        chapterTotalPages: (m['chapterTotalPages'] as num?)?.toInt() ?? 0,
        scrollOffset: (m['scrollOffset'] as num?)?.toDouble() ?? 0,
      );

  String get key => book.key;
}

/// 手动书签：用户主动收藏漫画的某一页（区别于自动历史记录）。
/// 同书可存多条（不同章节/页码），按时间倒序。
class ComicBookmark {
  final Bookmark book;
  final String chapterId;
  final String chapterTitle;
  final int pageIndex;
  final int timestamp;

  const ComicBookmark({
    required this.book,
    required this.chapterId,
    required this.chapterTitle,
    required this.pageIndex,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() => {
        ...book.toMap(),
        'chapterId': chapterId,
        'chapterTitle': chapterTitle,
        'pageIndex': pageIndex,
        'timestamp': timestamp,
      };

  factory ComicBookmark.fromMap(Map<String, dynamic> m) => ComicBookmark(
        book: Bookmark.fromMap(m),
        chapterId: (m['chapterId'] as String?) ?? '',
        chapterTitle: (m['chapterTitle'] as String?) ?? '',
        pageIndex: (m['pageIndex'] as num?)?.toInt() ?? 0,
        timestamp: (m['timestamp'] as num?)?.toInt() ?? 0,
      );

  /// `book.key/chapterId/pageIndex`（全项目统一 `/` 分隔，P2-15）。
  String get key => '${book.key}/$chapterId/$pageIndex';
}

/// 动画观看记录：记录看到哪部剧、哪一集、播到第几秒。
class VideoRecord {
  /// 播放源 id（VideoSource.id）。
  final String sourceId;

  /// 番剧 id，配合 [sourceId] 可重新解析播放链。
  final String videoId;

  final String title;
  final String? cover;

  /// 播放到的集/进度。
  final int season;
  final int episode;

  /// 当前线路（season）的总集数，0 表示未知。书架卡片显示「第 N / M 集」用。
  /// 只记当前线路的集数，绝不把多线路剧集相加（多线路是同一部剧的镜像渠道）。
  final int totalEpisodes;

  /// 上次播放位置（秒）。
  final int seconds;

  /// 单集总时长（秒），0 表示未知（无 duration 时进度条按播放时间衰减）。
  final int duration;
  final int timestamp;

  const VideoRecord({
    required this.sourceId,
    required this.videoId,
    required this.title,
    this.cover,
    this.season = 1,
    this.episode = 1,
    this.totalEpisodes = 0,
    this.seconds = 0,
    this.duration = 0,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() => {
        'sourceId': sourceId,
        'videoId': videoId,
        'title': title,
        'cover': cover,
        'season': season,
        'episode': episode,
        'totalEpisodes': totalEpisodes,
        'seconds': seconds,
        'duration': duration,
        'timestamp': timestamp,
      };

  factory VideoRecord.fromMap(Map<String, dynamic> m) => VideoRecord(
        sourceId: (m['sourceId'] as String?) ?? '',
        videoId: (m['videoId'] as String?) ?? '',
        title: (m['title'] as String?) ?? '',
        cover: m['cover'] as String?,
        season: (m['season'] as num?)?.toInt() ?? 1,
        episode: (m['episode'] as num?)?.toInt() ?? 1,
        totalEpisodes: (m['totalEpisodes'] as num?)?.toInt() ?? 0,
        seconds: (m['seconds'] as num?)?.toInt() ?? 0,
        duration: (m['duration'] as num?)?.toInt() ?? 0,
        timestamp: (m['timestamp'] as num?)?.toInt() ?? 0,
      );

  /// 同一剧集同一集的唯一 key，与历史 key 一致（`/` 分隔，P2-15）。
  String get key => '$sourceId/$videoId/$season-$episode';
}

/// 下载任务记录。
class DownloadRecord {
  final Bookmark book;
  final String chapterId;
  final String chapterTitle;
  final int total;
  final int done;
  final bool finished;
  final String localKey;

  /// 失败原因（写盘失败/网络中断等）。null = 无失败（进行中或成功）。
  /// 旧版本记录无此字段，读取时为 null，天然兼容；仅新失败记录写入。
  final String? error;

  const DownloadRecord({
    required this.book,
    required this.chapterId,
    required this.chapterTitle,
    required this.total,
    required this.done,
    required this.finished,
    required this.localKey,
    this.error,
  });

  Map<String, dynamic> toMap() => {
        ...book.toMap(),
        'chapterId': chapterId,
        'chapterTitle': chapterTitle,
        'total': total,
        'done': done,
        'finished': finished,
        'localKey': localKey,
        if (error != null) 'error': error,
      };

  factory DownloadRecord.fromMap(Map<String, dynamic> m) => DownloadRecord(
        book: Bookmark.fromMap(m),
        chapterId: (m['chapterId'] as String?) ?? '',
        chapterTitle: (m['chapterTitle'] as String?) ?? '',
        total: (m['total'] as int?) ?? 0,
        done: (m['done'] as int?) ?? 0,
        finished: (m['finished'] as bool?) ?? false,
        localKey: (m['localKey'] as String?) ?? '',
        error: m['error'] as String?,
      );

  /// `book.key/chapterId`（全项目统一 `/` 分隔，P2-15）。
  String get key => '${book.key}/$chapterId';
}
