import '../models/comic_item.dart';
import 'search_providers.dart';

/// 聚合视图中的一个来源候选。
class WorkCandidate {
  final SourceResult result;
  final ComicItem item;
  const WorkCandidate(this.result, this.item);
}

/// 同一作品的一组来源。
class WorkGroup {
  final String title;
  final String author;
  final List<WorkCandidate> candidates;
  const WorkGroup(this.title, this.author, this.candidates);
}

/// 规范化用于匹配的标题/作者。
///
/// 只做保守归一：去空白、忽略大小写。
/// 中文站点常在标题任意位置插入空格（「作品 名」/「作品名」），这些差异
/// 不代表不同作品；但不删副标题、不猜译名，避免过度归一。
String normalizeWorkText(String? value) =>
    (value ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');

/// 把多源搜索结果按作品聚类（P2-22）。
///
/// 高置信规则：规范化标题 + 作者 + 媒介类型都一致才合并。
/// 缺标题或缺作者的条目保持独立，**绝不因为「同名」就合并**。
/// 这里只聚合展示，不合并章节、收藏状态或阅读进度。
List<WorkGroup> aggregateSearchResults(List<SourceResult> results) {
  final groups = <String, List<WorkCandidate>>{};
  final singles = <WorkGroup>[];
  for (final result in results) {
    final media = result.isVideo
        ? 'video'
        : result.isNovel
            ? 'novel'
            : 'comic';
    for (final item in result.items) {
      final title = normalizeWorkText(item.name);
      final author = normalizeWorkText(item.author);
      final candidate = WorkCandidate(result, item);
      if (title.isEmpty || author.isEmpty) {
        singles.add(WorkGroup(item.name, item.author ?? '', [candidate]));
        continue;
      }
      final key = '$media|$title|$author';
      groups.putIfAbsent(key, () => []).add(candidate);
    }
  }
  return [
    for (final entry in groups.entries)
      WorkGroup(
        entry.value.first.item.name,
        entry.value.first.item.author ?? '',
        entry.value,
      ),
    ...singles,
  ];
}
