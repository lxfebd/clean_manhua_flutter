import 'comic_item.dart';

/// 视频详情与剧集模型（P2-07）。原 `sources/video_source.dart` re-export。
class VideoEpisode {
  final int season;
  final int episode;
  final String title;
  /// 播放页剧集 id（部分源播放链接用剧集 id 而非集号，如稀饭新站 /anime/{id}/play/{epid}）。
  /// 为 null 时按 [episode] 兜底。
  final int? epid;
  VideoEpisode(this.season, this.episode, this.title, {this.epid});
}

class VideoDetail {
  final ComicItem video;
  final List<VideoEpisode> episodes;
  final String? description;
  final String? cover;
  final String? area; // 地区
  final String? year;
  final String? type; // TV / 剧场版 / OVA
  /// 配音/语言（如「日语」「国语」），详情页展示用。
  final String? lang;
  /// 标签列表（如 恋爱 / 搞笑 / 奇幻），详情页展示用。
  final List<String> tags;
  /// 播放源（线路）名称映射：key 为 [VideoEpisode.season]（1 基），
  /// value 为源名（如「稀饭新番主线-1」）。为 null 或缺失某 key 时按「线路 N」兜底。
  final Map<int, String>? sourceNames;
  VideoDetail(this.video, this.episodes,
      {this.description,
      this.cover,
      this.area,
      this.year,
      this.type,
      this.lang,
      this.tags = const [],
      this.sourceNames});
}
