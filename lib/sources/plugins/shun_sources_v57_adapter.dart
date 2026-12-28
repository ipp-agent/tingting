import '../bilibili_source.dart';
import '../cctv_source.dart';
import '../cms_audio_source.dart';
import '../cnradio_source.dart';
import '../dynamic/dynamic_source.dart';
import '../dynamic/source_rule.dart';
import '../podcast_source.dart';
import '../psmp3_source.dart';
import '../source.dart';
import '../tingtingfm_source.dart';
import '../ximalaya_source.dart';
import '../ytysxs_source.dart';
import 'plugin_package.dart';
import 'shun_22ting_source.dart';
import 'shun_baijiajiangtan_source.dart';
import 'shun_bookan_source.dart';
import 'shun_cctv_audio_source.dart';
import 'shun_cctv_news_source.dart';
import 'shun_diantaiwang_source.dart';
import 'shun_kuwo_source.dart';
import 'shun_lrts_source.dart';
import 'shun_netease_podcast_source.dart';
import 'shun_page_bar_source.dart';
import 'shun_pingshu5_source.dart';
import 'shun_shuyin_fm_source.dart';
import 'shun_tingshuwang_source.dart';
import 'shun_tingyou_source.dart';
import 'shun_tingzhongguo_source.dart';
import 'shun_vbus_source.dart';
import 'shun_xinli_fm_source.dart';
import 'shun_yuntu_source.dart';

/// Maps ShunSources 5.7 sources with a native implementation in this app.
///
/// The remaining scripts use Shun's synchronous host API and are not passed to
/// the asynchronous JS plugin engine.
class ShunSourcesV57Adapter {
  const ShunSourcesV57Adapter._();

  static const String bilibiliId = 'shun_bilibili';
  static const String ximalayaId = 'shun_ximalaya';
  static const String testMessage =
      '识别到 ShunSources 5.7：已适配哔哩哔哩、喜马拉雅、听中国、懒人听书、网易云播客、百家讲坛、书音 FM、央视直播、'
      '央视听音、心理 FM、念音网、有听网、乐听吧、米听书、囧贼听书网、'
      '博看有声、云图有声、酷我畅听、听友听书、新闻联播、单田芳评书网、一夜幻听、听书网、电台网、声音巴士、Apple 播客、云听、'
      '全球电台、听听 FM、悦听有声书和评书随身听；'
      '包内其余源暂未适配。';

  static const Map<String, List<String>> _requiredSourceIds =
      <String, List<String>>{
        'api.js': <String>[
          'c893546d95f84db194046bd8de5dbcbb',
          'f5b0d8e27a3c4169b4e2c70d9a61f8b3',
          '6e2f9a8c41b74d0e9c35a7d1f08b6e42',
          'c98a21452583434da5cfef8be16b71d6',
          'ab0a5474cd6a40e3ba65045addad390a',
          '502efedf0613460a9967d9e86ce2b24c',
          'a6d1c3f08b2e4759b8e0f4a27c915d36',
          'b3a8f6d1c27e4f95a0d4e8b6c19f3a57',
          'e8c2a5d47f1b4936b0d7a3c9e6f41b05',
          '4a3ed84e5cf841609ed4d7f790fc7fbf',
          '9d3c7a15e8b24f60a1c5d79e3b04f862',
          '7c4e1b9d5a2f48e3b6d0a9c3e5f17d28',
        ],
        'ximalaya.js': <String>['6e2b9c4d8a1f4d37b5c0e73a9f1d2b64'],
        'cctv.js': <String>['5b2e9c7a41d84f0e9a3c6d18e7f2b045'],
        'cms.js': <String>[
          'd87f1316fa2e41a299074e2b0c086a17',
          'c3c5bdc9145c4200a38e9a3558861e98',
          'f04408546017411c890d4d72325a67ec',
          '63a4f98615394edea416ba5fd15b569d',
          'c1bf15e52e0841a1bc621a0a18bdeaea',
          '488676f5ccf8455aa7770cbd197fd500',
        ],
        'sites.js': <String>[
          '966475a6c66a47408449a6cfa7696fb0',
          'accbef4f823c4cc9ae76ba24688c67f6',
          '405d26b44ad24b25a450ede64bac682f',
          'f2b9d4a61c7e48f3a5d08e3b7c1a9d54',
          'c9e4f7a20b6d4183a7f5d02e8b3c6a19',
        ],
        'podcast.js': <String>['24d2503a8b32407fab5ca4a348666e15'],
        'radio.js': <String>[
          'c5a8e1f27b3d4c90a6e4d82f1b7c3e59',
          '564dc6f02740417b99ec2876d5463a71',
        ],
        'tingtingfm.js': <String>['704f356ff05c47b9a872f50d3216e8a5'],
        'ytysxs.js': <String>['83a7db674cf84d38b4a75806a4eb86d2'],
        'zblog.js': <String>['a20ead64890d4b1b8fd2a6e5d7b21d43'],
      };

  static bool supports(PluginPackage package) {
    if (package.manifest.name != 'ShunSources' ||
        package.manifest.version != '5.7') {
      return false;
    }

    final Map<String, PluginScript> scripts = <String, PluginScript>{
      for (final PluginScript script in package.scripts)
        script.path.split('/').last.toLowerCase(): script,
    };
    for (final MapEntry<String, List<String>> entry
        in _requiredSourceIds.entries) {
      final PluginScript? script = scripts[entry.key];
      if (script == null ||
          entry.value.any((String id) => !script.code.contains(id))) {
        return false;
      }
    }
    return true;
  }

