import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunTingyouSource extends ContentSource {
  ShunTingyouSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient(),
      _session = _newSession();

  static const String _site = 'https://tingyou.fm';
  static const String _api = 'https://api-preview.toulaopao.cc/api';
  static const Map<String, String> _ranks = <String, String>{
    '最新': 'latest',
    '热门': 'hot',
    '推荐': 'recommend',
    '连载': 'serial',
  };

  final AppHttpClient _http;
  final String _session;

  @override
  String get id => 'shun_tingyou';

  @override
  String get name => '听友听书';

  @override
  String get description => '听友听书公开搜索、推荐目录与章节播放。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => _ranks.keys.toList(growable: false);

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty) return <Book>[];
    final Map<String, dynamic> json = await _request(
      'search',
      body: <String, dynamic>{'keyword': query, 'page': page < 1 ? 1 : page},
    );
    return _books(_list(json['results']));
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String selected = category.trim().isEmpty
        ? _ranks.keys.first
        : category.trim();
    final String? section = _ranks[selected];
    if (section == null) throw Exception('$name 不支持分类：$selected');
    final Map<String, dynamic> json = await _request(
      'rank?section=$section&page=${page < 1 ? 1 : page}',
    );
    return _books(_list(json['items']));
  }

  @override
  Future<Book> detail(Book book) async {
    final Match? match = RegExp(r'/album/(\d+)').firstMatch(book.sourceUrl);
    final String albumId = match?.group(1) ?? book.rawId;
    if (albumId.isEmpty) throw Exception('$name 专辑编号无效');
    final Map<String, dynamic> album = await _request('album/$albumId');
    if (album['available'] == false) throw Exception('$name 这本书已下架');
    final Map<String, dynamic> response = await _request('chapters/$albumId');
    final List<Chapter> chapters = <Chapter>[];
    for (final Map<String, dynamic> item in _list(response['chapters'])) {
      final String title = _string(item['title']);
      final String index = _string(item['index']);
      if (title.isEmpty || index.isEmpty) continue;
      chapters.add(
        Chapter(
          id: index,
          title: title,
          url: '$_site/listening/album/$albumId#$index',
        ),
      );
    }
    if (chapters.isEmpty) throw Exception('$name 没有解析到章节');
    return book.copyWith(
      title: _string(album['title']).isEmpty
          ? book.title
          : _string(album['title']),
      author: _string(album['author']),
      description: _string(
        album['intro'] ?? album['description'] ?? album['synopsis'],
      ),
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Match? match = RegExp(
      r'/album/(\d+)#(\d+)$',
    ).firstMatch(chapter.url ?? '');
    if (match == null) throw Exception('$name 章节地址无效，请刷新章节列表');
    final Map<String, dynamic> json = await _request(
      'play',
      body: <String, dynamic>{
        'album_id': match.group(1),
        'chapter_idx': int.parse(match.group(2)!),
      },
    );
    final String audioUrl = _string(json['play_url']);
    final Uri? uri = Uri.tryParse(audioUrl);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw Exception(
        _string(json['detail'] ?? json['message']).isEmpty
            ? '$name 没有提供播放地址'
            : _string(json['detail'] ?? json['message']),
      );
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
          final String albumId = _string(item['id']);
          final String title = _string(item['title']);
          return Book.create(
            sourceId: id,
            rawId: albumId,
            title: title,
            author: _string(item['author']),
            coverUrl: _string(item['cover_url']),
            description: _string(
              item['intro'] ?? item['description'] ?? item['synopsis'],
            ),
            sourceUrl: '$_site/listening/album/$albumId',
          );
        })
        .where((Book book) => book.rawId.isNotEmpty && book.title.isNotEmpty)
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final Uri uri = Uri.parse('$_api/h5/listening/$path');
    final http.Response response = body == null
        ? await _http.get(uri, extraHeaders: _headers)
        : await _http.request(
            'POST',
            uri,
            extraHeaders: <String, String>{
              ..._headers,
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          );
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
    if (decoded['error'] != null &&
        decoded['error'] != false &&
        decoded['error'] != 0) {
      throw Exception(
        _string(decoded['message']).isEmpty
            ? '$name 接口返回错误'
            : _string(decoded['message']),
      );
    }
    return decoded;
  }

  Map<String, String> get _headers => <String, String>{
    'Origin': _site,
    'Referer': '$_site/',
    'Accept': 'application/json',
    'x-listening-session': _session,
    'x-listening-timezone': 'Asia/Shanghai',
  };

  static String _newSession() {
    final Random random = Random.secure();
    final List<int> bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final String hex = bytes
        .map((int value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static List<Map<String, dynamic>> _list(Object? value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value
        .whereType<Map<dynamic, dynamic>>()
        .map(_map)
        .toList(growable: false);
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map<dynamic, dynamic>) return <String, dynamic>{};
    return value.map(
      (dynamic key, dynamic item) => MapEntry<String, dynamic>('$key', item),
    );
  }

  static String _string(Object? value) => value == null ? '' : '$value'.trim();
}
