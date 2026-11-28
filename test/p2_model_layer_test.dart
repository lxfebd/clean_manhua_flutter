import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingmanxia/models/comic_detail.dart';
import 'package:xingmanxia/models/comic_item.dart';
import 'package:xingmanxia/models/library_models.dart';
import 'package:xingmanxia/models/novel_models.dart';
import 'package:xingmanxia/models/video_models.dart';
// 特意同时导入旧路径：re-export 后，旧调用方不需要改 import。
import 'package:xingmanxia/net/local_store.dart' as legacy_store;
import 'package:xingmanxia/sources/comic_source.dart' as legacy_comic;
import 'package:xingmanxia/sources/novel_source.dart' as legacy_novel;
import 'package:xingmanxia/sources/video_source.dart' as legacy_video;

/// P2-07：模型搬迁不改变类型身份，也不改变 JSON key/schema。
void main() {
  test('Bookmark 序列化 golden 与旧路径类型身份一致', () {
    final map = {
      'sourceId': 'dm5',
      'comicId': 'c1',
      'name': '作品',
      'pic': 'https://x/p.jpg',
      'author': '作者',
    };
    final b = Bookmark.fromMap(map);
    expect(b.toMap(), equals(map));
    final legacyStore = legacy_store.Bookmark.fromMap(map);
    expect(legacyStore.toMap(), equals(map));
    expect(legacyStore.key, b.key);
  });

  test('History / Download / VideoRecord 序列化 golden', () {
    final h = HistoryEntry(
      book: const Bookmark(sourceId: 's', comicId: 'c', name: 'n', pic: 'p'),
      chapterId: 'ch',
      chapterTitle: '第 1 话',
      timestamp: 123,
      pageIndex: 4,
      chapterTotalPages: 20,
      scrollOffset: 88.5,
    );
    expect(HistoryEntry.fromMap(h.toMap()).toMap(), equals(h.toMap()));

    final d = DownloadRecord(
      book: h.book,
      chapterId: 'ch',
      chapterTitle: '第 1 话',
      total: 20,
      done: 3,
      finished: false,
      localKey: 's/c/ch',
      error: '网络中断',
    );
    expect(DownloadRecord.fromMap(d.toMap()).toMap(), equals(d.toMap()));

    final v = VideoRecord(
      sourceId: 'age',
      videoId: 'v1',
      title: '番剧',
      cover: 'p',
      season: 2,
      episode: 7,
      totalEpisodes: 12,
      seconds: 91,
      duration: 1400,
      timestamp: 456,
    );
    expect(VideoRecord.fromMap(v.toMap()).toMap(), equals(v.toMap()));
  });

  test('详情模型从旧路径仍可用，bookmarkFor 规则不变', () {
    final detail = ComicDetail(
      ComicItem('c1', '作品', 'p')..author = '条目作者',
      [Chapter('ch1', '第 1 话')],
      author: '详情作者',
    );
    expect(detail.bookmarkFor('dm5').author, '详情作者');

    final legacy = legacy_comic.ComicDetail(
      detail.comic,
      [legacy_comic.Chapter('ch1', '第 1 话')],
    );
    expect(legacy.chapters.single.title, '第 1 话');

    final vd = VideoDetail(ComicItem('v', '番', 'p'),
        [VideoEpisode(1, 1, '第 1 集', epid: 99)]);
    expect(vd.episodes.single.epid, 99);
    expect(legacy_video.VideoEpisode(1, 2, '第 2 集').episode, 2);

    final nd = NovelDetail(ComicItem('n', '书', 'p'),
        [NovelChapter('n1', '正文', index: 1)]);
    expect(nd.chapters.single.index, 1);
    expect(legacy_novel.NovelContent('n1', '正文', ['段']).paragraphs, ['段']);
  });

  test('models 不反向依赖 ui/net/sources', () {
    for (final f in Directory('lib/models').listSync().whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      expect(text.contains("import '../ui/"), isFalse, reason: f.path);
      expect(text.contains("import '../net/"), isFalse, reason: f.path);
      expect(text.contains("import '../sources/"), isFalse, reason: f.path);
    }
  });
}
