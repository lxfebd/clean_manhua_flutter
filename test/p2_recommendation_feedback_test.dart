import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingmanxia/net/local_store.dart';
import 'package:xingmanxia/utils/local_recommender.dart';
import 'package:xingmanxia/utils/recommendation_feedback_store.dart';

/// P2-23：负反馈持久、可撤销；关闭推荐后不再发起推荐搜索。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('xm_rec_feedback').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        if (call.method == 'getApplicationSupportDirectory') return tempDir;
        return null;
      },
    );
    LocalStore.resetForTest();
    RecommendationFeedbackStore.resetForTest();
  });

  tearDown(() {
    try {
      Directory(tempDir).deleteSync(recursive: true);
    } catch (_) {}
  });

  test('不感兴趣与减少作者：写盘持久，撤销后移除', () async {
    await RecommendationFeedbackStore.blockWork('dm5', 'c1');
    await RecommendationFeedbackStore.blockAuthor('作者甲');

    // 强制重读磁盘，验证不是只改了内存。
    RecommendationFeedbackStore.resetForTest();
    expect(await RecommendationFeedbackStore.blockedWorks(), {'dm5/c1'});
    expect(await RecommendationFeedbackStore.blockedAuthors(), {'作者甲'});

    await RecommendationFeedbackStore.unblockWork('dm5/c1');
    await RecommendationFeedbackStore.unblockAuthor('作者甲');
    RecommendationFeedbackStore.resetForTest();
    expect(await RecommendationFeedbackStore.blockedWorks(), isEmpty);
    expect(await RecommendationFeedbackStore.blockedAuthors(), isEmpty);
  });

  test('关闭推荐：直接返回空，不触碰源列表/搜索', () async {
    await RecommendationFeedbackStore.setEnabled(false);
    RecommendationFeedbackStore.resetForTest();
    expect(await RecommendationFeedbackStore.isEnabled(), isFalse);

    final history = [
      const HistoryEntry(
        book: Bookmark(sourceId: 's', comicId: 'c', name: 'n', pic: 'p', author: 'a'),
        chapterId: 'ch',
        chapterTitle: 'ch',
        timestamp: 1,
      ),
    ];
    // 没有初始化 SourceManager 插件；若实现仍去读源/搜索，这里会直接炸。
    final out = await LocalRecommender.recommend(history: history);
    final fallback = await LocalRecommender.fallbackRanking();
    expect(out, isEmpty);
    expect(fallback, isEmpty);
  });

  test('负反馈存储没有任何网络上传代码', () {
    final src = File('lib/utils/recommendation_feedback_store.dart')
        .readAsStringSync();
    expect(src.contains('Net.'), isFalse);
    expect(src.contains('http://'), isFalse);
    expect(src.contains('https://'), isFalse);
    expect(src.contains('post('), isFalse);
  });
}
