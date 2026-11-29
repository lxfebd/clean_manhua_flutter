import 'dart:async';

import 'package:flutter/foundation.dart';

import '../net/local_store.dart';
import '../models/comic_item.dart';
import '../sources/source_manager.dart';
import 'recommendation_feedback_store.dart';

/// 推荐条目：作品 + 命中理由 + 媒介类型。
class RecommendItem {
  final String sourceId;
  final ComicItem item;
  final String reason;
  final double score;

  /// comic / video / novel。默认 comic，兼容旧调用方。
  final String media;
  const RecommendItem(
    this.sourceId,
    this.item,
    this.reason,
    this.score, {
    this.media = 'comic',
  });
}

/// 推荐媒介过滤（P2-23）。
enum RecommendationMedia { all, comic, video, novel }

class _SearchTarget {
  final String id;
  final String name;
  final String media;
  final Future<List<ComicItem>> Function(String keyword) search;
  final Future<List<ComicItem>> Function()? ranking;
  const _SearchTarget(this.id, this.name, this.media, this.search, this.ranking);
}

/// 本地智能推荐：纯规则、全本地计算、不上传任何数据。
///
/// P2-23：支持媒介过滤与可撤销负反馈。关闭推荐后，入口直接返回，
/// **不会发起任何推荐搜索**；行为数据仍只在本机。
class LocalRecommender {
  LocalRecommender._();

  static const int _maxAuthors = 3;
  static const int _maxResults = 12;

  @visibleForTesting
  static Map<String, int> authorCounts(List<HistoryEntry> history) {
    final counts = <String, int>{};
    final seen = <String>{};
    for (final h in history) {
      final author = h.book.author.trim();
      if (author.isEmpty) continue;
      if (!seen.add(h.book.key)) continue;
      counts[author] = (counts[author] ?? 0) + 1;
    }
    return counts;
  }

  static Future<List<_SearchTarget>> _targets(RecommendationMedia media) async {
    final out = <_SearchTarget>[];
    if (media == RecommendationMedia.all || media == RecommendationMedia.comic) {
      for (final s in await SourceManager.enabledSources()) {
        out.add(_SearchTarget(
            s.id, s.name, 'comic', (q) => s.search(q, 1), () => s.rank(1)));
      }
    }
    if (media == RecommendationMedia.all || media == RecommendationMedia.novel) {
      for (final s in await SourceManager.enabledNovelSources()) {
        out.add(_SearchTarget(
            s.id, s.name, 'novel', (q) => s.search(q, 1), () => s.rank(1)));
      }
    }
    if (media == RecommendationMedia.all || media == RecommendationMedia.video) {
      for (final s in await SourceManager.enabledVideoSources()) {
        out.add(_SearchTarget(s.id, s.name, 'video', (q) => s.search(q, 1),
            () => s.listByCategory('', 1)));
      }
    }
    return out;
  }

  static Future<List<RecommendItem>> recommend({
    List<HistoryEntry>? history,
    int max = _maxResults,
    RecommendationMedia media = RecommendationMedia.all,
  }) async {
    // 开关必须在读取源列表/发起搜索之前判断：关闭后不能后台偷偷搜。
    if (!await RecommendationFeedbackStore.isEnabled()) return const [];
    final blockedAuthors = await RecommendationFeedbackStore.blockedAuthors();
    final blockedWorks = await RecommendationFeedbackStore.blockedWorks();

    final h = history ?? await LocalStore.history();
    final counts = authorCounts(h)..removeWhere((a, _) => blockedAuthors.contains(a));
    if (counts.isEmpty) return const [];

    final topAuthors = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final authorList = topAuthors.take(_maxAuthors).map((e) => e.key).toList();

    final sources = await _targets(media);
    final seenKeys = h.map((e) => e.book.key).toSet();

    final found = <String, RecommendItem>{};
    for (final author in authorList) {
      for (final src in sources) {
        try {
          final items =
              await src.search(author).timeout(const Duration(seconds: 8));
          for (final it in items) {
            final key = '${src.id}/${it.id}';
            if (seenKeys.contains(key) || blockedWorks.contains(key)) continue;
            if (blockedAuthors.contains((it.author ?? '').trim())) continue;
            if (found.containsKey(key)) continue;
            final authorHit = (it.author ?? '').trim() == author ? 1.0 : 0.5;
            final score = counts[author]! * 10 + authorHit;
            found[key] = RecommendItem(
              src.id,
              it,
              '因为你看过 $author 的作品',
              score,
              media: src.media,
            );
          }
        } catch (_) {
          // 单源失败跳过（源超时/反爬），不阻塞推荐。
        }
      }
    }

    final out = found.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return out.take(max).toList();
  }

  /// 冷启动兜底：从历史里没有作者信息时，从启用源拉取榜单/分类 TopN。
  static Future<List<RecommendItem>> fallbackRanking({
    int max = 8,
    RecommendationMedia media = RecommendationMedia.all,
  }) async {
    if (!await RecommendationFeedbackStore.isEnabled()) return const [];
    final blockedWorks = await RecommendationFeedbackStore.blockedWorks();
    final blockedAuthors = await RecommendationFeedbackStore.blockedAuthors();
    final sources = await _targets(media);
    final out = <RecommendItem>[];
    for (final src in sources) {
      final ranking = src.ranking;
      if (ranking == null) continue;
      try {
        final items = await ranking().timeout(const Duration(seconds: 8));
        if (items.isEmpty) continue;
        final picked = items.where((it) {
          final key = '${src.id}/${it.id}';
          return !blockedWorks.contains(key) &&
              !blockedAuthors.contains((it.author ?? '').trim());
        }).take(max).map((it) => RecommendItem(
            src.id, it, '来自 ${src.name} 热门内容', 0.0, media: src.media));
        out.addAll(picked);
      } catch (_) {}
      if (out.length >= max) break;
    }
    final dedup = <String, RecommendItem>{};
    for (final r in out) {
      dedup['${r.sourceId}/${r.item.id}'] =
          dedup['${r.sourceId}/${r.item.id}'] ?? r;
    }
    return dedup.values.take(max).toList();
  }
}
