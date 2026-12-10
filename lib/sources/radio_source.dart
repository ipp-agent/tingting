import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 电台直播数据源。
///
/// 内容来自 radio-browser.info 的公开目录（社区维护，按点击量排序，标了
/// `hidebroken` 过滤掉探测失败过的流）。中国大陆的电台条目大多直接指向
/// 蜻蜓 / 央广 / 阿基米德的公开直播流，播放时按直播处理：没有总时长、
/// 不能拖动进度，也不写收听历史。
class RadioSource extends ContentSource {
  RadioSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  static const String apiHost = 'https://de1.api.radio-browser.info';

  /// 分类名 → radio-browser 的 tag（空字符串表示不限）。
  static const Map<String, String> siteCategories = <String, String>{
    '全部': '',
    '新闻': 'news',
    '音乐': 'music',
    '交通': 'traffic',
    '文艺': 'culture',
    '娱乐': 'entertainment',
    '资讯': 'information',
  };

  @override
  String get id => 'radio';

  @override
  String get name => '电台直播';

  @override
  String get description => '新闻、音乐、交通广播的公开直播流，点开即听，支持后台播放与定时关闭。';

  @override
  String get group => '电台直播';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => siteCategories.keys.toList(growable: false);

  @override
  void configure(SourceContext context) {}

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String word = keyword.trim();
    if (word.isEmpty || page > 1) return <Book>[];
    final List<dynamic> data = await _http.getJsonList(
      _uri(<String, String>{'name': word}),
    );
    return _parse(data, category: '搜索：$word');
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    if (page > 1) return <Book>[];
    final String name = siteCategories.containsKey(category)
        ? category
        : siteCategories.keys.first;
    final String tag = siteCategories[name]!;
    final List<dynamic> data = await _http.getJsonList(
      _uri(<String, String>{if (tag.isNotEmpty) 'tag': tag}),
    );
    return _parse(data, category: name);
  }

  @override
  Future<Book> detail(Book book) async {
    // 电台只有一路直播流，进详情页不需要再请求。
    if (book.chapters.isNotEmpty) return book;
    final String? stream = book.extra['stream'] as String?;
    if (stream == null || stream.isEmpty) return book;
    return book.copyWith(chapters: <Chapter>[_chapterOf(book.rawId, stream)]);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String? stream =
        chapter.extra['audio'] as String? ??
        chapter.url ??
        book.extra['stream'] as String?;
    if (stream == null || stream.isEmpty) {
      throw Exception('这个电台没有可用的直播地址');
    }
    final String codec = (book.extra['codec'] as String? ?? '').toUpperCase();
    return Playable(
      kind: PlayableKind.audio,
      url: stream,
      live: true,
      mimeType: codec.contains('AAC') ? 'audio/aac' : 'audio/mpeg',
      headers: const <String, String>{
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
      },
    );
  }

  Uri _uri(Map<String, String> extra) {
    return Uri.parse('$apiHost/json/stations/search').replace(
      queryParameters: <String, String>{
        'countrycode': 'CN',
        'hidebroken': 'true',
        'limit': '120',
        'order': 'clickcount',
        'reverse': 'true',
        ...extra,
      },
    );
  }

  List<Book> _parse(List<dynamic> data, {required String category}) {
    final List<Book> books = <Book>[];
    final Set<String> seenIds = <String>{};
    // 同一个频率常有多条镜像（不同 stationuuid、同一个流），按名称去重。
    final Set<String> seenNames = <String>{};
    for (final dynamic raw in data) {
      final Book? book = parseStation(raw, category: category);
      if (book == null) continue;
      if (!seenIds.add(book.id)) continue;
      final String key = book.title.toLowerCase().replaceAll(' ', '');
      if (!seenNames.add(key)) continue;
      books.add(book);
    }
    return books;
  }

  /// 解析单个电台条目。公开方法便于单元测试直接喂 JSON。
  static Book? parseStation(dynamic raw, {required String category}) {
    if (raw is! Map<String, dynamic>) return null;
    final String uuid = (raw['stationuuid'] as String? ?? '').trim();
    final String title = TextUtils.stripHtml(
      (raw['name'] as String? ?? '').trim(),
    ).trim();
    final String resolved = (raw['url_resolved'] as String? ?? '').trim();
    final String fallback = (raw['url'] as String? ?? '').trim();
    final String stream = resolved.isNotEmpty ? resolved : fallback;
    if (title.isEmpty || uuid.isEmpty) return null;
    if (!stream.startsWith('http')) return null;
    // 电视台伴音不是电台，过滤掉。
    if (title.contains('伴音')) return null;

    final String tags = (raw['tags'] as String? ?? '').trim();
    final int bitrate = (raw['bitrate'] as num?)?.toInt() ?? 0;
    final String codec = (raw['codec'] as String? ?? '').trim();
    final String favicon = (raw['favicon'] as String? ?? '').trim();
    final String detail = <String>[
      if (tags.isNotEmpty) tags.split(',').take(3).join(' · '),
      if (bitrate > 0) '${bitrate}kbps',
      if (codec.isNotEmpty && codec.toUpperCase() != 'UNKNOWN') codec,
    ].join(' · ');

    return Book.create(
      sourceId: 'radio',
      rawId: uuid,
      title: title,
      coverUrl: favicon.startsWith('http') ? favicon : '',
      description: detail,
      category: category,
      chapters: <Chapter>[_chapterOf(uuid, stream)],
      extra: <String, dynamic>{'live': true, 'stream': stream, 'codec': codec},
    );
  }

  static Chapter _chapterOf(String rawId, String stream) => Chapter(
    id: '$rawId:live',
    title: '正在直播',
    url: stream,
    extra: <String, dynamic>{'audio': stream, 'live': true},
  );
}
