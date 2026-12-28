import '../models.dart';
import 'bilibili_source.dart';
import 'local_source.dart';
import 'rss_source.dart';
import 'source.dart';
import 'webdav_source.dart';
import 'ximalaya_source.dart';

/// 数据源注册表：这里列出的是「源仓库」里可添加的实现。
///
/// 应用只是空壳：**出厂一个内容源都没有**。
/// 内容源全部来自
/// 1) GitHub 仓库 `presets/` 里的预设 JSON 规则（源仓库页联网拉取）；
/// 2) 用户自己写的自定义规则（设置 → 书源 → 源仓库 → 我的书源）。
/// 这里只保留用户自有存储类的基础源（本地音频 / WebDAV / 自己的 RSS 订阅）。
class SourceRegistry {
  SourceRegistry({List<ContentSource>? sources})
    : _sources =
          sources ??
          <ContentSource>[
            CustomRssSource(),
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