  static List<ContentSource>? adapt(PluginPackage package) {
    if (!supports(package)) return null;
    return <ContentSource>[
      BilibiliSource(sourceId: bilibiliId),
      XimalayaSource(sourceId: ximalayaId),
      ShunTingZhongguoSource(),
      ShunLrtsSource(),
      ShunNeteasePodcastSource(),
      ShunBaijiajiangtanSource(),
      ShunShuyinFmSource(),
      ShunBookanSource(),
      ShunYuntuSource(),
      _ShunCctvSource(),
      ShunCctvAudioSource(),
      ShunXinliFmSource(),
      _ShunNianYinSource(),
      _ShunYouTingSource(),
      _ShunLetingSource(),
      _ShunMitingSource(),
      _ShunJiongzeiSource(),
      Shun22TingSource(),
      ShunPingshu5Source(),
      ShunTingshuwangSource(),
      ShunDiantaiwangSource(),
      ShunVbusSource(),
      _ShunPodcastSource(),
      _ShunCloudRadioSource(),
      _ShunGlobalRadioSource(),
      _ShunTingTingFmSource(),
      _ShunYtysxsSource(),
      _ShunPsmp3Source(),
      ShunKuwoSource(),
      ShunCctvNewsSource(),
      ShunTingyouSource(),
    ];
  }
}

class _ShunCctvSource extends CctvSource {
  @override
  String get id => 'shun_cctv_live';
}

class _ShunNianYinSource extends NianYinSource {
  @override
  String get id => 'shun_nianyin';
}

class _ShunYouTingSource extends YouTingSource {
  @override
  String get id => 'shun_youting';
}

class _ShunLetingSource extends ShunPageBarSource {
  _ShunLetingSource()
    : super(
        id: 'shun_leting8',
        name: '乐听吧',
        site: 'https://www.leting8.com/',
        description: '乐听吧公开听书目录。',
      );
}

class _ShunMitingSource extends ShunPageBarSource {
  _ShunMitingSource()
    : super(
        id: 'shun_ting78',
        name: '米听书',
        site: 'https://www.ting78.com/',
        description: '米听书公开听书目录。',
        categoryPaths: _mitingCategories,
      );

  static const Map<String, String> _mitingCategories = <String, String>{
    '玄幻': 'books/1.html',
    '言情': 'books/2.html',
    '都市': 'books/3.html',
    '恐怖': 'books/4.html',
    '惊悚': 'books/5.html',
    '推理': 'books/6.html',
    '武侠': 'books/7.html',
    '历史': 'books/8.html',
    '军事': 'books/9.html',
    '穿越': 'books/10.html',
    '科幻': 'books/11.html',
    '网游': 'books/12.html',
    '评书': 'books/13.html',
    '戏曲': 'books/14.html',
    '笑话': 'books/15.html',
    '儿童': 'books/16.html',
    '财经': 'books/18.html',
    '诗歌': 'books/19.html',
    '文学': 'books/20.html',
    '粤语': 'books/21.html',
    '经典': 'books/22.html',
    '相声小品': 'books/23.html',
    '百家讲坛': 'books/24.html',
  };
}

class _ShunJiongzeiSource extends ShunPageBarSource {
  _ShunJiongzeiSource()
    : super(
        id: 'shun_jiongzei',
        name: '囧贼听书网',
        site: 'https://jiongzei.com/',
        description: '囧贼听书网公开听书目录。',
      );
}

class _ShunPodcastSource extends PodcastSource {
  @override
  String get id => 'shun_apple_podcast';

  @override
  String get name => 'Apple博客';
}

class _ShunCloudRadioSource extends CnRadioSource {
  @override
  String get id => 'shun_cloud_radio';

  @override
  String get name => '云听';
}

class _ShunGlobalRadioSource extends DynamicSource {
  _ShunGlobalRadioSource()
    : super(
        _globalRadioRule,
        idPrefix: 'shun_',
      );

  static const SourceRule _globalRadioRule = SourceRule(
    id: 'global_radio',
    name: '全球电台',
    group: '广播',
    description: 'Radio Browser 全球网络电台目录。',
    home: 'https://de1.api.radio-browser.info',
    categories: <String, String>{
      '中国电台':
          '/json/stations/search?limit=50&hidebroken=true&order=clickcount&reverse=true&countrycode=CN',
      '新闻':
          '/json/stations/search?limit=50&hidebroken=true&order=clickcount&reverse=true&countrycode=CN&tag=news',
      '音乐':
          '/json/stations/search?limit=50&hidebroken=true&order=clickcount&reverse=true&countrycode=CN&tag=music',
    },
    catalog: ListRule(
      url: '{category}',
      items: r'$',
      id: r'$.stationuuid',
      title: r'$.name',
      author: r'$.country',
      cover: r'$.favicon',
      description: r'$.tags',
    ),
    search: ListRule(
      url: '/json/stations/search?name={keyword}&limit=30&hidebroken=true',
      items: r'$',
      id: r'$.stationuuid',
      title: r'$.name',
      author: r'$.country',
      cover: r'$.favicon',
      description: r'$.tags',
    ),
    detail: DetailRule(
      url: '/json/stations/byuuid/{id}',
      chapters: r'$[0]',
      chapterId: r'$.stationuuid',
      chapterTitle: r'$.name',
    ),
    play: PlayRule(audio: r'$.url_resolved'),
  );
}

class _ShunTingTingFmSource extends TingTingFmSource {
  @override
  String get id => 'shun_tingtingfm';
}

class _ShunYtysxsSource extends YtysxsSource {
  @override
  String get id => 'shun_ytysxs';
}

class _ShunPsmp3Source extends Psmp3Source {
  @override
  String get id => 'shun_psmp3';
}
