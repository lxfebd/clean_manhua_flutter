import 'package:flutter/foundation.dart';

import '../net/local_store.dart';

/// 推荐负反馈与开关的本地持久化（P2-23）。
///
/// 只存用户明确给出的「不感兴趣 / 减少此作者」与媒介开关，
/// 不上传、不附带行为日志。所有操作都可撤销。
class RecommendationFeedbackStore {
  RecommendationFeedbackStore._();

  static const _feedbackKey = 'recommendation_feedback';
  static const _enabledKey = 'recommendations_enabled';

  static Set<String> _blockedWorks = {};
  static Set<String> _blockedAuthors = {};
  static bool _enabled = true;
  static bool _loaded = false;

  static Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await LocalStore.readJson(_feedbackKey);
      if (raw is Map) {
        _blockedWorks = (raw['works'] as List? ?? const [])
            .map((e) => '$e')
            .toSet();
        _blockedAuthors = (raw['authors'] as List? ?? const [])
            .map((e) => '$e')
            .toSet();
      }
      final enabled = await LocalStore.readJson(_enabledKey);
      if (enabled is bool) _enabled = enabled;
    } catch (_) {
      // 损坏时保持默认，不影响首页其它功能。
    }
  }

  static Future<void> _save() async {
    await LocalStore.writeJson(_feedbackKey, {
      'works': _blockedWorks.toList()..sort(),
      'authors': _blockedAuthors.toList()..sort(),
    });
  }

  static Future<bool> isEnabled() async {
    await _ensureLoaded();
    return _enabled;
  }

  static Future<void> setEnabled(bool value) async {
    await _ensureLoaded();
    _enabled = value;
    await LocalStore.writeJson(_enabledKey, value);
  }

  static Future<Set<String>> blockedWorks() async {
    await _ensureLoaded();
    return Set.unmodifiable(_blockedWorks);
  }

  static Future<Set<String>> blockedAuthors() async {
    await _ensureLoaded();
    return Set.unmodifiable(_blockedAuthors);
  }

  static Future<void> blockWork(String sourceId, String itemId) async {
    await _ensureLoaded();
    _blockedWorks.add('$sourceId/$itemId');
    await _save();
  }

  static Future<void> unblockWork(String key) async {
    await _ensureLoaded();
    _blockedWorks.remove(key);
    await _save();
  }

  static Future<void> blockAuthor(String author) async {
    await _ensureLoaded();
    final a = author.trim();
    if (a.isEmpty) return;
    _blockedAuthors.add(a);
    await _save();
  }

  static Future<void> unblockAuthor(String author) async {
    await _ensureLoaded();
    _blockedAuthors.remove(author);
    await _save();
  }

  @visibleForTesting
  static void resetForTest() {
    _blockedWorks = {};
    _blockedAuthors = {};
    _enabled = true;
    _loaded = false;
  }
}
