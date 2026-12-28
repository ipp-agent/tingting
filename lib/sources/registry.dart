import '../models.dart';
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
import 'ytysxs_source.dart';

/// 数据源注册表：这里列出的是「源仓库」里可添加的实现。
///
/// 应用仍然**不内置任何音频内容**，也不默认启用任何源：
/// 1) 下列实现只描述各自站点的公开接口，是否添加由用户在源仓库里决定；
/// 2) 用户还可以用 JSON 规则（`presets/` 或自己写）和 ZIP/JS 插件接入其他站点。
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
          ];

  final List<ContentSource> _sources;
  SourceContext? _context;

  List<ContentSource> get sources => List<ContentSource>.unmodifiable(_sources);

  /// 注册一个独立实现；同 id 时替换旧实例，避免热重载后重复出现。
  void register(ContentSource source) {
    _sources.removeWhere((ContentSource item) => item.id == source.id);
    final SourceContext? context = _context;
    if (context != null) source.configure(context);
    _sources.add(source);
  }

  /// 用一组新实例替换某个前缀的源（自定义书源 / 动态规则源用）。
  void replaceByPrefix(String prefix, List<ContentSource> items) {
    _sources.removeWhere(
      (ContentSource source) => source.id.startsWith(prefix),
    );
    final SourceContext? context = _context;
    if (context != null) {
      for (final ContentSource source in items) {
        source.configure(context);
      }
    }
    _sources.addAll(items);
  }

  void configure(SourceContext context) {
    _context = context;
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
