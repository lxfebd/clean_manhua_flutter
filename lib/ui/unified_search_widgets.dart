part of 'unified_search_page.dart';

/// P2-22：同一作品的来源聚合卡。
///
/// 只合并展示；点某个来源时仍打开该来源自己的条目，
/// 章节、收藏与阅读进度不会跨源继承。
class _WorkResultGroup extends StatelessWidget {
  final WorkGroup group;
  final ValueChanged<WorkCandidate> onSelect;
  const _WorkResultGroup({required this.group, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(R.card),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            group.title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            '${group.author.isEmpty ? '作者未知' : group.author} · '
            '${group.candidates.length} 个来源',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final candidate in group.candidates)
                FilledButton.tonal(
                  onPressed: () => onSelect(candidate),
                  child: Text(candidate.result.sourceName),
                ),
            ],
          ),
        ],
      ),
    );
  }
}


class _SourceResultGroup extends StatelessWidget {
  final SourceResult result;
  final ValueChanged<ComicItem> onTap;
  final ValueChanged<ComicItem> onHover;
  final ComicItem? selected;
  final String? selectedSourceId;
  final bool compact;
  const _SourceResultGroup({
    required this.result,
    required this.onTap,
    required this.onHover,
    this.selected,
    this.selectedSourceId,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
          child: SectionHeader(
            icon: result.isNovel
                ? Icons.menu_book_rounded
                : Icons.public_rounded,
            title: result.sourceName,
            count: result.items.length,
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children:
              result.items
                  .map(
                    (item) => _UnifiedCard(
                      item: item,
                      sourceId: result.sourceId,
                      compact: compact,
                      selected:
                          selected?.id == item.id &&
                          selectedSourceId == result.sourceId,
                      onTap: () => onTap(item),
                      onHover: () => onHover(item),
                    ),
                  )
                  .toList(),
        ),
      ],
    );
  }
}

class _UnifiedCard extends StatefulWidget {
  final ComicItem item;
  final String sourceId;
  final VoidCallback onTap;
  final VoidCallback onHover;
  final bool compact;
  final bool selected;
  const _UnifiedCard({
    required this.item,
    required this.sourceId,
    required this.onTap,
    required this.onHover,
    this.compact = false,
    this.selected = false,
  });

  @override
  State<_UnifiedCard> createState() => _UnifiedCardState();
}

class _UnifiedCardState extends State<_UnifiedCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = widget.compact ? 104.0 : 112.0;
    return MouseRegion(
      onEnter: (_) {
        setState(() => _hover = true);
        if (!widget.compact) widget.onHover();
      },
      onExit: (_) => setState(() => _hover = false),
      child: PressableScale(
        onTap: widget.onTap,
        scale: 0.97,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          transform:
              Matrix4.identity()
                ..translateByDouble(0.0, _hover ? -4 : 0, 0.0, 1.0),
          width: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(R.card),
            // Minimalist：卡片无投影，悬停仅微位移反馈。
            boxShadow: const [],
            // 双栏模式：选中项用主题色描边标明当前预览对象。
            border:
                widget.selected
                    ? Border.all(color: scheme.primary, width: 2)
                    : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(R.card),
            child: Container(
              color: scheme.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: size,
                    height: size * 1.42,
                    child: CachedImage(
                      widget.item.pic,
                      fit: BoxFit.cover,
                      radius: 0,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
                    child: Text(
                      widget.item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 结果类型过滤小按钮：选中态主题色高亮，无对应类型结果时禁用置灰。
class _FilterChipBtn extends StatelessWidget {
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  const _FilterChipBtn({
    required this.label,
    required this.active,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(R.control),
      // P2-02：视觉仍是一枚小胶囊，但命中区短边至少 44dp。
      // 只加 padding 会让整排筛选按钮变得很高；把 TapTargetMin 放在
      // InkWell 内部，命中区扩大而视觉尺寸不变。
      child: TapTargetMin(
        height: 44,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? scheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(R.control),
          border: Border.all(
            color: active
                ? scheme.primary.withValues(alpha: 0.6)
                : scheme.onSurface.withValues(alpha: 0.15),
          ),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: !enabled
                ? scheme.onSurface.withValues(alpha: 0.3)
                : active
                    ? scheme.primary
                    : scheme.onSurface.withValues(alpha: 0.75),
            fontWeight: active ? FontWeight.w600 : null,
          ),
        ),
        ),
      ),
    );
  }
}
