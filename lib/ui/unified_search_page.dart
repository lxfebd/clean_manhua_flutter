import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/comic_item.dart';
import '../net/error_logger.dart';
import '../net/local_store.dart';
import '../sources/comic_source.dart';
import '../sources/video_source.dart';
import 'search_providers.dart';
import 'detail_page.dart';
import 'episode_list_page.dart';
import 'novel_detail_page.dart';
import 'reader_page.dart';
import 'responsive.dart';
import 'style_tokens.dart';
import 'tokens.dart';
import 'widgets/cached_image.dart';
import 'widgets/app_toast.dart';
import 'widgets/tap_target.dart';
import 'work_aggregator.dart';
import 'widgets/motion.dart';
import 'widgets/state_view.dart';
import 'keyboard_shortcuts.dart';

part 'unified_search_widgets.dart';

/// 跨源统一搜索：输入关键词，并发搜索所有启用的漫画源，结果按源分组展示。
class UnifiedSearchPage extends ConsumerStatefulWidget {
  final String keyword;
  const UnifiedSearchPage({super.key, required this.keyword});

  @override
  ConsumerState<UnifiedSearchPage> createState() => _UnifiedSearchPageState();
}

class _UnifiedSearchPageState extends ConsumerState<UnifiedSearchPage> {
  List<SourceResult> _results = [];
  /// 结果类型过滤：all = 全部，comic = 只看漫画，novel = 只看小说。
  /// 仅过滤展示，不影响已拉取的数据与「加载更多」。
  String _typeFilter = 'all';
  /// P2-22：可选的按作品聚合视图（默认关，保留按源浏览）。
  bool _aggregateByWork = false;
  bool _loading = true;
  String? _error; // 搜索失败原因（非空时展示错误态并提供重试）
  bool _loadingMore = false; // 正在加载下一页
  bool _loadMoreError = false; // 加载更多失败（尾部显示重试条）
  bool _hasMore = false; // 任一源还有下一页
  int _failedCount = 0; // 本次搜索请求失败的源数量（部分失败时展示提示条）
  // P1-14：失败源明细（哪个源、为什么）。空结果时用来区分「没有作品」和
  // 「源失效」——旧实现只有计数，用户不知道该重试还是该换词。
  List<SearchFailure> _failedSources = const [];
  final _searchCtrl = TextEditingController();

