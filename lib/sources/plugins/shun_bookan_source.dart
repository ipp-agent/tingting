import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunBookanSource extends ContentSource {
  ShunBookanSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _instance = '25304';
  static const String _api = 'https://api.bookan.com.cn';
  static const Map<String, int> _bookCategories = <String, int>{
    '经典必读': 1314,
    '国学经典': 1320,
    '文学文艺': 1306,
    '少年读物': 1305,
    '儿童文学': 1304,
    '心理哲学': 1310,
    '育儿心经': 1309,
    '家庭健康': 1311,
    '青春励志': 1307,
    '历史小说': 1312,
    '商业财经': 1315,
    '科技科普': 1313,
    '故事会': 1303,
    '红色岁月': 1316,
    '社会观察': 1318,
    '音乐戏曲': 1317,
    '相声评书': 1319,
  };
  static const Map<String, int> _albumCategories = <String, int>{
    '健康养生': 4,
    '休闲娱乐': 5,
    '财经科技': 6,
    '广播节目': 7,
    '人文社科': 8,
    '少儿学堂': 9,
    '文史军事': 10,
    '投资理财': 11,
    '亲子教育': 12,
    '时尚生活': 13,
    '汽车知识': 14,
    '发展创业': 15,
    '婚恋情感': 16,
    '自我提升': 17,
    '商业资讯': 18,
    '新闻热点': 19,
  };

  final AppHttpClient _http;

  @override
  String get id => 'shun_bookan';

  @override
  String get name => '博看有声';

  @override
  String get description => '图书馆数字资源目录，支持搜索、分类和专辑章节。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => <String>[
    ..._bookCategories.keys.map((String value) => '图书 · $value'),
    ..._albumCategories.keys.map((String value) => '专辑 · $value'),
  ];

  Uri _listUri(String type, int category, int page) =>
      Uri.parse('$_api/voice/$type/list').replace(
        queryParameters: <String, String>{
          'instance_id': _instance,
          'page': '$page',
          'category_id': '$category',
          'num': '24',
        },
      );

  Uri _searchUri(String type, String keyword, int page) =>
      Uri.parse('https://es.bookan.com.cn/api/v3/voice/$type').replace(
        queryParameters: <String, String>{
          'instanceId': _instance,
          'keyword': keyword,
          'pageNum': '$page',
          'limitNum': '20',
        },
      );

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final int targetPage = page < 1 ? 1 : page;
    final List<List<Map<String, dynamic>>> responses =
        await Future.wait<List<Map<String, dynamic>>>(
          <String>['book', 'album'].map((String type) async {
            final Map<String, dynamic> json = await _http.getJson(
              _searchUri(type, query, targetPage),
            );
            return _items(_path(json, 'data.list'));
          }),
        );
    return _books(
      responses.expand((List<Map<String, dynamic>> items) => items),
    );
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String selected = category.trim();
    if (selected.isEmpty) {
      return catalog(category: categories.first, page: page);
    }
    final bool isBook = selected.startsWith('图书 · ');
    final Map<String, int> categoryMap = isBook
        ? _bookCategories
        : _albumCategories;
    final String categoryName = selected.replaceFirst(
      isBook ? '图书 · ' : '专辑 · ',
      '',
    );
    final int? categoryId = categoryMap[categoryName];
    if (categoryId == null) throw Exception('$name 不支持分类：$selected');
    final Map<String, dynamic> json = await _http.getJson(
      _listUri(isBook ? 'book' : 'album', categoryId, page < 1 ? 1 : page),
    );
    return _books(_items(_path(json, 'data.list')));
  }

  @override
  Future<Book> detail(Book book) async {
    final String bookId = book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl;
    final List<Chapter> chapters = <Chapter>[];
    int page = 1;
    int lastPage = 1;
    do {
      final Uri uri = Uri.parse('$_api/voice/album/units').replace(
        queryParameters: <String, String>{
          'album_id': bookId,
          'page': '$page',
          'num': '20',
          'order': '1',
        },
      );
      final Map<String, dynamic> json = await _http.getJson(uri);
      final dynamic data = _path(json, 'data');
      lastPage = _integer(_path(data, 'last_page'), fallback: 1);
      for (final Map<String, dynamic> item in _items(_path(data, 'list'))) {
        final String title = _string(item['title']);
        final String audioUrl = _string(item['file']);
        if (title.isEmpty || audioUrl.isEmpty) continue;
        chapters.add(Chapter(id: audioUrl, title: title, url: audioUrl));
      }
      page++;
    } while (page <= lastPage);
    if (chapters.isEmpty) throw Exception('$name 没有解析到章节');
    return book.copyWith(chapters: chapters);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String url = chapter.url ?? '';
    final Uri? uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw Exception('$name 章节音频地址无效');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: uri.toString(),
      mimeType: 'audio/mpeg',
    );
  }

  Book _book(Map<String, dynamic> item) {
    final String rawId = _string(item['id']);
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: _string(item['name']),
      coverUrl: _string(item['cover']),
      sourceUrl: rawId,
    );
  }

  List<Book> _books(Iterable<Map<String, dynamic>> items) {
    return items
        .map(_book)
        .where((Book book) => book.rawId.isNotEmpty && book.title.isNotEmpty)
        .toList(growable: false);
  }

  static dynamic _path(dynamic value, String path) {
    dynamic current = value;
    for (final String segment in path.split('.')) {
      if (current is Map<dynamic, dynamic>) {
        current = current[segment];
      } else {
        return null;
      }
    }
    return current;
  }

  static List<Map<String, dynamic>> _items(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (Map<dynamic, dynamic> item) => item.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>('$key', value),
          ),
        )
        .toList();
  }

  static String _string(Object? value) => value == null ? '' : '$value'.trim();

  static int _integer(Object? value, {required int fallback}) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? fallback;
  }
}
