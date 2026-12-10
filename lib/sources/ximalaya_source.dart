import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 喜马拉雅公开数据源。
///
/// 只使用网页端公开的搜索 / 专辑详情 JSON 接口做「搜索、分类、目录」；
/// 音频播放跳转官方 sound 页，由喜马拉雅播放器处理版权与登录态。
/// 不抓会员 / 加密内容，不伪造签名，不绕过 VIP 限制。
class XimalayaSource extends ContentSource {
  XimalayaSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  static const String _site = 'https://www.ximalaya.com';

  @override
  String get id => 'ximalaya';

  @override
  String get name => '喜马拉雅';

  @override
  String get description => '用公开搜索/详情接口发现专辑与目录，播放跳官方页；不抓会员内容。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  /// 发现页的分类，用热门关键词走公开搜索。
  @override
  List<String> get categories => const <String>[
    '有声小说',
    '相声评书',
    '历史',
    '百科人文',
    '儿童故事',
    '健康养生',
  ];

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    if (keyword.trim().isEmpty) return <Book>[];
    final json = await _http.getJson(
      Uri.https('www.ximalaya.com', '/revision/search', <String, String>{
        'core': 'album',
        'kw': keyword.trim(),
        'page': '$page',
        'spellchecker': 'false',
        'condition': 'relation',
        'rows': '20',
      }),
      extraHeaders: <String, String>{'Referer': '$_site/'},
    );
    final response = json['data']?['result']?['response'];
    if (response is! Map) return <Book>[];
    final docs = response['docs'];
    if (docs is! List) return <Book>[];
    return docs
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> item) => _bookFromDoc(item))
        .where((Book book) => book.rawId.isNotEmpty)
        .toList();
  }

  Book _bookFromDoc(Map<String, dynamic> item) {
    final rawId = '${item['id'] ?? ''}';
    final cover = TextUtils.fixUrl('${item['cover_path'] ?? ''}');
    final tracks = item['tracks'] ?? 0;
    final isPaid = item['is_paid'] == true || item['is_paid'] == 1;
    final score = item['score'];
    final desc = TextUtils.stripHtml('${item['intro'] ?? ''}');
    final buffer = StringBuffer(desc);
    if (score != null) buffer.write('  评分 $score');
    if (isPaid) buffer.write('  [含付费]');
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: '${item['title'] ?? ''}',
      author: '${item['nickname'] ?? ''}',
      coverUrl: cover,
      description: buffer.toString(),
      sourceUrl: '$_site/album/$rawId',
      category: '${item['category_title'] ?? ''}',
      extra: <String, dynamic>{'trackCount': tracks, 'isPaid': isPaid},
    );
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final keyword = category.trim().isEmpty ? '有声小说' : category.trim();
    return search(keyword, page: page);
  }

  @override
  Future<Book> detail(Book book) async {
    if (book.chapters.isNotEmpty) return book;
    final json = await _http.getJson(
      Uri.https('www.ximalaya.com', '/revision/album', <String, dynamic>{
        'albumId': book.rawId,
      }),
      extraHeaders: <String, String>{'Referer': book.sourceUrl},
    );
    if (json['ret'] != 200) return book;
    final data = json['data'];
    if (data is! Map) return book;

    final mainInfo = data['mainInfo'];
    final tracksInfo = data['tracksInfo'];
    final List<Chapter> chapters = <Chapter>[];
    if (tracksInfo is Map && tracksInfo['tracks'] is List) {
      for (final raw
          in (tracksInfo['tracks'] as List).whereType<Map<String, dynamic>>()) {
        final trackId = '${raw['trackId'] ?? ''}';
        if (trackId.isEmpty) continue;
        final paid = raw['isPaid'] == true || raw['isPaid'] == 1;
        final index = raw['index'];
        final title = '${raw['title'] ?? '第 $index 集'}';
        chapters.add(
          Chapter(
            id: trackId,
            title: paid ? '$title [付费]' : title,
            url: '$_site/sound/$trackId',
            duration: raw['duration'] == null
                ? null
                : Duration(seconds: int.tryParse('${raw['duration']}') ?? 0),
            extra: <String, dynamic>{
              'trackId': trackId,
              'isPaid': paid,
              'officialUrl': '$_site/sound/$trackId',
            },
          ),
        );
      }
    }

    String description = book.description;
    String cover = book.coverUrl;
    if (mainInfo is Map) {
      final intro = mainInfo['richIntro'] ?? mainInfo['shortIntro'];
      if (intro != null && '$intro'.isNotEmpty) {
        description = TextUtils.stripHtml('$intro');
      }
      final c = mainInfo['cover'];
      if (c != null && '$c'.isNotEmpty) cover = TextUtils.fixUrl('$c');
    }

    return book.copyWith(
      coverUrl: cover,
      description: description,
      chapters: chapters,
      extra: <String, dynamic>{...book.extra, 'chapterCount': chapters.length},
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final url =
        '${chapter.extra['officialUrl'] ?? chapter.url ?? book.sourceUrl}';
    if (url.isEmpty) throw Exception('没有可打开的喜马拉雅链接');
    return Playable(kind: PlayableKind.external, url: url);
  }

  @override
  Future<Book?> importLink(String input) async {
    final url = TextUtils.extractUrl(input);
    if (url == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (!host.endsWith('ximalaya.com')) return null;

    String? albumId;
    final albumMatch = RegExp(r'/album/(\d+)').firstMatch(uri.path);
    if (albumMatch != null) {
      albumId = albumMatch.group(1);
    } else {
      final idParam =
          uri.queryParameters['albumId'] ?? uri.queryParameters['id'];
      if (idParam != null && RegExp(r'^\d+$').hasMatch(idParam)) {
        albumId = idParam;
      }
    }
    if (albumId == null) return null;

    final book = Book.create(
      sourceId: id,
      rawId: albumId,
      title: '喜马拉雅专辑 $albumId',
      sourceUrl: '$_site/album/$albumId',
      category: '有声书',
    );
    return detail(book);
  }
}
