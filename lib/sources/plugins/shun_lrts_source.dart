import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunLrtsSource extends ContentSource {
  ShunLrtsSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://m.lrts.me';
  static const int _pageSize = 50;

  final AppHttpClient _http;

  @override
  String get id => 'shun_lrts';

  @override
  String get name => '懒人听书';

  @override
  String get description => '搜索、链接导入和免费章节播放；需登录的付费章节暂不支持。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => false;

  @override
  bool get supportsImport => true;

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final Map<String, dynamic> response = await _json(
      Uri.parse('$_site/ajax/search').replace(
        queryParameters: <String, String>{
          'keyWord': query,
          'pageSize': '40',
          'pageNum': '${page < 1 ? 1 : page}',
          'searchOption': '1',
        },
      ),
    );
    final Map<String, dynamic> data = _map(
      _map(response['data'])['bookResult'],
    );
    return _list(data['list']).map(_book).whereType<Book>().toList();
  }

  @override
  Future<Book?> importLink(String input) async {
    final String? bookId = _bookId(input);
    if (bookId == null) return null;
    return _makeBook(bookId, <String, dynamic>{'name': '懒人听书 $bookId'});
  }

  @override
  Future<Book> detail(Book book) async {
    final String bookId =
        _bookId(book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl) ??
        (throw Exception('$name 书籍地址无效'));
    final Map<String, dynamic> infoResponse = await _json(
      Uri.parse(
        '$_site/ajax/getBookInfo',
      ).replace(queryParameters: <String, String>{'id': bookId}),
    );
    final Map<String, dynamic> info = infoResponse;
    final List<Chapter> chapters = <Chapter>[];
    int totalSections = 0;
    for (int page = 1; page <= 100; page++) {
      final Map<String, dynamic> menu = await _json(
        Uri.parse('$_site/ajax/getBookMenu').replace(
          queryParameters: <String, String>{
            'bookId': bookId,
            'pageNum': '$page',
            'pageSize': '$_pageSize',
            'sortType': '0',
          },
        ),
      );
      final List<Map<String, dynamic>> tracks = _list(menu['list']);
      if (page == 1) {
        totalSections = _integer(menu['sections'], fallback: tracks.length);
      }
      if (tracks.isEmpty) break;
      chapters.addAll(
        tracks.map((Map<String, dynamic> track) {
          final String sectionId = _string(track['section']);
          final String trackId = _string(track['id']);
          if (sectionId.isEmpty || trackId.isEmpty) return null;
          final bool free = _integer(track['payType']) == 0;
          return Chapter(
            id: '$bookId:$trackId',
            title: _string(track['name']).trim().isEmpty
                ? '第 ${chapters.length + 1} 集'
                : _string(track['name']).trim(),
            url: 'lrts:$bookId:$trackId:$sectionId',
            extra: <String, dynamic>{
              'bookId': bookId,
              'trackId': trackId,
              'section': sectionId,
              'isFree': free,
            },
          );
        }).whereType<Chapter>(),
      );
      if (tracks.length < _pageSize || chapters.length >= totalSections) break;
    }
    final String description = _string(
      _map(_first(info['extraInfos']))['content'],
    );
    return book.copyWith(
      title: _string(info['name']).trim().isEmpty
          ? book.title
          : _string(info['name']).trim(),
      author: _string(info['author']),
      coverUrl: _cover(_string(info['bestCover'])).isEmpty
          ? book.coverUrl
          : _cover(_string(info['bestCover'])),
      description: description.isEmpty ? book.description : description,
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Map<String, dynamic> extra = chapter.extra;
    if (extra['isFree'] != true) {
      throw Exception('$name 该章节需要账号或付费，当前适配不支持登录播放');
    }
    final String bookId = _string(extra['bookId']);
    final String section = _string(extra['section']);
    if (bookId.isEmpty || section.isEmpty) {
      throw Exception('$name 章节地址无效，请刷新章节列表');
    }
    final Uri uri = Uri.parse('$_site/ajax/getPlayPath').replace(
      queryParameters: <String, String>{
        'entityId': bookId,
        'entityType': '3',
        'opType': '1',
        'sections': '[$section]',
        'type': '0',
      },
    );
    final Map<String, dynamic> response = await _json(uri);
    final String audioUrl = _string(_first(response['list'])['path']);
    final Uri? audio = Uri.tryParse(audioUrl);
    if (audio == null ||
        (audio.scheme != 'http' && audio.scheme != 'https') ||
        audio.host.isEmpty) {
      final String message = _string(response['msg']);
      throw Exception('$name 无法取得免费音频${message.isEmpty ? '' : '：$message'}');
    }
    return Playable(kind: PlayableKind.audio, url: audio.toString());
  }

  Book? _book(Map<String, dynamic> item) {
    final String bookId = _string(item['id']);
    if (bookId.isEmpty || _string(item['name']).trim().isEmpty) return null;
    return _makeBook(bookId, item);
  }

  Book _makeBook(String bookId, Map<String, dynamic> item) {
    final String cover = _cover(_string(item['cover']));
    final String url = '$_site?$bookId';
    return Book.create(
      sourceId: id,
      rawId: bookId,
      title: _bookTitle(item),
      author: _string(item['author']),
      coverUrl: cover,
      description: _description(item),
      sourceUrl: url,
      category: _string(item['tags']),
    );
  }

  String? _bookId(String input) {
    final String value = input.trim();
    final Match? query = RegExp(r'\?(\d+)(?:&|$)').firstMatch(value);
    if (query != null) return query.group(1);
    final Match? path = RegExp(r'/book/(\d+)(?:/|$)').firstMatch(value);
    if (path != null) return path.group(1);
    if (RegExp(r'^\d+$').hasMatch(value)) return value;
    return null;
  }

  Future<Map<String, dynamic>> _json(Uri uri) async {
    final Map<String, dynamic> response = await _http.getJson(
      uri,
      extraHeaders: <String, String>{'Referer': '$_site/'},
    );
    final String status = _string(response['status']);
    if (status.startsWith('n')) {
      final String message = _string(response['msg']);
      throw Exception('$name：${message.isEmpty ? '接口返回错误' : message}');
    }
    return response;
  }

  static String _bookTitle(Map<String, dynamic> item) {
    final String title = _string(item['name']);
    final String tags = _string(item['tags']);
    if (tags.contains('VIP')) return '[VIP] $title';
    if (tags.contains('精品')) return '[精品] $title';
    return title;
  }

  static String _description(Map<String, dynamic> item) {
    final String recommendation = _string(item['recReason']);
    if (recommendation.isNotEmpty && recommendation != 'null') {
      return recommendation;
    }
    return _string(item['desc']);
  }

  static String _cover(String cover) {
    if (cover.isEmpty || cover.contains('180')) return cover;
    final int dot = cover.lastIndexOf('.');
    return dot > 0
        ? '${cover.substring(0, dot)}_180x254${cover.substring(dot)}'
        : cover;
  }

  static dynamic _first(dynamic value) =>
      value is List && value.isNotEmpty ? value.first : null;

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map<dynamic, dynamic>
      ? Map<String, dynamic>.from(value)
      : <String, dynamic>{};

  static List<Map<String, dynamic>> _list(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.whereType<Map<dynamic, dynamic>>().map(_map).toList();
  }

  static String _string(dynamic value) => value?.toString() ?? '';

  static int _integer(dynamic value, {int fallback = 0}) =>
      int.tryParse(_string(value)) ?? fallback;
}
