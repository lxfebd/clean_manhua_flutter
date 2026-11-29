// 这些 part 文件是宿主 State 的 UI/手势扩展，仍在同一 library 内；
// setState 只更新宿主，不存在跨对象误用。
// ignore_for_file: invalid_use_of_protected_member

part of 'native_player_page.dart';

/// 播放器手势层（P2-08）。
///
/// 只搬移手势处理，不改 Player/VideoController 生命周期；
/// 状态仍归宿主 State，避免拆成两套播放状态机。
extension _NativePlayerGestures on _NativePlayerPageState {
  void _onVerticalStart(DragStartDetails d, Size size) {
    if (_locked) return;
    final left = d.localPosition.dx < size.width / 2;
    _gesture = left ? _Gesture.brightness : _Gesture.volume;
    _gestureStartValue = left ? _brightness : _volume;
    _showHud(_gesture);
  }

  void _onVerticalUpdate(DragUpdateDetails d, Size size) {
    if (_locked || _gesture == _Gesture.none || _gesture == _Gesture.seek) {
      return;
    }
    // 竖屏小窗只有两百来像素高，若按窗口高度换算会灵敏到没法微调，
    // 所以统一以屏幕高度为标尺（见 verticalGestureDelta）。
    final refH =
        (_fullscreen ? size.height : MediaQuery.of(context).size.height);
    final delta = verticalGestureDelta(d.primaryDelta!, refH);
    if (_gesture == _Gesture.brightness) {
      final lo = _brightnessNative ? _NativePlayerPageState._minBrightness : _NativePlayerPageState._minMaskBrightness;
      final nv = verticalGestureValue(_gestureStartValue, delta, lo);
      setState(() => _brightness = nv);
      _gestureStartValue = nv;
      _applyBrightness(nv);
    } else {
      final nv = verticalGestureValue(_gestureStartValue, delta, 0.0);
      setState(() => _volume = nv);
      _gestureStartValue = nv;
      _applyVolume(nv);
    }
  }

  void _onVerticalEnd(DragEndDetails d) {
    // 系统亮度由系统自己记忆，只有遮罩兜底模式才需要本地持久化
    if (_gesture == _Gesture.brightness && !_brightnessNative) _savePrefs();
    _hideHud();
  }

  void _onHorizontalStart(DragStartDetails d) {
    if (_locked || _dur <= Duration.zero) return;
    // 拖拽 seek 时暂停播放，松手自动续播（避免拖拽中画面跳变/声音噪声）
    _pauseBeforeSeek = _playing;
    if (_pauseBeforeSeek) _player?.pause();
    _gesture = _Gesture.seek;
    _seekStart = _pos;
    _seekTarget = _pos;
    _showHud(_Gesture.seek, keep: false);
  }

  void _onHorizontalUpdate(DragUpdateDetails d, Size size) {
    if (_locked || _gesture != _Gesture.seek) return;
    final t = horizontalSeekTarget(
      from: _seekTarget,
      dx: d.primaryDelta!,
      width: size.width,
      dur: _dur,
    );
    setState(() => _seekTarget = t);
    // 拖拽过程中持续重置自动隐藏计时器，避免中央进度预览在手势中途消失
    // （_showHud 默认 keep=true 会一直挂住，见下方 keep:false 修复）。
    _showHud(_Gesture.seek, keep: false);
  }

  void _onHorizontalEnd(DragEndDetails d) {
    if (_gesture == _Gesture.seek) {
      _seekTo(_seekTarget);
      // 拖拽前在播放 → 松手续播
      if (_pauseBeforeSeek) _player?.play();
    }
    _pauseBeforeSeek = false;
    _hideHud();
  }

  void _onLongPressStart() {
    if (_locked || !_playing) return;
    _speedBeforeBoost = _speed;
    setState(() => _boosting = true);
    _player?.setRate(_NativePlayerPageState._boostRate);
  }

  void _onLongPressEnd() {
    if (!_boosting) return;
    setState(() => _boosting = false);
    _player?.setRate(_speedBeforeBoost);
  }

  void _onDoubleTap(Size size) {
    if (_locked) return;
    final x = _lastTapPos.dx;
    final now = DateTime.now();
    final side = seekTapSide(x, size.width);
    if (side == 0) {
      _togglePlay();
      _tapStreak = 0;
      _tapSide = 0;
      return;
    }
    if (side == _tapSide &&
        now.difference(_lastDoubleTapAt).inMilliseconds <= 800) {
      _tapStreak++;
    } else {
      _tapStreak = 1;
      _tapSide = side;
    }
    _lastDoubleTapAt = now;
    // 连点累计幅度：第 1 次 10s，之后每次 +10s，上限 60s
    final amount = tapSeekSeconds(_tapStreak);
    _seekBy(side == 1 ? -amount : amount);
  }
}
