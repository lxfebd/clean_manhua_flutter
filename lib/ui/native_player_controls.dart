// 这些 part 文件是宿主 State 的 UI/手势扩展，仍在同一 library 内；
// setState 只更新宿主，不存在跨对象误用。
// ignore_for_file: invalid_use_of_protected_member

part of 'native_player_page.dart';

/// 播放器纯面板层（P2-08）。
///
/// 顶部栏、中央播放键、底部控制条与续播提示集中在这里。
/// 这些代码只读宿主状态并回调既有方法，不持有 Player 实例。
extension _NativePlayerControls on _NativePlayerPageState {
  Widget _resumeTip() {
    final pad = MediaQuery.of(context).viewPadding;
    return Positioned(
      left: 14 + (_fullscreen ? pad.left : 0),
      // 竖屏底部栏只有一行，气泡不用抬那么高
      bottom: _showControls ? (_fullscreen ? 100 : 60) : 20,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(
            StyleTokens.sheetRadiusOr(context, 20),
          ),
          onTap: () {
            _seekTo(_resumeAt!);
            setState(() => _resumeTipVisible = false);
            _toast('已跳转到 ${fmtDuration(_resumeAt!)}');
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xCC000000),
              borderRadius: BorderRadius.circular(
                StyleTokens.sheetRadiusOr(context, 20),
              ),
              border: Border.all(color: PlayerColors.accent.withValues(alpha: 0.7)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.history_rounded,
                  size: 16, color: PlayerColors.accent),
              const SizedBox(width: 6),
              Text('上次看到 ${fmtDuration(_resumeAt!)}，点击续播',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.white)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    final pad = MediaQuery.of(context).viewPadding;
    final sideL = _fullscreen ? (pad.left > 0 ? pad.left + 2 : 10.0) : 2.0;
    final sideR = _fullscreen ? (pad.right > 0 ? pad.right + 2 : 12.0) : 6.0;
    final top = _fullscreen ? 8.0 : 2.0;
    // 竖屏小窗高度有限，渐变拖尾要短一些，否则半个画面都是黑纱
    final bottomFade = _fullscreen ? 26.0 : 16.0;
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        padding: EdgeInsets.fromLTRB(sideL, top, sideR, bottomFade),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.0, 0.65, 1.0],
              colors: [
                Color(0xCC000000),
                Color(0x59000000),
                Color(0x00000000)
              ]),
        ),
        child: Row(children: [
          playerBarBtn(Icons.arrow_back_ios_new_rounded, () {
            if (_fullscreen) {
              _toggleFullscreen();
            } else {
              Navigator.maybePop(context);
            }
          }),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (_fullscreen
                            ? Theme.of(context).textTheme.titleMedium
                            : Theme.of(context).textTheme.bodyMedium)
                        ?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Colors.white)),
                // 竖屏下方面板里已经写了集数，顶部就不重复了
                if (_fullscreen && widget.episodes.isNotEmpty)
                  Text(_epLabel(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Colors.white60)),
                // 全屏时显示真实渲染信息（每 2 秒从 mpv 采样，非硬编码）：
                // 输出分辨率（超分/缩放后的真实值）+ 输出帧率（源帧率）。
                // 没有采样到就不显示，绝不推断。
                if (_fullscreen &&
                    ((_outW > 0 && _outH > 0) || _outFps > 0))
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      [
                        if (_outW > 0 && _outH > 0) '$_outW×$_outH',
                        if (_outFps > 0)
                          '${_outFps >= 60 ? _outFps.toStringAsFixed(0) : _outFps.toStringAsFixed(1)} fps',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Colors.white54,
                          fontFeatures: [FontFeature.tabularFigures()]),
                    ),
                  ),
              ],
            ),
          ),
          if (_fullscreen) ...[
            Text(_clock,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600)),
            const SizedBox(width: 6),
            // 画中画：缩小到悬浮小窗继续播放（全屏时更靠前，号角清晰）
            playerBarBtn(
              Icons.picture_in_picture_alt_rounded,
              _minimizeToPip,
              active: true,
            ),
            const SizedBox(width: 2),
          ],
          // 弹幕开关（竖屏小窗也显示，方便快速开/关）
          playerBarBtn(
            _danmakuSet.on ? Icons.subtitles_rounded : Icons.subtitles_off_rounded,
            _toggleDanmaku,
            active: _danmakuSet.on,
          ),
          const SizedBox(width: 2),
          playerBarBtn(Icons.more_vert_rounded, _showMorePanel),
        ]),
      ),
    );
  }

  String _epLabel() {
    final i = _curIndex;
    final title = i >= 0 ? widget.episodes[i].title : '';
    return episodeLabel(title, _curEpisode);
  }

  Widget _centerPlayButton() {
    // 竖屏底部已有播放键，中央只在暂停时补一个大点击目标，避免遮画面
    if (!_fullscreen && _playing) return const SizedBox.shrink();
    final d = _fullscreen ? 60.0 : 50.0;
    return Center(
      child: GestureDetector(
        onTap: _togglePlay,
        child: Container(
          width: d,
          height: d,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.42),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white24),
          ),
          child: Icon(
              _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: Colors.white,
              size: 36),
        ),
      ),
    );
  }

  /// 竖屏小窗底部：单行 —— 播放键 / 时间 / 进度条 / 全屏。
  ///
  /// 16:9 小窗只有两百来像素高，塞全屏那套两行控制条会占掉近一半画面，
  /// 所以倍速、超分、选集这些都下放到视频下方的面板里。
  Widget _bottomBarCompact() {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        padding: const EdgeInsets.fromLTRB(2, 26, 6, 2),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              stops: [0.0, 0.6, 1.0],
              colors: [
                Color(0xD9000000),
                Color(0x66000000),
                Color(0x00000000)
              ]),
        ),
        child: SizedBox(
          height: 38,
          child: Row(children: [
            playerBarBtn(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                _togglePlay),
            Text(
              '${fmtDuration(_pos)} / ${fmtDuration(_dur)}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Colors.white,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: PlayerProgressBar(
                position: _pos,
                duration: _dur,
                buffered: _buffer,
                enabled: !_locked,
                onSeek: _seekTo,
                onDragStateChanged: (v) {
                  setState(() => _draggingBar = v);
                  if (!v) _scheduleHide();
                },
                onDragUpdate: (t) {
                  setState(() {
                    _seekStart = _pos;
                    _seekTarget = t;
                  });
                  // keep:false → 松手 700ms 后中央进度预览自动消失，
                  // 否则它只会被 _scheduleHide 隐藏控制条、自己永远挂着。
                  _showHud(_Gesture.seek, keep: false);
                },
              ),
            ),
            const SizedBox(width: 4),
            playerBarBtn(Icons.fullscreen_rounded, _toggleFullscreen),
          ]),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    if (!_fullscreen) return _bottomBarCompact();
    // 横屏时要避开刘海/挖孔与底部手势条，否则按钮会被系统 UI 压住
    final pad = MediaQuery.of(context).viewPadding;
    final sideL = pad.left > 0 ? pad.left + 4 : 16.0;
    final sideR = pad.right > 0 ? pad.right + 4 : 16.0;
    final bottom = pad.bottom > 0 ? 12.0 : 8.0;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        padding: EdgeInsets.fromLTRB(sideL, 28, sideR, bottom),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              stops: [0.0, 0.6, 1.0],
              colors: [
                Color(0xE6000000),
                Color(0x73000000),
                Color(0x00000000)
              ]),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const SizedBox(width: 4),
            playerTimeText(context, _pos, Colors.white, total: _dur),
            const SizedBox(width: 10),
            Expanded(
              child: PlayerProgressBar(
                position: _pos,
                duration: _dur,
                buffered: _buffer,
                enabled: !_locked,
                onSeek: _seekTo,
                onDragStateChanged: (v) {
                  setState(() => _draggingBar = v);
                  if (!v) _scheduleHide();
                },
                onDragUpdate: (t) {
                  setState(() {
                    _seekStart = _pos;
                    _seekTarget = t;
                  });
                  // keep:false → 松手 700ms 后中央进度预览自动消失（见 _bottomBarCompact）。
                  _showHud(_Gesture.seek, keep: false);
                },
              ),
            ),
            const SizedBox(width: 10),
            playerTimeText(context, _dur, Colors.white60, total: _dur),
            const SizedBox(width: 4),
          ]),
          const SizedBox(height: 4),
          SizedBox(
            height: 40,
            child: Row(children: [
              playerBarBtn(
                  _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  _togglePlay),
              if (widget.episodes.length > 1) ...[
                playerBarBtn(Icons.skip_previous_rounded,
                    _hasPrev ? () => _goRelative(-1) : null),
                playerBarBtn(Icons.skip_next_rounded,
                    _hasNext ? () => _goRelative(1) : null),
              ],
              const Spacer(),
              playerTextBtn(context, '${trimSpeed(_speed)}x', _showSpeedPanel,
                  icon: Icons.speed_rounded),
              if (!_srAndroidOff)
                playerTextBtn(context, _srFault != null ? '未生效' : (_sr.enabled ? _sr.name : '超分'),
                    _showSrPanel,
                    icon: Icons.auto_awesome_rounded, active: _sr.enabled),
              playerTextBtn(context, _NativePlayerPageState._fitNames[_fitIndex], _showFitPanel,
                  icon: Icons.aspect_ratio_rounded, active: _fitIndex != 0),
              // 多音轨时展示音轨切换；单音轨不占位
              if (_audioTracks.length > 2)
                playerTextBtn(context, '音轨', _showAudioTrackPanel,
                    icon: Icons.music_note_rounded),
              if (widget.episodes.isNotEmpty)
                playerTextBtn(context, '选集', _showEpisodePanel,
                    icon: Icons.playlist_play_rounded),
              // 系统画中画：仅本机原生通道安装成功（Android 8+ 且系统支持）
              // 显示；不支持时不渲染入口，避免点了静默失败。非 Android 走
              // App 内小窗（_minimizeToPip），入口在左上返回位。
              if (_pipAvailable)
                playerBarBtn(Icons.picture_in_picture_alt_rounded, _toggleSystemPip),
              playerBarBtn(Icons.fullscreen_exit_rounded, _toggleFullscreen),
            ]),
          ),
        ]),
      ),
    );
  }

  // ══ 竖屏下方面板 ══════════════════════════════

  Widget _belowPanel() {
    final base = Theme.of(context).colorScheme;
    // 平板分栏右侧面板深色配色，与 AnimePlayerPage 保持一致
    final scheme = Responsive.isTablet(context)
        ? ColorScheme.fromSeed(
            seedColor: base.primary, brightness: Brightness.dark)
        : base;
    final bottomPad = MediaQuery.of(context).viewPadding.bottom;
    final multi = widget.episodes.length > 1 && widget.resolveUrl != null;
    return Container(
      color: scheme.surface,
      child: ListView(
        padding: EdgeInsets.fromLTRB(14, 14, 14, 24 + bottomPad),
        children: [
          Text(widget.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (widget.episodes.isNotEmpty) playerMetaChip(context, scheme, _epLabel()),
            // 画面实际渲染尺寸（mpv `dwidth`/`dheight`，VO 真正绘制的尺寸），
            // 每 2 秒从 mpv 采样，不硬编码推断。
            // ⚠️ 不要用 video-out-params 充当这个值：它在滤镜链就截断了，
            // Anime4K 在更后面的 VO 着色器阶段执行，拿它永远是源尺寸。
            if (_outW > 0 && _outH > 0)
              playerMetaChip(context, scheme, '$_outW×$_outH', icon: Icons.hd_rounded),
            // 真实渲染帧率：estimated-vf-fps 是滤镜链估计的实际输出帧率
            //（插帧已移除，约等于源容器帧率）。
            if (_outFps > 0)
              playerMetaChip(context, 
                  scheme,
                  '${_outFps >= 60 ? (_outFps >= 120 ? _outFps.toStringAsFixed(0) : _outFps.toStringAsFixed(1)) : _outFps.toStringAsFixed(1)} fps',
                  icon: Icons.speed_rounded),
            if (_speed != 1.0)
              playerMetaChip(context, scheme, '${trimSpeed(_speed)}x',
                  icon: Icons.speed_rounded),
            if (_sr.enabled)
              playerMetaChip(context, scheme, _srFault != null ? '超分未生效' : _sr.name,
                  icon: Icons.auto_awesome_rounded, highlight: true),
          ]),
          if (multi) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: playerStepBtn(context, scheme, Icons.skip_previous_rounded, '上一集',
                    _hasPrev ? () => _goRelative(-1) : null),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: playerStepBtn(context, scheme, Icons.skip_next_rounded, '下一集',
                    _hasNext ? () => _goRelative(1) : null),
              ),
            ]),
          ],
          const SizedBox(height: 14),
          if (!_srAndroidOff) ...[
            _srCard(scheme),
            const SizedBox(height: 10),
          ],
          Row(children: [
            Expanded(
                child: playerMiniCard(context, scheme, Icons.speed_rounded, '倍速',
                    '${trimSpeed(_speed)}x', _showSpeedPanel)),
            const SizedBox(width: 10),
            Expanded(
                child: playerMiniCard(context, scheme, Icons.aspect_ratio_rounded, '画面',
                    _NativePlayerPageState._fitNames[_fitIndex], _showFitPanel)),
            if (!_srAndroidOff) ...[
              const SizedBox(width: 10),
              Expanded(
                  child: playerMiniCard(context, 
                      scheme,
                      Icons.tune_rounded,
                      '画质增强',
                      _enhance ? '已开启' : '已关闭',
                      () => _setEnhance(!_enhance),
                      active: _enhance)),
            ],
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: playerMiniCard(context, 
                    scheme,
                    Icons.subtitles_rounded,
                    '字幕',
                    _subtitleName.isEmpty ? '未加载' : _subtitleName,
                    _showSubtitlePanel,
                    active: _subtitles != null)),
          ]),
          if (widget.episodes.isNotEmpty) ...[
            const SizedBox(height: 18),
            Row(children: [
              Text('选集',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Text(_episodeCountLabel(),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.5))),
              const Spacer(),
              if (widget.episodes.length > _gridLimit)
                GestureDetector(
                  onTap: _showEpisodePanel,
                  child: Row(children: [
                    Text('全部',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: PlayerColors.accent,
                            fontWeight: FontWeight.w600)),
                    const Icon(Icons.chevron_right_rounded,
                        size: 18, color: PlayerColors.accent),
                  ]),
                ),
            ]),
            const SizedBox(height: 10),
            _episodeGrid(scheme),
          ],
        ],
      ),
    );
  }

  Widget _srCard(ColorScheme scheme) {
    final on = _sr.enabled;
    final fault = _srFault;
    return InkWell(
      onTap: _showSrPanel,
      borderRadius: BorderRadius.circular(
        StyleTokens.cardRadiusOr(context, 14),
      ),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(
            StyleTokens.cardRadiusOr(context, 14),
          ),
          gradient: on
              ? LinearGradient(colors: [
                  PlayerColors.sr.withValues(alpha: 0.20),
                  PlayerColors.sr.withValues(alpha: 0.05),
                ])
              : null,
          color: on
              ? null
              : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          border: Border.all(
              color: on
                  ? PlayerColors.sr.withValues(alpha: 0.55)
                  : scheme.outlineVariant),
        ),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: on
                  ? PlayerColors.sr.withValues(alpha: 0.22)
                  : scheme.onSurface.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(
                StyleTokens.controlRadiusOr(context, 10),
              ),
            ),
child: Icon(Icons.auto_awesome,
                size: 20,
                color: on
                    ? PlayerColors.sr
                    : scheme.onSurface.withValues(alpha: 0.45)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text('Anime4K 超分',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: on
                              ? PlayerColors.sr.withValues(alpha: 0.2)
                              : scheme.onSurface.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(
                            StyleTokens.controlRadiusOr(context, 4),
                          ),
                        ),
                        child: Text(
                          on ? (fault != null ? '未生效' : _sr.name) : '关闭',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: on
                                  ? PlayerColors.sr
                                  : scheme.onSurface.withValues(alpha: 0.6))),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text(fault ?? _sr.desc,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          height: 1.3,
                          color: fault != null
                              ? const Color(0xFFFF8A65)
                              : scheme.onSurface.withValues(alpha: 0.6))),
                ]),
          ),
          Icon(Icons.chevron_right_rounded,
              color: scheme.onSurface.withValues(alpha: 0.4)),
        ]),
      ),
    );
  }

  /// 竖屏面板里直接铺开的最大集数，超出的走「全部」面板，
  /// 否则几百集的长番一次性建几百个 Widget 会明显掉帧。
  static const int _gridLimit = 40;

  /// 单个选集方块（竖屏面板与全屏面板复用）。
}
