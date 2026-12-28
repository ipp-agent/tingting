import '../models.dart';
import 'bilibili_source.dart';
import 'cms_audio_source.dart';
import 'cnradio_source.dart';
import 'cctv_source.dart';
import 'local_source.dart';
import 'podcast_source.dart';
import 'psmp3_source.dart';
import 'rss_source.dart';
import 'source.dart';
import 'tingtingfm_source.dart';
import 'webdav_source.dart';
import 'ximalaya_source.dart';
import 'ytysxs_source.dart';

/// 数据源注册表：这里列出的是「源仓库」里可添加的实现。
///
/// 应用仍然**不内置任何音频内容**，也不默认启用任何源：
/// 1) 下列实现只描述各自站点的公开接口，是否添加由用户在源仓库里决定；
/// 2) 用户还可以用 JSON 规则（`presets/` 或自己写）和 ZIP/JS 插件接入任意站点；
/// 3) 需要账号的源（B 站 / 喜马拉雅）走应用内 WebView 登录，用使用者自己的账号。
class SourceRegistry {
  SourceRegistry({List<ContentSource>? sources})
    : _sources =
          sources ??
          <ContentSource>[
            CustomRssSource(),
            PodcastSource(),
            YtysxsSource(),
            Psmp3Source(),
            NianYinSource(),
            YouTingSource(),
            CctvSource(),
            CnRadioSource(),
            TingTingFmSource(),
            WebDavSource(),
            LocalSource(),
            // 两个需要账号的「高级源」：注册但默认不启用，用户在源仓库
            // 主动添加后才出现在搜索/目录里。
            BilibiliSource(),
            XimalayaSource(),
          ];

  final List<ContentSource> _sources;

  List<ContentSource> get sources => List<ContentSource>.unmodifiable(_sources);

  /// 注册一个独立实现；同 id 时替换旧实例，避免热重载后重复出现。
  void register(ContentSource source) {
    _sources.removeWhere((ContentSource item) => item.id == source.id);
    _sources.add(source);
  }

  /// 用一组新实例替换某个前缀的源（自定义书源 / 动态规则源用）。
  void replaceByPrefix(String prefix, List<ContentSource> items) {
    _sources.removeWhere(
      (ContentSource source) => source.id.startsWith(prefix),
    );
    _sources.addAll(items);
  }

  void configure(SourceContext context) {
    for (final source in _sources) {
      source.configure(context);
    }
  }

  ContentSource? get(String id) {
    for (final source in _sources) {
      if (source.id == id) return source;
    }
    return null;
  }
}
