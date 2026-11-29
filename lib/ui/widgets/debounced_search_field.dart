import 'dart:async';

import 'package:flutter/material.dart';

import '../tokens.dart';

/// 局部状态搜索框（P2-06）。
///
/// 输入文字与清除按钮的显隐由组件自己维护，不再让父页面为了「显示一个
/// 叉号」整页 setState。过滤回调做短防抖，快速输入 20 个字符只触发少量
/// 重算；清除立即回调，不等防抖。
class DebouncedSearchField extends StatefulWidget {
  final String hintText;
  final ValueChanged<String> onChanged;
  final Duration delay;

  const DebouncedSearchField({
    super.key,
    required this.hintText,
    required this.onChanged,
    this.delay = const Duration(milliseconds: 120),
  });

  @override
  State<DebouncedSearchField> createState() => _DebouncedSearchFieldState();
}

class _DebouncedSearchFieldState extends State<DebouncedSearchField> {
  final _controller = TextEditingController();
  Timer? _timer;
  bool _hasText = false;

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String value) {
    setState(() => _hasText = value.isNotEmpty);
    _timer?.cancel();
    _timer = Timer(widget.delay, () => widget.onChanged(value));
  }

  void _clear() {
    _timer?.cancel();
    _controller.clear();
    setState(() => _hasText = false);
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: _controller,
      onChanged: _changed,
      style: Theme.of(context)
          .textTheme
          .bodyMedium
          ?.copyWith(color: scheme.onSurface),
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hintText,
        hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: scheme.onSurface.withValues(alpha: 0.4),
            ),
        prefixIcon: Icon(
          Icons.search_rounded,
          size: 18,
          color: scheme.onSurface.withValues(alpha: 0.5),
        ),
        suffixIcon: _hasText
            ? IconButton(
                tooltip: '清除',
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: _clear,
              )
            : null,
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(R.control),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
