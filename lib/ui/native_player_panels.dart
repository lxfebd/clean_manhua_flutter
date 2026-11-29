// 宿主 State 的面板扩展，仍在同一 library 内。
// ignore_for_file: invalid_use_of_protected_member

part of 'native_player_page.dart';

/// 超分 / 字幕 / 倍速 / 画面 / 音轨 / 选集 / 更多面板（P2-08）。
extension _NativePlayerPanels on _NativePlayerPageState {
  void _showSrPanel() {
    _hideTimer?.cancel();
    showPlayerPanel(
      context: context,
      title: '超分',
      fromRight: _fullscreen,
      width: 340,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        return SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ...Anime4KManager.levels.map((p) => PanelOptionTile(
                  title: p.name,
                  subtitle: p.desc,
                  selected: p.id == _srId,
                  trailing: p.cost > 0 ? CostBar(cost: p.cost) : null,
                  onTap: () {
                    _setSr(p.id);
                    setSheet(() {});
                  },
                )),
            const SizedBox(height: 6),
            const Divider(color: Colors.white12, height: 18),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _enhance,
              activeThumbColor: PlayerColors.sr,
               title: Text('画质增强',
                  style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600)),
               subtitle: Text('去色带 + 高质量缩放核，开销极小',
                  style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                      color: Colors.white38)),
              onChanged: (v) {
                _setEnhance(v);
                setSheet(() {});
              },
            ),
            const SizedBox(height: 6),
            const Divider(color: Colors.white12, height: 18),
            const SizedBox(height: 4),
            if (_srFault != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  const Icon(Icons.error_outline_rounded,
                      size: 13, color: Color(0xFFFF8A65)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '着色器未生效：$_srFault',
                      style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                          color: Color(0xFFFF8A65), height: 1.3),
                    ),
                  ),
                ]),
              ),
            Row(children: [
              const Icon(Icons.info_outline_rounded,
                  size: 13, color: Colors.white30),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _srHintText(),
                  style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                      color: Colors.white30, height: 1.3),
                ),
              ),
            ]),
          ]),
        );
      }),
    ).then((_) => _scheduleHide());
  }

  /// 本地视频自动匹配同目录同名 SRT（如 a.mp4 → a.srt / a.zh.srt / a.zh-CN.srt）。
  /// 仅本地 `file://` 播放生效，网络直链跳过。
  Future<void> _autoMatchSubtitle() async {
    final url = widget.url;
    if (!url.startsWith('file://')) return;
    final videoPath = url.replaceFirst('file://', '');
    final dir = File(videoPath).parent;
    if (!dir.existsSync()) return;
    final base = File(videoPath).uri.pathSegments.last;
    final stem = base.contains('.') ? base.substring(0, base.lastIndexOf('.')) : base;
    final candidates = <String>[
      '$stem.srt',
      '$stem.zh.srt',
      '$stem.zh-CN.srt',
      '$stem.chs.srt',
      '$stem.zh-Hans.srt',
    ];
    File? match;
    for (final c in candidates) {
      final f = File('${dir.path}${Platform.pathSeparator}$c');
      if (f.existsSync()) {
        match = f;
        break;
      }
    }
    if (match == null) return;
    try {
      final cues = SubtitleSrt.parseBytes(await match.readAsBytes());
      if (cues == null || cues.isEmpty || !mounted) return;
      setState(() {
        _subtitles = SubtitleIndex(cues);
        _subtitleName = match!.uri.pathSegments.last;
      });
    } catch (e) {
      ErrorLogger.instance.warn('[subtitle] 自动匹配字幕解析失败: $e');
    }
  }

  /// 选择/加载本地 SRT 字幕文件。
  Future<void> _pickSubtitle() async {
    try {
      final result = await FilePicker.pickFiles(
        dialogTitle: '选择字幕文件（SRT）',
        type: FileType.custom,
        allowedExtensions: ['srt'],
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final f = result.files.single;
      // 优先用内存字节（withData），否则读路径文件。
      var bytes = f.bytes;
      if (bytes == null) {
        if (f.path == null) return;
        final file = File(f.path!);
        if (!file.existsSync()) return;
        bytes = await file.readAsBytes();
      }
      final cues = SubtitleSrt.parseBytes(bytes);
      if (cues == null || cues.isEmpty) {
        _toast('字幕解析失败：不支持的编码或格式');
        return;
      }
      setState(() {
        _subtitles = SubtitleIndex(cues);
        _subtitleName = f.name;
      });
      _toast('已加载字幕：${f.name}（${cues.length} 条）');
    } catch (e) {
      ErrorLogger.instance.warn('[subtitle] 加载字幕失败: $e');
      _toast('加载字幕失败');
    }
  }

  /// 清除当前字幕。
  void _clearSubtitle() {
    setState(() {
      _subtitles = null;
      _subtitleName = '';
    });
  }

  /// 字幕面板：加载 / 已加载展示 / 清除。
  void _showSubtitlePanel() {
    _hideTimer?.cancel();
    showPlayerPanel(
      context: context,
      title: '本地字幕',
      fromRight: _fullscreen,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        final has = _subtitles != null;
        return SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (has)
              PanelOptionTile(
                title: '已加载：$_subtitleName',
                subtitle: '${_subtitles!.cues.length} 条字幕',
                selected: true,
                onTap: () {},
              ),
            PanelOptionTile(
              title: '加载 SRT 字幕…',
              subtitle: '同目录同名 .srt 亦自动匹配',
              selected: false,
              onTap: () {
                _pickSubtitle();
                setSheet(() {});
              },
            ),
            if (has)
              PanelOptionTile(
                title: '清除字幕',
                subtitle: null,
                selected: false,
                onTap: () {
                  _clearSubtitle();
                  setSheet(() {});
                },
              ),
            const SizedBox(height: 6),
            Text('支持 SRT 字幕（UTF-8 / UTF-16 编码），倍速下自动同步',
                style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                    color: Colors.white30)),
          ]),
        );
      }),
    ).then((_) => _scheduleHide());
  }

  void _showSpeedPanel() {
    _hideTimer?.cancel();
    showPlayerPanel(
      context: context,
      title: '播放速度',
      fromRight: _fullscreen,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        return SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            // 速览 chips：点选即生效，不用再翻到底部
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _NativePlayerPageState._speedSteps.map((s) {
                final sel = _speed == s;
                return InkWell(
                  onTap: () {
                    _setSpeed(s);
                    setSheet(() {});
                  },
                  borderRadius: BorderRadius.circular(
                    StyleTokens.cardRadiusOr(context, 18),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 9),
                    decoration: BoxDecoration(
                      color: sel
                          ? PlayerColors.accent.withValues(alpha: 0.22)
                          : Colors.white10,
                      borderRadius: BorderRadius.circular(
                        StyleTokens.cardRadiusOr(context, 18),
                      ),
                      border: Border.all(
                        color: sel
                            ? PlayerColors.accent
                            : Colors.white24,
                        width: sel ? 1.4 : 1,
                      ),
                    ),
                    child: Text(
                      '${trimSpeed(s)}x',
                      style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                        color: sel ? PlayerColors.accent : Colors.white,
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            ..._NativePlayerPageState._speedSteps.map((s) => PanelOptionTile(
                  title: '${trimSpeed(s)}x',
                  subtitle: s == 1.0 ? '正常速度' : null,
                  selected: _speed == s,
                  onTap: () {
                    _setSpeed(s);
                    setSheet(() {});
                  },
                )),
            const SizedBox(height: 6),
            Text('提示：画面上长按可临时 3x 快进',
                style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                    color: Colors.white30)),
          ]),
        );
      }),
    ).then((_) => _scheduleHide());
  }

  void _showFitPanel() {
    _hideTimer?.cancel();
    showPlayerPanel(
      context: context,
      title: '画面比例',
      fromRight: _fullscreen,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        return Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < _NativePlayerPageState._fitNames.length; i++)
            PanelOptionTile(
              title: _NativePlayerPageState._fitNames[i],
              subtitle: const ['保留全部画面，可能有黑边', '铺满屏幕，会裁掉边缘', '强制拉伸，可能变形'][i],
              selected: _fitIndex == i,
              onTap: () {
                setState(() => _fitIndex = i);
                _savePrefs();
                setSheet(() {});
              },
            ),
        ]);
      }),
    ).then((_) => _scheduleHide());
  }

  /// 音轨切换面板：列出多音轨（语言/标题），点选即切换。
  ///
  /// 直链含多音轨时自动显示入口；单音轨（仅 auto/no）时面板仍可打开，
  /// 展示"当前音轨"，无多余项时给出提示。
  void _showAudioTrackPanel() {
    _hideTimer?.cancel();
    showPlayerPanel(
      context: context,
      title: '音轨切换',
      fromRight: _fullscreen,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        final p = _player;
        final tracks = _audioTracks;
        final current = p?.state.track.audio;
        final list = tracks.isEmpty ? <AudioTrack>[] : tracks;
        if (list.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(14),
            child: Text('当前片源未提供多音轨',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: Colors.white38)),
          );
        }
        return Column(mainAxisSize: MainAxisSize.min, children: [
          for (final t in list)
            PanelOptionTile(
              title: t.title ?? t.language ?? '音轨 ${t.id}',
              subtitle: audioTrackSubtitle(t),
              selected: current?.id == t.id ||
                  (current?.id == 'auto' && (t.isDefault ?? false)),
              onTap: () {
                if (p != null) p.setAudioTrack(t);
                setSheet(() {});
              },
            ),
        ]);
      }),
    ).then((_) => _scheduleHide());
  }

  void _showEpisodePanel() {
    if (widget.episodes.isEmpty) return;
    _hideTimer?.cancel();
    final groups = _groupedSeasons;
    showPlayerPanel(
      context: context,
      title: '选集 · ${_episodeCountLabel()}',
      fromRight: _fullscreen,
      width: 360,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        _scrollCurrentEpisodeIntoView(); // 打开即把当前集滚进视口
        final children = <Widget>[];
        for (final g in groups) {
          if (_multiSource) {
            children.add(Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Row(children: [
                const Icon(Icons.playlist_play_rounded,
                    size: 15, color: Colors.white54),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700)),
                ),
                Text('${g.eps.length} 集',
                    style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                        color: Colors.white54)),
              ]),
            ));
          }
          children.add(Wrap(
            spacing: 8,
            runSpacing: 8,
            children: g.eps.map((e) {
              final cur = e.season == _curSeason && e.episode == _curEpisode;
              return InkWell(
                onTap: widget.resolveUrl == null
                    ? null
                    : () {
                        Navigator.of(ctx).pop();
                        if (!cur) _switchTo(e);
                      },
                borderRadius: BorderRadius.circular(
                  StyleTokens.cardRadiusOr(context, 8),
                ),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 56),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: cur
                        ? PlayerColors.accent.withValues(alpha: 0.18)
                        : Colors.white10,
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
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      fontWeight: cur ? FontWeight.w700 : FontWeight.w500,
                      color: cur ? PlayerColors.accent : Colors.white,
                    ),
                  ),
                ),
              );
            }).toList(),
          ));
          children.add(const SizedBox(height: 10));
        }
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      }),
    ).then((_) => _scheduleHide());
  }

  /// 把当前集方块滚进视口（选集面板/竖屏选集区共用）。
  /// GlobalKey 在同一个 Grid 里只能挂在一个元素上：选集面板是独立动态子树，
  /// 与竖屏面板的 _episodeGrid 不会同时挂载，天然隔离。
  void _scrollCurrentEpisodeIntoView({bool immediate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _curEpKey.currentContext;
      if (ctx == null) return;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: immediate
            ? Duration.zero
            : const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        alignment: 0.5, // 垂直居中：避免面板很高时当前集沉在视口底部边缘
      );
    });
  }

  String _downloadSubtitle() {
    final sid = widget.sourceId;
    final vid = widget.videoId;
    if (sid == null || vid == null) return '当前片源不支持下载';
    final key = '$sid/$vid/$_curSeason-$_curEpisode';
    final t = VideoDownloadManager.instance.taskOf(key);
    if (t == null) return '保存到本地，可离线播放';
    switch (t.state) {
      case 'downloading':
        final p = (t.progress * 100).round();
        return '下载中 $p%';
      case 'done':
        return '已下载 · 点击重新下载';
      case 'failed':
        final err = t.error ?? '';
        return err.isEmpty ? '下载失败 · 点击重试' : '下载失败：$err';
      case 'canceled':
        return '已取消 · 点击重试';
      default:
        return '保存到本地，可离线播放';
    }
  }

  Future<void> _startDownload() async {
    final sid = widget.sourceId;
    final vid = widget.videoId;
    if (sid == null || vid == null) {
      _toast('当前片源不支持下载');
      return;
    }
    // P0-04：**只用当前这一集已接管的真实直链**。旧实现从 widget.url 起，
    // 而 widget.url 可能是网页地址（WebView-only 源）或切集前的旧集链接，
    // 于是「下载完成」的文件是 HTML 或错误剧集。现在三级取值都要求是直链：
    // 当前播放地址 → 页面初始地址 → 重新解析；都不是直链就明确拒绝。
    String url = '';
    if (isDirectMediaUrl(_currentUrl)) url = _currentUrl;
    if (url.isEmpty && isDirectMediaUrl(widget.url)) url = widget.url;
    final resolver = widget.resolveUrl;
    if (url.isEmpty && resolver != null) {
      try {
        final resolved = await resolver(_curSeason, _curEpisode);
        if (isDirectMediaUrl(resolved)) url = resolved;
      } catch (_) {}
    }
    if (url.isEmpty) {
      _toast('未取得本集视频直链，无法下载（网页片源请在线播放）');
      return;
    }
    String referer = '';
    try {
      final u = Uri.parse(url);
      referer = '${u.scheme}://${u.host}/';
    } catch (_) {}
    await VideoDownloadManager.instance.start(
      sourceId: sid,
      videoId: vid,
      title: widget.title,
      season: _curSeason,
      episode: _curEpisode,
      url: url,
      headers: referer.isEmpty ? const {} : {'Referer': referer},
    );
    _toast('开始下载 ${widget.title} 第$_curEpisode集');
  }

  void _showMorePanel() {
    _hideTimer?.cancel();
    showPlayerPanel(
      context: context,
      title: '更多设置',
      fromRight: _fullscreen,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        return SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            PanelOptionTile(
              title: '画面比例',
              subtitle: _NativePlayerPageState._fitNames[_fitIndex],
              selected: false,
              onTap: () {
                Navigator.of(ctx).pop();
                _showFitPanel();
              },
            ),
            if (!_srAndroidOff)
              PanelOptionTile(
                title: '超分',
                subtitle:
                    '${_sr.name}${_enhance ? ' · 画质增强开' : ''}',
                selected: false,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showSrPanel();
                },
              ),
            PanelOptionTile(
              title: '音轨切换',
              subtitle: _audioTracks.length > 2
                  ? '共 ${_audioTracks.length - 2} 条音轨可选'
                  : '当前片源未提供多音轨',
              selected: false,
              onTap: () {
                Navigator.of(ctx).pop();
                _showAudioTrackPanel();
              },
            ),
            PanelOptionTile(
              title: '用网页播放',
              subtitle: '当前直链播放异常时可切换',
              selected: false,
              onTap: () {
                Navigator.of(ctx).pop();
                _fallbackWeb();
              },
            ),
            PanelOptionTile(
              title: '下载本集',
              subtitle: _downloadSubtitle(),
              selected: false,
              onTap: () {
                Navigator.of(ctx).pop();
                _startDownload();
              },
            ),
            PanelOptionTile(
              title: '画中画',
              subtitle: '缩小为悬浮小窗继续播放',
              selected: false,
              onTap: () {
                Navigator.of(ctx).pop();
                _minimizeToPip();
              },
            ),
            const Divider(color: Colors.white12, height: 20),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '片源信息\n'
                '分辨率：${_vw > 0 ? '${_vw}x$_vh' : '获取中'}\n'
                '时长：${fmtDuration(_dur)}\n'
                '手势：左右滑动进度 · 左上下亮度 · 右上下音量 · 长按 3x',
                style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                    color: Colors.white38, height: 1.6),
              ),
            ),
          ]),
        );
      }),
    ).then((_) => _scheduleHide());
  }
}
