import '../models.dart';
import '../services/http_client.dart';
import '../services/rss.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 通过 Apple/iTunes 公开播客目录搜索节目，再读取创作者公开的 RSS。
class PodcastSource extends ContentSource {
  @override
  String get group => '播客与订阅';

  PodcastSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  static const List<String> featuredFeeds = <String>[
    'https://feed.xyzfm.space/yqmvctflkkxt', // 打鱼晒网
    'https://feed.xyzfm.space/n8jjqkwx3dgc', // 嗑嗑科学
    'https://feed.xyzfm.space/rajqtlugb7pm', // 我们侃片
    'http://www.ximalaya.com/album/53368855.xml', // 睡前听书（公开 RSS）
  ];

  @override
  String get id => 'podcast';

  @override
  String get name => '播客搜索';

  @override
  String get description => '基于 Apple 公开播客目录 + RSS，创作者主动公开的内容。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => const <String>['中文播客', '有声书', '人文', '故事'];

  bool acceptFeed(String feedUrl) => true;

  Future<List<Book>> searchItunes(String keyword, {int page = 1}) async {
    if (keyword.trim().isEmpty) return <Book>[];
    final json = await _http.getJson(
      Uri.https('itunes.apple.com', '/search', <String, dynamic>{
        'term': keyword.trim(),
        'country': 'cn',
        'media': 'podcast',
        'entity': 'podcast',
        'limit': 20,
      }),
    );
    final results = json['results'];
    if (results is! List) return <Book>[];
    return results
        .map((dynamic raw) {
          final item = raw as Map;
          final feedUrl = '${item['feedUrl'] ?? ''}';
          final cover =
              '${item['artworkUrl600'] ?? item['artworkUrl100'] ?? ''}';
          return Book.create(
            sourceId: id,
            rawId: feedUrl,
            title: '${item['collectionName'] ?? item['trackName'] ?? ''}',
            author: '${item['artistName'] ?? ''}',
            coverUrl: TextUtils.fixUrl(cover),
            description: item['genres']?.toString() ?? '',
            sourceUrl: '${item['collectionViewUrl'] ?? feedUrl}',
            category: '播客',
            extra: <String, dynamic>{'feedUrl': feedUrl},
          );
        })
        .where((Book book) => book.rawId.isNotEmpty && acceptFeed(book.rawId))
        .toList();
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) =>
      searchItunes(keyword, page: page);

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final urls = List<String>.from(featuredFeeds)
      ..removeWhere((String feed) => !acceptFeed(feed));
    if (category.trim().isNotEmpty && category != '中文播客') {
      final searched = await search(category, page: page);
      if (searched.isNotEmpty) return searched;
    }
    return booksFromFeeds(urls);
  }

  /// 逐个 feed 容错加载：坏 feed（404 / 解析失败）跳过，其余照常返回。
  /// 只有全部 feed 都失败时才抛出最后一个错误，便于上层提示「源不可用」。
  Future<List<Book>> booksFromFeeds(List<String> feedUrls) async {
    final books = <Book>[];
    Object? lastError;
    StackTrace? lastStackTrace;
    for (final feedUrl in feedUrls) {
      try {
        books.add(await bookFromFeed(feedUrl));
      } catch (error, stackTrace) {
        lastError = error;
        lastStackTrace = stackTrace;
      }
    }
    if (books.isEmpty && lastError != null) {
      Error.throwWithStackTrace(
        lastError,
        lastStackTrace ?? StackTrace.current,
      );
    }
    return books;
  }

  Future<Book> bookFromFeed(String feedUrl) async {
    final raw = await _http.getText(Uri.parse(feedUrl));
    final RssFeed feed;
    try {
      feed = RssParser.parse(raw, feedUrl: feedUrl);
    } on FormatException catch (error) {
      throw Exception('播客 RSS 解析失败（$feedUrl）：${error.message}');
    }
    final chapters = feed.episodes.map((RssEpisode episode) {
      return Chapter(
        id: episode.id.isEmpty ? episode.enclosure : episode.id,
        title: episode.title,
        url: episode.enclosure.isEmpty ? episode.link : episode.enclosure,
        duration: episode.duration.isEmpty
            ? null
            : Duration(seconds: int.tryParse(episode.duration) ?? 0),
        extra: <String, dynamic>{
          'enclosure': episode.enclosure,
          'link': episode.link,
          'description': episode.description,
          'pubDate': episode.pubDate,
        },
      );
    }).toList();

    return Book.create(
      sourceId: id,
      rawId: feedUrl,
      title: feed.title,
      author: feed.link,
      coverUrl: feed.image,
      description: feed.description,
      sourceUrl: feed.link.isEmpty ? feedUrl : feed.link,
      category: '播客',
      chapters: chapters,
      extra: <String, dynamic>{'feedUrl': feedUrl},
    );
  }

  @override
  Future<Book> detail(Book book) async {
    final feedUrl = '${book.extra['feedUrl'] ?? book.rawId}';
    if (book.chapters.isNotEmpty) return book;
    return bookFromFeed(feedUrl);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    // extra['enclosure'] 可能是空串，空串要当作缺失继续回退。
    final candidates = <String>[
      '${chapter.extra['enclosure'] ?? ''}',
      chapter.url ?? '',
      '${chapter.extra['url'] ?? ''}',
    ];
    final url = candidates
        .map((String value) => value.trim())
        .firstWhere((String value) => value.isNotEmpty, orElse: () => '');
    if (url.isEmpty) {
      throw Exception('该章节没有可播放的音频地址：RSS 里 enclosure/link 均为空');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: TextUtils.fixUrl(url),
      mimeType: 'audio/mpeg',
    );
  }

  @override
  Future<Book?> importLink(String input) async {
    final url = TextUtils.extractUrl(input);
    if (url == null) return null;
    final lower = url.toLowerCase();
    if (!(lower.endsWith('.xml') || lower.contains('feed'))) return null;
    return bookFromFeed(url);
  }
}

/// 喜马拉雅创作者主动公开的 RSS 源，只读取 feed，不抓会员内容。
class XimalayaRssSource extends PodcastSource {
  @override
  String get id => 'ximalaya_rss';

  @override
  String get name => '喜马拉雅公开 RSS';

  @override
  String get description => '只接入创作者公开的 .xml RSS，不抓会员或加密内容。';

  @override
  bool acceptFeed(String feedUrl) => feedUrl.contains('ximalaya.com');

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final results = await searchItunes('喜马拉雅 $keyword', page: page);
    return results.where((Book book) => acceptFeed(book.rawId)).toList();
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    return <Book>[
      await bookFromFeed('http://www.ximalaya.com/album/53368855.xml'),
    ];
  }
}

/// 小宇宙播客公开 RSS。
class XiaoyuzhouSource extends PodcastSource {
  @override
  String get id => 'xiaoyuzhou';

  @override
  String get name => '小宇宙播客';

  @override
  String get description => '读取小宇宙创作者公开的 feed.xyzfm.space RSS。';

  @override
  bool acceptFeed(String feedUrl) => feedUrl.contains('xyzfm.space');

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final results = await searchItunes('小宇宙 $keyword', page: page);
    return results.where((Book book) => acceptFeed(book.rawId)).toList();
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final feeds = PodcastSource.featuredFeeds
        .where((String feed) => acceptFeed(feed))
        .toList();
    return booksFromFeeds(feeds);
  }
}
