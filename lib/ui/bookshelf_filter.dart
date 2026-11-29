import '../models/comic_detail.dart';
import '../models/library_models.dart';
import '../net/bookshelf_store.dart';

/// 收藏 Tab 的过滤/排序管线（P2-06）。
///
/// 抽成顶层纯函数后，1000 条数据的过滤性能可以直接单测，页面 State 不再
/// 把「怎么算可见列表」和「怎么重建页面」揉在一起。
/// 注意：folder/tag 元数据仍由 BookshelfStore 提供，函数本身不发起 IO。
List<ComicDetail> filterShelfItems({
  required List<ComicDetail> items,
  required List<HistoryEntry> recent,
  String query = '',
  String? folderFilter,
  String? tagFilter,
  String? statusFilter,
  int sortMode = 0,
}) {
  final q = query.trim().toLowerCase();
  final out = items.where((d) {
    final sid = d.sourceId ?? BookshelfStore.sourceIdOf(d.id) ?? '';
    if (folderFilter != null && folderFilter != BookshelfStore.allFolderId) {
      if (BookshelfStore.folderIdOf(sid, d.id) != folderFilter) return false;
    }
    if (tagFilter != null &&
        !BookshelfStore.tagsOf(sid, d.id).contains(tagFilter)) {
      return false;
    }
    if (statusFilter != null && (d.status ?? '') != statusFilter) {
      return false;
    }
    if (q.isNotEmpty) {
      final name = d.name.toLowerCase();
      final author = (d.author ?? '').toLowerCase();
      if (!name.contains(q) && !author.contains(q)) return false;
    }
    return true;
  }).toList();

  switch (sortMode) {
    case 1:
      out.sort((a, b) =>
          BookshelfStore.addedAtOf(b).compareTo(BookshelfStore.addedAtOf(a)));
    case 2:
      out.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    default:
      out.sort((a, b) => BookshelfStore.updateTimeOf(b, recent)
          .compareTo(BookshelfStore.updateTimeOf(a, recent)));
  }
  return out;
}
