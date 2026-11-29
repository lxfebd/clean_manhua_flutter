// 这些 part 文件是宿主 State 的 UI/手势扩展，仍在同一 library 内；
// setState 只更新宿主，不存在跨对象误用。
// ignore_for_file: invalid_use_of_protected_member

part of 'native_player_page.dart';

/// 剧集列表的纯展示组件（P2-08）。播放会话与切集逻辑仍归宿主。
extension _NativePlayerEpisodes on _NativePlayerPageState {
  Widget _episodeTile(ColorScheme scheme, VideoEpisode e) {
    final cur = e.season == _curSeason && e.episode == _curEpisode;
    return KeyedSubtree(
      // 当前集方块挂定位锚点：选集面板打开时滚进视口。
      key: cur ? _curEpKey : null,
      child: InkWell(
        onTap: widget.resolveUrl == null || cur ? null : () => _switchTo(e),
        borderRadius: BorderRadius.circular(
          StyleTokens.cardRadiusOr(context, 8),
        ),
        child: Container(
          constraints: const BoxConstraints(minWidth: 54),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: cur
                ? PlayerColors.accent.withValues(alpha: 0.15)
                : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(
              StyleTokens.cardRadiusOr(context, 8),
            ),
            border: Border.all(
                color: cur ? PlayerColors.accent : Colors.transparent),
          ),
          child: Text(
            e.title.isEmpty ? '${e.episode}' : e.title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontWeight: cur ? FontWeight.w700 : FontWeight.w500,
              color: cur ? PlayerColors.accent : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  /// 分组头：源名 + 该源集数（仅多源时显示）。
  Widget _groupHeader(ColorScheme scheme, String name, int count) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Row(children: [
        Icon(Icons.playlist_play_rounded,
            size: 15, color: scheme.onSurface.withValues(alpha: 0.5)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w700)),
        ),
        Text('$count 集',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.5))),
      ]),
    );
  }
}