  // 双栏预览（≥840dp）：右侧面板当前选中的结果与其详情。
  ComicItem? _selected;
  ComicSource? _selectedSource;
  ComicDetail? _selectedDetail;
  bool _detailLoading = false;
  String _fetchKey = ''; // 防竞态：只采纳最后一次请求的返回
  Timer? _selectDebounce;
  List<String> _history = []; // 搜索历史（空状态展示）
  /// 搜索代际：_search/_loadMore 共用，旧请求返回时若代际已变则直接作废，
  /// 防止快速搜「A」→「B」时慢的旧响应覆盖新结果或索引越界。
  int _searchGen = 0;
  /// 流式搜索订阅（listenManual）：每次 _search 前取消旧订阅，防监听器累积。
  ProviderSubscription<AsyncValue<SearchStreamEvent>>? _searchSub;

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = widget.keyword;
    _loadHistory();
    if (widget.keyword.trim().isEmpty) {
      // 空关键词分支不触达 provider（无 ref 依赖），帧内同步安全；
      // 首帧即可弹 toast（保持既有行为/测试契约）。
      _search();
    } else {
      // 首帧后再搜索：流式搜索的 ref.invalidate/listenManual 会依赖
      // ProviderScope（InheritedWidget），initState 内同步调用会触发
      // "dependOnInheritedWidget... before initState completed" 断言。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search();
      });
    }
  }

  Future<void> _loadHistory() async {
    final h = await LocalStore.searchHistory();
    if (mounted) setState(() => _history = h);
  }

  /// 删除单条搜索历史（chip 右上角 ✕；不弹确认，误删可重搜找回）。
  Future<void> _removeHistory(String kw) async {
    await LocalStore.removeSearchHistory(kw);
    if (mounted) setState(() => _history.removeWhere((e) => e == kw));
  }

  @override
  void dispose() {
    _selectDebounce?.cancel();
    _searchSub?.close();
    _listCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final kw = _searchCtrl.text.trim();
    if (kw.isEmpty) {
      // initState 也会同步调 _search：帧内 ScaffoldMessenger.of(context)
      // 会触发 "dependOnInheritedWidget... called before initState completed"
      // 断言崩溃（debug/测试）。推迟到帧后再弹 toast，语义不变。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) AppToast.info(context, '请输入搜索关键词');
      });
      // 空关键词不是"搜索中"：复位 loading/错误态，落到空结果态展示历史。
      if (_loading || _error != null) {
        setState(() {
          _loading = false;
          _error = null;
        });
      }
      return;
    }
    final gen = ++_searchGen;
    setState(() {
      _loading = true;
      _error = null; // 开始新搜索时清除上一次的错误态
      _results = []; // 流式搜索：清空旧结果，逐源增量追加
      _failedCount = 0;
      _failedSources = const [];
      _hasMore = false;
      _selected = null;
      _selectedSource = null;
      _selectedDetail = null;
      _detailLoading = false;
    });
    // 多源搜索走流式 provider：每源完成即回调，快源结果立即上屏，
    // 不再被最慢源（15s 超时）的整包等待拖住转圈（search_providers.dart）。
    // listenManual + 每次先取消旧订阅：防同一关键词的 provider 监听器累积。
    _searchSub?.close();
    ref.invalidate(searchSweepStreamProvider(kw));
    _searchSub = ref.listenManual(searchSweepStreamProvider(kw), (prev, next) {
      if (!mounted || gen != _searchGen) return;
      next.when(
        data: (ev) {
          if (ev.group != null) {
            setState(() {
              _results = [..._results, SourceResult(
                source: ev.group!.source,
                novelSource: ev.group!.novelSource,
                items: ev.group!.items,
                page: ev.group!.page,
              )];
              _hasMore = _hasMore || ev.group!.items.length >= searchPageSize;
            });
          } else {
            // 无命中/失败的源：只更新失败计数（loading 判定依赖所有源落定）。
            if (ev.failedCount > 0) {
              setState(() => _failedCount = ev.failedCount);
            }
          }
          if (ev.done) {
            // 终态：全部源落定，关闭 loading 并判定 noMatch/错误态。
            final outcomeFailed = ev.failedCount;
            final failures = ev.failedSources;
            if (_results.isEmpty) {
              setState(() {
                _loading = false;
                _failedSources = failures;
                _error = outcomeFailed > 0
                    ? '搜索失败：全部 $outcomeFailed 个源请求失败'
                        '${failures.isEmpty ? '' : '（${failures.map((f) => f.label).join('，')}）'}'
                    : '没有找到「$kw」相关的结果';
              });
            } else {
              setState(() {
                _loading = false;
                _loadingMore = false;
                _loadMoreError = false;
                _failedCount = outcomeFailed;
                _failedSources = failures;
              });
            }
            _loadHistory(); // 刷新历史列表（若在展示）
          }
        },
        error: (e, st) {
          if (mounted && gen == _searchGen) {
            setState(() {
              _loading = false;
              _error = '搜索失败，请检查网络后重试';
            });
          }
        },
        loading: () {},
      );
    });
    () async {
      try {
        await LocalStore.addSearchHistory(kw); // 记录搜索历史（失败也记录，便于重试）
      } catch (e) {
        ErrorLogger.instance.warn('add search history failed: $e');
      }
    }();
  }

  /// 滚动到底加载下一页：所有源并发拉取下一页，按 id 去重追加。
  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final gen = _searchGen;
    final kw = _searchCtrl.text.trim();
    if (kw.isEmpty || _results.isEmpty) return;
    // 快照当前结果：期间 _search 可能完成并整体替换 _results（长度变化），
    // 用快照迭代可避免 all[i] 越界/源错配。
    final snapshot = List<SourceResult>.of(_results);
    setState(() {
      _loadingMore = true;
      _loadMoreError = false;
    });
    try {
      // 复用公开容错包装并发拉各源下一页（三类源各自走自己的包装）。
      final futures = <Future<(List<ComicItem>, bool)>>[
        for (final r in snapshot)
          if (r.isVideo)
            safeSearchVideo(r.videoSource!, kw, r.page + 1)
          else if (r.isNovel)
            safeSearchNovel(r.novelSource!, kw, r.page + 1)
          else
            safeSearch(r.source!, kw, r.page + 1),
      ];
      final all = await Future.wait(futures, eagerError: false);
      // 期间发起了新搜索（代际已变）：本页结果作废，防止旧页数据
      // 叠加到新关键词的结果上。
      if (!mounted || gen != _searchGen) return;
      // 该源下一页失败且当前没有任何结果时，先保留已有结果并提示可重试。
      final updated = <SourceResult>[];
      var failedAny = false;
      var anyMore = false;
      for (var i = 0; i < snapshot.length; i++) {
        final r = snapshot[i];
        final (newItems, isFailed) = all[i];
        if (isFailed) {
          failedAny = true;
          // 失败源保留旧页数据（不丢已有结果），仅追加失败源无更多标记。
          updated.add(r);
          continue;
        }
        if (newItems.isEmpty) {
          updated.add(r); // 该源没有更多了，保持现状
          continue;
        }
        // 按 id 去重（跨页重复条目只保留第一页的）
        final seen = <String>{for (final it in r.items) it.id};
        final merged = [...r.items];
        for (final it in newItems) {
          if (seen.add(it.id)) merged.add(it);
        }
        anyMore = anyMore || newItems.length >= searchPageSize;
        updated.add(
          SourceResult(
            source: r.source,
            novelSource: r.novelSource,
            // P1-12：三类源都要带过去，否则新建的 SourceResult 会因
            // source/novelSource 都为 null 触发 assert。
            videoSource: r.videoSource,
            items: merged,
            page: r.page + 1,
          ),
        );
      }
      setState(() {
        _results = updated;
        _loadingMore = false;
        _loadMoreError = failedAny;
        _hasMore = anyMore;
      });
    } catch (e) {
      ErrorLogger.instance.warn('search loadMore failed: $e');
      if (mounted && gen == _searchGen) {
        setState(() {
          _loadingMore = false;
          _loadMoreError = true;
        });
      }
    }
  }

  /// 选中一个结果：清除旧详情，异步拉取详情填充右侧预览面板。
  void _select(ComicSource src, ComicItem item) {
    if (_selected?.id == item.id && _selectedSource?.id == src.id) return;
    final key = '${src.id}/${item.id}';
    _fetchKey = key;
    setState(() {
      _selected = item;
      _selectedSource = src;
      _selectedDetail = null;
      _detailLoading = true;
    });
    _loadDetail(src, item.id, key);
  }

  Future<void> _loadDetail(ComicSource src, String id, String key) async {
    try {
      final d = await src.detail(id);
      if (!mounted || _fetchKey != key) return;
      setState(() {
        _selectedDetail = d;
        _detailLoading = false;
      });
    } catch (_) {
      if (!mounted || _fetchKey != key) return;
      setState(() => _detailLoading = false);
    }
  }

  /// 桌面悬停选中：250ms 防抖，避免鼠标扫过卡片时连发详情请求。
  void _scheduleSelect(ComicSource src, ComicItem item) {
    _selectDebounce?.cancel();
    _selectDebounce = Timer(
      const Duration(milliseconds: 250),
      () => _select(src, item),
    );
  }

  @override
  Widget build(BuildContext context) => EscPopScope(child: _buildRoot(context));

  Widget _buildRoot(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        // 整页限宽居中（M3 LS-U2）：搜索行与结果列表在桌面大屏不拉满全宽。
        // SizedBox.expand + Align 保证高度有界（Expanded 安全），宽度收口到 1100dp。
        // 1100 容纳双栏：左结果 ~640 + 分隔 + 右预览 ~380。
        child: SizedBox.expand(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      Responsive.pagePadding(context),
                      10,
                      Responsive.pagePadding(context),
                      8,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: '返回',
                          onPressed: () => Navigator.maybePop(context),
                          icon: Icon(
                            DesktopUi.isDesktopPlatform
                                ? Icons.arrow_back_rounded
                                : Icons.arrow_back_ios_new_rounded,
                            size: 18,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 4),
                        // Flexible（loose）而非 Expanded（tight）：tight 约束会吞掉
                        // ConstrainedBox(maxWidth)，导致大屏搜索框仍被拉满全宽。
                        Flexible(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: Responsive.fieldMaxWidth(context),
                            ),
                            child: SizedBox(
                              height: 40,
                              child: TextField(
                                controller: _searchCtrl,
                                textInputAction: TextInputAction.search,
                                onSubmitted: (_) => _search(),
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurface,
                                ),
                                decoration: InputDecoration(
                                  hintText: '搜索所有源…',
                                  hintStyle: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        color: scheme.onSurface.withValues(
                                          alpha: 0.4,
                                        ),
                                      ),
                                  prefixIcon: Icon(
                                    Icons.search_rounded,
                                    size: 20,
                                    color: scheme.primary,
                                  ),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  border: InputBorder.none,
                                  filled: true,
                                  fillColor: scheme.surface,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _loading ? null : _search,
                          child: const Text('搜索'),
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: _buildBody(scheme)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(ColorScheme scheme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    final error = _error;
    if (error != null) {
      // 错误态：展示失败原因 + 重试按钮，点击重试重新执行搜索。
      return StateView(
        kind: StateViewKind.error,
        message: error,
        onRetry: _search,
      );
    }
    if (_results.isEmpty) {
      // 空状态：有历史展示历史（可点击重搜/清空），无历史展示空提示。
      if (_history.isNotEmpty) {
        return ListView(
          padding: EdgeInsets.fromLTRB(
            Responsive.pagePadding(context),
            12,
            Responsive.pagePadding(context),
            24,
          ),
          children: [
            Row(
              children: [
                Text(
                  '搜索历史',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '长按删除',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.35),
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder:
                          (ctx) => AlertDialog(
                            title: const Text('清空搜索历史'),
                            content: const Text('确定要清空全部搜索历史吗？此操作不可撤销。'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('取消'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('清空'),
                              ),
                            ],
                          ),
                    );
                    if (ok != true || !mounted) return;
                    await LocalStore.clearSearchHistory();
                    if (mounted) setState(() => _history = []);
                  },
                  borderRadius: BorderRadius.circular(
                    StyleTokens.controlRadiusOr(context, 6),
                  ),
                  // P2-02：清空按钮命中区至少 44dp 高，视觉保持小号文字按钮。
                  child: TapTargetMin(
                    height: 44,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        '清空',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.error.withValues(alpha: 0.9),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final h in _history)
                  GestureDetector(
                    onLongPress: () => _removeHistory(h),
                    // P2-02：历史标签的点击/长按命中区同样至少 44dp 高。
                    child: TapTargetMin(
                      height: 44,
                      child: ActionChip(
                        label: Text(h,
                            style: Theme.of(context).textTheme.bodySmall),
                        avatar: Icon(
                          Icons.history_rounded,
                          size: 15,
                          color: scheme.onSurface.withValues(alpha: 0.5),
                        ),
                        onPressed: () {
                          _searchCtrl.text = h;
                          _search();
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.primary.withValues(alpha: 0.08),
              ),
              child: Icon(
                Icons.search_off_rounded,
                size: 40,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '没有找到相关结果',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '换个关键词试试，或检查是否有拼写/空格',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.4),
              ),
            ),
          ],
        ),
      );
    }
    // 双栏（≥840dp）：左侧结果列表 + 右侧详情预览面板。
    if (Responsive.isExpanded(context)) {
      final w = MediaQuery.sizeOf(context).width;
      // 窄平板（840-1000dp）右栏收窄到 320，避免左栏被挤到 500dp 以下；
      // 更宽时保持 380 的舒适预览宽度。
      final panelW = w < 1000 ? 320.0 : 380.0;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _buildResultList(scheme, compactCards: false)),
          const VerticalDivider(width: 1, thickness: 1),
          SizedBox(width: panelW, child: _buildPreviewPanel(scheme)),
        ],
      );
    }
    return _buildResultList(scheme, compactCards: true);
  }

  Widget _buildResultList(ColorScheme scheme, {required bool compactCards}) {
    // 类型过滤：全部/漫画/小说。仅过滤源分组展示（结果数据不动）。
    // P1-12：三类媒体过滤。旧实现只有 all/comic/novel，动漫结果即使进来
    // 也没有对应的筛选项和路由。
    final visible = _typeFilter == 'all'
        ? _results
        : _results.where((r) => switch (_typeFilter) {
              'comic' => !r.isNovel && !r.isVideo,
              'novel' => r.isNovel,
              'video' => r.isVideo,
              _ => true,
            }).toList();
    // 过滤后各类型是否还有内容：空类型的筛选项自动禁用。
    final hasComic = _results.any((r) => !r.isNovel && !r.isVideo);
    final hasNovel = _results.any((r) => r.isNovel);
    final hasVideo = _results.any((r) => r.isVideo);
    final workGroups = _aggregateByWork ? aggregateSearchResults(visible) : <WorkGroup>[];
    final resultCount = _aggregateByWork ? workGroups.length : visible.length;
    return ListView.builder(
      controller: _listCtrl,
      padding: EdgeInsets.fromLTRB(
        Responsive.pagePadding(context),
        4,
        Responsive.pagePadding(context),
        (Responsive.isTablet(context) ? 24 : 110),
      ),
      itemCount: resultCount + (_failedCount > 0 ? 1 : 0) + 2,
      itemBuilder: (_, i) {
        if (i == 0) {
          // 过滤条：三种类型选择，空类型自动禁用（无对应源产出）。
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                _FilterChipBtn(
                  label: '全部',
                  active: _typeFilter == 'all',
                  onTap: () => setState(() => _typeFilter = 'all'),
                ),
                const SizedBox(width: 8),
                _FilterChipBtn(
                  label: '漫画',
                  active: _typeFilter == 'comic',
                  enabled: hasComic,
                  onTap: () => setState(() => _typeFilter = 'comic'),
                ),
                const SizedBox(width: 8),
                _FilterChipBtn(
                  label: '小说',
                  active: _typeFilter == 'novel',
                  enabled: hasNovel,
                  onTap: () => setState(() => _typeFilter = 'novel'),
                ),
                const SizedBox(width: 8),
                // P1-12：动漫筛选项。
                _FilterChipBtn(
                  label: '动漫',
                  active: _typeFilter == 'video',
                  enabled: hasVideo,
                  onTap: () => setState(() => _typeFilter = 'video'),
                ),
                const Spacer(),
                _FilterChipBtn(
                  label: '按作品聚合',
                  active: _aggregateByWork,
                  onTap: () => setState(() => _aggregateByWork = !_aggregateByWork),
                ),
              ],
            ),
          );
        }
        // 过滤后无该类型结果：提示切回全部（懒 Sliver 不会 build 的空白区）。
        if (resultCount == 0 && i == 1) {
          return Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Center(
              child: Text(
                '当前类型没有结果，点「全部」查看完整结果',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface.withValues(alpha: 0.5),
                ),
              ),
            ),
          );
        }
        final listIdx = i - 1;
        if (_failedCount > 0 && listIdx == resultCount) {
          return _buildFailedHint(scheme);
        }
        if (listIdx >= resultCount) {
          return _buildListFooter();
        }
        if (_aggregateByWork) {
          final group = workGroups[listIdx];
          return _WorkResultGroup(
            group: group,
            onSelect: (candidate) {
              final r = candidate.result;
              final item = candidate.item;
              if (r.isVideo) {
                _openVideoDetail(r.videoSource!, item);
              } else if (r.isNovel) {
                _openNovelDetail(r.sourceId, item);
              } else if (compactCards) {
                _openDetail(r.source!, item);
              } else {
                _select(r.source!, item);
              }
            },
          );
        }
        final r = visible[listIdx];
        return _SourceResultGroup(
          result: r,
          selected: _selected,
          selectedSourceId: _selectedSource?.id,
          compact: compactCards,
          // 双栏模式：点漫画卡片 = 选中并在右侧预览（master-detail）；
          // 单栏模式：点漫画卡片 = 直接进详情页。
          // 小说结果不进漫画预览面板（预览面板绑 ComicDetail 章节），
          // 两种模式都直达小说详情页。
          onTap: (item) {
            // P1-12：动漫结果走选集页，漫画走详情/预览，小说走小说详情。
            if (r.isVideo) {
              _openVideoDetail(r.videoSource!, item);
              return;
            }
            if (r.isNovel) {
              _openNovelDetail(r.sourceId, item);
              return;
            }
            if (compactCards) {
              _openDetail(r.source!, item);
            } else {
              _select(r.source!, item);
            }
          },
          onHover: (item) {
            if (r.isNovel) return; // 小说无预览面板，悬停不选中
            _scheduleSelect(r.source!, item);
          },
        );
      },
    );
  }

  /// 部分源失败提示条（结果列表顶部，不阻断其余源结果）。
  ///
  /// P1-14：展示**具体是哪些源、为什么失败**，并给一个一键重试。旧文案只有
  /// 「N 个源请求失败」——用户不知道该重试、该换源，还是该先去人机验证。
  Widget _buildFailedHint(ColorScheme scheme) {
    final shown = _failedSources.take(3).map((f) => f.label).join('；');
    final extra = _failedSources.length > 3 ? ' 等' : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
      child: Row(
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 15,
            color: scheme.onSurface.withValues(alpha: 0.5),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _failedSources.isEmpty
                  ? '$_failedCount 个源请求失败，已展示其余源结果'
                  : '$shown$extra，已展示其余源结果',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ),
          const SizedBox(width: 4),
          // 一键重试：重新走同一关键词的搜索（所有源重跑，不引入新机制）。
          TextButton(
            onPressed: _loading ? null : _search,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(
              '重试失败源',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.primary),
            ),
          ),
        ],
      ),
    );
  }

  final ScrollController _listCtrl = ScrollController();

  /// 列表尾部：滚动触发加载下一页；无更多时显示到底提示。
  Widget _buildListFooter() {
    final scheme = Theme.of(context).colorScheme;
    // 加载更多失败：显示重试条，点击重新拉取下一页。
    if (_loadMoreError) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: TextButton.icon(
            onPressed: _loadMore,
            icon: Icon(Icons.refresh_rounded, size: 16, color: scheme.primary),
            label: Text(
              '加载更多失败，点此重试',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.primary),
            ),
          ),
        ),
      );
    }
    // 滚动触底即加载下一页（滚近底部时提前触发，避免等到底部才闪现加载态）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_loadingMore &&
          _hasMore &&
          _listCtrl.hasClients &&
          _listCtrl.position.extentAfter < 400) {
        _loadMore();
      }
    });
    if (_loadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: scheme.primary,
            ),
          ),
        ),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            '已经到底啦',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurface.withValues(alpha: 0.35),
            ),
          ),
        ),
      );
    }
    return const SizedBox(height: 40); // 触底占位，等待滚动触发
  }

  /// 右侧详情预览面板：封面 + 信息 + 章节入口。
  Widget _buildPreviewPanel(ColorScheme scheme) {
    final sel = _selected;
    if (sel == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.touch_app_rounded,
                size: 40,
                color: scheme.onSurface.withValues(alpha: 0.25),
              ),
              const SizedBox(height: 12),
              Text(
                '从左侧选择一部作品查看详情',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface.withValues(alpha: 0.45),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final d = _selectedDetail;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        const SizedBox(height: 8),
        // 封面
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(
              StyleTokens.heroRadius(context, 12),
            ),
            child: SizedBox(
              width: 132,
              height: 188,
              child: CachedImage(
                sel.pic,
                fit: BoxFit.cover,
                radius: 0,
                fallbackUrls: [
                  if (sel.picFallback?.isNotEmpty ?? false) sel.picFallback!,
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        // 书名
        Text(
          sel.name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
        if (d != null && d.author != null && d.author!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '作者：${d.author}',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ],
        if (d != null && (d.type?.isNotEmpty ?? false)) ...[
          const SizedBox(height: 2),
          Text(
            d.type!,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurface.withValues(alpha: 0.45),
            ),
          ),
        ],
        const SizedBox(height: 16),
        // 按钮
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _openDetail(_selectedSource!, sel),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('打开详情'),
              ),
            ),
            const SizedBox(width: 8),
            if (d != null && d.chapters.isNotEmpty)
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => _openReader(d),
                  icon: const Icon(Icons.auto_stories_rounded, size: 16),
                  label: const Text('开始阅读'),
                ),
              ),
          ],
        ),
        if (_detailLoading)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (d == null)
          Padding(
            padding: const EdgeInsets.only(top: 32),
            child: Column(
              children: [
                Text(
                  '详情加载失败',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.4),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () {
                    // 新 key 重新发起（已有 key 已消费，复用会与旧请求错配）。
                    final key =
                        _fetchKey =
                            '${_selectedSource!.id}/${_selected!.id}/retry';
                    setState(() => _detailLoading = true);
                    _loadDetail(_selectedSource!, _selected!.id, key);
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('重试'),
                ),
              ],
            ),
          )
        else if (d.description != null && d.description!.isNotEmpty) ...[
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(
                StyleTokens.cardRadiusOr(context, 10),
              ),
            ),
            child: Text(
              d.description!,
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                height: 1.6,
                color: scheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// 从预览面板直接进入阅读器（跳第一章）。
  void _openReader(ComicDetail d) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => ReaderPage(
              sourceId: _selectedSource!.id,
              comicId: d.id,
              chapterId: d.chapters.first.id,
              title: d.chapters.first.title,
              comicName: d.name,
              comicPic: d.pic ?? '',
              comicAuthor: d.author ?? '',
              chapters: d.chapters,
            ),
      ),
    );
  }

  void _openDetail(ComicSource source, ComicItem item) {
    HapticFeedback.selectionClick();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => DetailPage(
              sourceId: source.id,
              comicId: item.id,
              name: item.name,
              pic: item.pic,
            ),
      ),
    );
  }

  /// 打开小说详情（结果卡片点击；返回书架变更后由详情页自行处理，
  /// 这里无需回刷——统一搜索页不展示书架状态）。
  void _openNovelDetail(String sourceId, ComicItem item) {
    HapticFeedback.selectionClick();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => NovelDetailPage(
              sourceId: sourceId,
              novelId: item.id,
              name: item.name,
              pic: item.pic,
            ),
      ),
    );
  }

  /// 打开动漫详情（P1-12）。
  ///
  /// 与动漫首页同路径：先 `source.detail()` 拿剧集列表，再进选集页。详情是
  /// 一次网络请求，失败要给可操作提示而不是静默无响应。
  Future<void> _openVideoDetail(VideoSource source, ComicItem item) async {
    HapticFeedback.selectionClick();
    AppToast.info(context, '正在加载剧集…');
    try {
      final detail = await source.detail(item.id).timeout(
        const Duration(seconds: 15),
      );
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EpisodeListPage(source: source, detail: detail),
        ),
      );
    } catch (e) {
      ErrorLogger.instance.warn('open video detail failed: $e');
      if (mounted) {
        AppToast.error(context, '加载动漫详情失败，请重试');
      }
    }
  }
}

