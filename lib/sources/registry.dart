import '../models.dart';
import 'bilibili_source.dart';
import 'kuwo_source.dart';
import 'librivox_source.dart';
import 'local_source.dart';
import 'maccms_source.dart';
import 'missevan_source.dart';
import 'netease_radio_source.dart';
import 'podcast_source.dart';
import 'qtfm_source.dart';
import 'radio_source.dart';
import 'rss_source.dart';
import 'source.dart';
import 'tingshuwang_source.dart';
import 'webdav_source.dart';
import 'ximalaya_source.dart';

/// 数据源注册表。新增数据源只需在这里注册一个实现。
class SourceRegistry {
  SourceRegistry({List<ContentSource>? sources})
    : _sources =
          sources ??
          <ContentSource>[
            RadioSource(),
            BilibiliSource(),
            XimalayaSource(),
            KuwoSource(),
            QtfmSource(),
            MissevanSource(),
            NeteaseRadioSource(),
            LibriVoxSource(),
            PodcastSource(),
            XimalayaRssSource(),
            XiaoyuzhouSource(),
            CustomRssSource(),
            MacCmsSource(tingvipSite),
            MacCmsSource(tongdianhuaSite),
            MacCmsSource(qmtswSite),
            TingshuwangSource(),
            WebDavSource(),
            LocalSource(),
          ];

  final List<ContentSource> _sources;

  List<ContentSource> get sources => List<ContentSource>.unmodifiable(_sources);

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
