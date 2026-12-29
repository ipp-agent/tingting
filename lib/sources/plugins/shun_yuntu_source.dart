import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunYuntuSource extends ContentSource {
  ShunYuntuSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _api = 'http://open-service.yuntuys.com/api/w_ys/book/';
  static const String _wechat = 'wechat:07955551-706c-4259-9aa0-db4627dfca57';
  static const Map<String, int> _categories = <String, int>{
    '特色 · 四史专栏': 585,
    '特色 · 远读重洋': 571,
    '特色 · 听见真知': 124,
    '特色 · 豆瓣高分': 125,
    '特色 · 广播剧': 126,
    '特色 · 影视同期': 127,
    '特色 · 云图学院': 421,
    '经典文学 · 世界名著': 131,
    '经典文学 · 中国文学': 132,
    '经典文学 · 国学经典': 134,
    '经典文学 · 外国文学': 133,
    '经典文学 · 诗词散文': 135,
    '经典文学 · 人物传记': 136,
    '畅销小说 · 国风古韵': 137,
    '畅销小说 · 青春校园': 138,
    '畅销小说 · 科学幻想': 139,
    '畅销小说 · 官场商战': 140,
    '畅销小说 · 军事谍战': 141,
    '畅销小说 · 悬疑推理': 142,
    '畅销小说 · 现代都市': 143,
    '畅销小说 · 怪奇物语': 144,
    '畅销小说 · 侠义江湖': 335,
    '职场财经 · 创业学院': 148,
    '职场财经 · 职场指南': 149,
    '职场财经 · 商界大咖': 150,
    '职场财经 · 金融理财': 151,
    '少儿教育 · 儿童文学': 152,
    '少儿教育 · 童话名著': 153,
    '少儿教育 · 国学启蒙': 154,
    '少儿教育 · 儿歌故事': 155,
    '少儿教育 · 百科知识': 156,
    '少儿教育 · 亲子教育': 157,
    '文化历史 · 民俗文化': 161,
    '文化历史 · 世界之窗': 163,
    '文化历史 · 哲学思想': 164,
    '文化历史 · 古代历史': 165,
    '文化历史 · 近现代史': 166,
    '文化历史 · 世界历史': 167,
    '文化历史 · 传奇史话': 168,
    '军事 · 军事纪实': 173,
    '军事 · 战争烽火': 174,
    '军事 · 革命先驱': 176,
    '军事 · 政治领袖': 177,
    '生活 · 养生保健': 181,
    '生活 · 养颜减肥': 182,
    '生活 · 食疗课堂': 183,
    '生活 · 孕产育儿': 184,
    '生活 · 心理健康': 185,
    '生活 · 婚恋家庭': 186,
    '生活 · 心灵励志': 187,
    '生活 · 生活百科': 188,
    '生活 · 娱乐休闲': 189,
  };

  final AppHttpClient _http;

  @override
  String get id => 'shun_yuntu';

  @override
  String get name => '云图有声';

  @override
  String get description => '云图有声公开图书目录与章节音频。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => _categories.keys.toList(growable: false);

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final Uri uri =
        Uri.parse('$_api/search/$_wechat/${Uri.encodeComponent(query)}')
            .replace(
              queryParameters: <String, String>{
                'pageSize': '20',
                'pageNum': '${page < 1 ? 1 : page}',
              },
            );
    final Map<String, dynamic> data = _map((await _json(uri))['data']);
    return _books(_list(data['list']));
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String selected = category.trim().isEmpty
        ? _categories.keys.first
        : category.trim();
    final int? categoryId = _categories[selected];
    if (categoryId == null) throw Exception('$name 不支持分类：$selected');
    final Uri uri = Uri.parse('$_api/getBookListByType/$_wechat/$categoryId')
        .replace(
          queryParameters: <String, String>{
            'pageNum': '${page < 1 ? 1 : page}',
            'pageSize': '20',
          },
        );
    final Map<String, dynamic> data = _map((await _json(uri))['data']);
    return _books(_list(data['list']));
  }

  @override
  Future<Book> detail(Book book) async {
    final String bookId = book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl;
    final List<Chapter> chapters = <Chapter>[];
    int page = 1;
    int lastPage = 1;
    do {
      final Uri uri =
          Uri.parse(
            '$_api/getChapters/$_wechat/${Uri.encodeComponent(bookId)}/true/asc',
          ).replace(
            queryParameters: <String, String>{
              'pageSize': '200',
              'pageNum': '$page',
            },
          );
      final Map<String, dynamic> data = _map(
        _map((await _json(uri))['data'])['pageQuery'],
      );
      lastPage = _integer(data['totalPage'], 1);
      for (final Map<String, dynamic> item in _list(data['list'])) {
        final String title = _string(item['name']);
        final String audioUrl = _string(item['audioUrl']);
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
    final Uri? uri = Uri.tryParse(chapter.url ?? '');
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

  List<Book> _books(List<Map<String, dynamic>> items) {
    return items
        .map((Map<String, dynamic> item) {
          final String rawId = _string(item['bookId']);
          return Book.create(
            sourceId: id,
            rawId: rawId,
            title: _string(item['bookName']),
            author: _string(item['authorName']),
            coverUrl: _string(item['cover']),
            description: _string(item['summary']),
            sourceUrl: rawId,
          );
        })
        .where((Book book) => book.rawId.isNotEmpty && book.title.isNotEmpty)
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> _json(Uri uri) async {
    final http.Response response = await _http.get(uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    final String value = await _http.decodeBody(
      response.bodyBytes,
      contentType: response.headers['content-type'],
    );
    final dynamic decoded = jsonDecode(value);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('$name 返回了无效 JSON');
    }
    return decoded;
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map<dynamic, dynamic>) return <String, dynamic>{};
    return value.map(
      (dynamic key, dynamic item) => MapEntry<String, dynamic>('$key', item),
    );
  }

  static List<Map<String, dynamic>> _list(Object? value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value
        .whereType<Map<dynamic, dynamic>>()
        .map(_map)
        .toList(growable: false);
  }

  static String _string(Object? value) => value == null ? '' : '$value'.trim();

  static int _integer(Object? value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? fallback;
  }
}
