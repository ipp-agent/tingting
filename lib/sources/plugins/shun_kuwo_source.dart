import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunKuwoSource extends ContentSource {
  ShunKuwoSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _searchApi =
      'http://tingshu.kuwo.cn/tingshu/api/search/Search';
  static const String _filterApi =
      'http://tingshu.kuwo.cn/tingshu/api/filter/albums';
  static const String _rankingApi =
      'http://tingshu.kuwo.cn/tingshu/api/page/boutique/getBoutiqueData';
  static const String _albumInfoApi = 'https://search.kuwo.cn/r.s';
  static const String _playApi = 'https://mobi.kuwo.cn/mobi.s';
  static const Map<String, (int, int)> _categories = <String, (int, int)>{
    '都市传说': (2, 42),
    '玄幻奇幻': (2, 44),
    '悬疑推理': (2, 45),
    '现代言情': (2, 41),
    '武侠仙侠': (2, 48),
    '穿越架空': (2, 52),
    '经典小说': (2, 64),
    '青春校园': (2, 55),
    '历史军事': (2, 56),
    '科幻竞技': (2, 57),
    '古代言情': (2, 207),
    '能力提升': (4, 82),
    '人文艺术': (4, 77),
    '国学文化': (4, 78),
    '成功法则': (4, 79),
    '外语精通': (4, 76),
    '养生健康': (4, 81),
    '酷我读书': (4, 211),
    '国学经典': (9, 117),
    '历史小说': (9, 181),
    '纪实档案': (9, 118),
    '历史传奇': (9, 119),
    '人物传奇': (9, 120),
    '文化讲堂': (9, 121),
    '百家讲坛': (9, 212),
  };

  final AppHttpClient _http;

  @override
  String get id => 'shun_kuwo';

  @override
  String get name => '酷我畅听';

  @override
  String get description => '酷我听书搜索、分类、章节和公开播放接口。';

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
    '小说 · 免费排行',
    ..._categories.keys.map(
      (String category) => '${_groupName(category)} · $category',
    ),
  ];

  static String _groupName(String category) {
    final (int, int) ids = _categories[category]!;
    return switch (ids.$1) {
      2 => '小说',
      4 => '成长',
      _ => '人文历史',
    };
  }

  Uri _albumInfoUri(String albumId, {required int page}) {
    return Uri.parse(_albumInfoApi).replace(
      queryParameters: <String, String>{
        'stype': 'albuminfo',
        'loginUid': '0',
        'loginSid': 'null',
        'prod': 'kwplayer_ar_9.1.7.0',
        'bkprod': 'kwbook_ar_9.1.7.0',
        'source': 'kwplayer_ar_9.1.7.0_t18.apk',
        'bksource': 'kwbook_ar_9.1.7.0_t18.apk',
        'corp': 'kuwo',
        'show_copyright_off': '1',
        'vipver': 'MUSIC_8.2.0.0_BCS17',
        'mobi': '1',
        'sortby': '3',
        'iskwbook': '1',
        'albumid': albumId,
        'pn': '${page * 200}',
        'rn': '200',
      },
    );
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final Uri uri = Uri.parse(_searchApi).replace(
      queryParameters: <String, String>{
        'rn': '10',
        'type': 'album',
        'version': '8.5.6.1',
        'wd': query,
        'pn': '${page < 1 ? 1 : page}',
        'kweexVersion': '1.0.2',
      },
    );
    final Map<String, dynamic> data = _map((await _json(uri))['data']);
    return _books(_list(data['data']));
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String selected = category.trim().isEmpty
        ? categories.first
        : category.trim();
    final int targetPage = page < 1 ? 1 : page;
    if (selected == '小说 · 免费排行') {
      final Uri uri = Uri.parse(_rankingApi).replace(
        queryParameters: <String, String>{
          'pt': '2',
          'rn': '100',
          'version': '8.5.6.1',
          'pn': '$targetPage',
          'kweexVersion': '1.0.2',
        },
      );
      final Map<String, dynamic> data = _map((await _json(uri))['data']);
      final List<Book> books = <Book>[];
      for (final Map<String, dynamic> item in _list(data['topDatas'])) {
        final Map<String, dynamic> album = _map(item['albums']);
        if (album.isNotEmpty) books.add(_book(album));
      }
      return books;
    }
    final String categoryName = selected.split(' · ').last;
    final (int, int)? ids = _categories[categoryName];
    if (ids == null ||
        selected != '${_groupName(categoryName)} · $categoryName') {
      throw Exception('$name 不支持分类：$selected');
    }
    final Uri uri = Uri.parse(_filterApi).replace(
      queryParameters: <String, String>{
        'sortType': 'tsScore',
        'classifyId': '${ids.$2}',
        'rn': '20',
        'categoryId': '${ids.$1}',
        'pn': '$targetPage',
        'kweexVersion': '1.0.2',
      },
    );
    final Map<String, dynamic> data = _map((await _json(uri))['data']);
    return _books(_list(data['data']));
  }

  @override
  Future<Book> detail(Book book) async {
    final Match? match = RegExp(
      r'[?&]albumid=(\d+)',
    ).firstMatch(book.sourceUrl);
    final String albumId = match?.group(1) ?? book.rawId;
    if (albumId.isEmpty) throw Exception('$name 专辑编号无效');
    final List<Chapter> chapters = <Chapter>[];
    for (int page = 0; page < 100; page++) {
      final Map<String, dynamic> data = _map(
        (await _json(_albumInfoUri(albumId, page: page)))['data'],
      );
      final List<Map<String, dynamic>> tracks = _list(data['musiclist']);
      if (tracks.isEmpty) break;
      for (final Map<String, dynamic> track in tracks) {
        final String title = _string(track['name']);
        final String rid = _string(
          track['musicrid'],
        ).replaceFirst('MUSIC_', '');
        if (title.isEmpty || rid.isEmpty) continue;
        final String url = 'kuwo:$rid';
        chapters.add(Chapter(id: url, title: title, url: url));
      }
      if (tracks.length < 200) break;
    }
    if (chapters.isEmpty) throw Exception('$name 没有解析到章节');
    return book.copyWith(chapters: chapters);
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String rid = (chapter.url ?? '').replaceFirst('kuwo:', '');
    if (rid.isEmpty || rid == chapter.url) {
      throw Exception('$name 章节地址无效，请刷新章节列表');
    }
    final Uri uri = Uri.parse(_playApi).replace(
      queryParameters: <String, String>{
        'f': 'web',
        'source': 'kwplayercar_ar_6.0.0.9_B_jiakong_vh.apk',
        'from': 'PC',
        'type': 'convert_url_with_sign',
        'br': '128kmp3',
        'rid': rid,
      },
    );
    final Map<String, dynamic> data = _map((await _json(uri))['data']);
    final String audioUrl = _string(data['url']);
    final Uri? audio = Uri.tryParse(audioUrl);
    if (audio == null ||
        (audio.scheme != 'http' && audio.scheme != 'https') ||
        audio.host.isEmpty) {
      throw Exception('$name 没有获取到播放地址（可能是付费内容）');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: audio.toString(),
      mimeType: 'audio/mpeg',
    );
  }

  List<Book> _books(List<Map<String, dynamic>> items) {
    return items
        .map(_book)
        .where((Book book) => book.rawId.isNotEmpty && book.title.isNotEmpty)
        .toList(growable: false);
  }

  Book _book(Map<String, dynamic> item) {
    final String albumId = _string(item['albumId']);
    final Uri url = _albumInfoUri(albumId, page: 0);
    return Book.create(
      sourceId: id,
      rawId: albumId,
      title: _string(item['albumName'] ?? item['name']),
      author: _string(item['artistName']),
      coverUrl: _string(item['coverImg'] ?? item['img']),
      description: _string(item['title']),
      sourceUrl: url.toString(),
    );
  }

  Future<Map<String, dynamic>> _json(Uri uri) async {
    final http.Response response = await _http.get(uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${uri.host}');
    }
    final dynamic decoded = jsonDecode(
      await _http.decodeBody(
        response.bodyBytes,
        contentType: response.headers['content-type'],
      ),
    );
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
}
