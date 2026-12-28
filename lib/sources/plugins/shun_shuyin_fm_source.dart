import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunShuyinFmSource extends ContentSource {
  ShunShuyinFmSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://m.mekui.com';
  static const String _api = '$_site/ecmsapi/index.php';
  static const String _key = '056a308c515e16b2fe5a5c631319339cbc60a8ee0e03d016';
  static const int _pageSize = 500;

  final AppHttpClient _http;

  @override
  String get id => 'shun_shuyin_fm';

  @override
  String get name => '书音FM';

  @override
  String get description => '书音FM 搜索、章节和公开播放接口；付费或受限章节可能无法播放。';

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
    final Map<String, dynamic> response = await _call(<String, String>{
      'act': 'search',
      'mod': 'movie',
      'keyword': query,
      'page': '${page < 1 ? 1 : page}',
      'pagesize': '20',
    });
    final Map<String, dynamic> data = _map(response['data']);
    return _list(data['list']).map(_book).whereType<Book>().toList();
  }

  @override
  Future<Book?> importLink(String input) async {
    final _BookKey? key = _parseBookKey(input);
    if (key == null) return null;
    return _book(<String, dynamic>{
      'classid': key.classId,
      'id': key.id,
      'title': '书音FM ${key.id}',
    });
  }

  @override
  Future<Book> detail(Book book) async {
    final _BookKey key =
        _parseBookKey(book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl) ??
        (throw Exception('$name 书籍地址无效'));
    final Map<String, dynamic> detailResponse = await _call(<String, String>{
      'mod': 'movie',
      'act': 'detail',
      'id': key.id,
    });
    final Map<String, dynamic> detail = _map(
      _map(detailResponse['data'])['detail'],
    );
    final Uri listUri = _uri(<String, String>{
      'mod': 'movie',
      'act': 'movielist',
      'id': key.id,
      'pagesize': '$_pageSize',
      'page': '1',
    });
    final Map<String, dynamic> firstPage = await _json(listUri);
    _checkResponse(firstPage);
    final Map<String, dynamic> pageData = _map(firstPage['data']);
    final List<Chapter> chapters = _chapters(key, pageData['moielist']);
    final int totalPages = _integer(pageData['totalpage'], fallback: 1);
    for (int page = 2; page <= totalPages; page++) {
      final Map<String, dynamic> next = await _json(
        _uri(<String, String>{
          'mod': 'movie',
          'act': 'movielist',
          'id': key.id,
          'pagesize': '$_pageSize',
          'page': '$page',
        }),
      );
      _checkResponse(next);
      chapters.addAll(_chapters(key, _map(next['data'])['moielist']));
    }
    return book.copyWith(
      title: _string(detail['title']).isEmpty
          ? book.title
          : _string(detail['title']).trim(),
      author: _string(detail['player']).isEmpty
          ? _string(detail['playadmin'])
          : _string(detail['player']),
      coverUrl: _string(detail['titlepic']).isEmpty
          ? book.coverUrl
          : _string(detail['titlepic']),
      description: _string(detail['moviesay']),
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final _BookKey key =
        _parseBookKey(chapter.url ?? '') ??
        (throw Exception('$name 章节地址无效，请刷新章节列表'));
    final String chapterId = key.chapterId ?? '';
    if (chapterId.isEmpty) throw Exception('$name 章节地址无效，请刷新章节列表');
    final int timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final String signaturePayload =
        'act=wapseries&id=${key.id}&mod=movie&movieId=$chapterId'
        '&t=$timestamp&token=$_key';
    final String signature = md5
        .convert(utf8.encode(signaturePayload))
        .toString();
    final Map<String, dynamic> response = await _call(<String, String>{
      'act': 'wapseries',
      'mod': 'movie',
      'id': key.id,
      'movieId': chapterId,
      't': '$timestamp',
      'token': signature,
    });
    final Map<String, dynamic> data = _map(response['data']);
    String audioUrl = _string(data['SeriesUrl']);
    if (audioUrl.isEmpty) {
      for (final dynamic candidate in _list(data['signed_urls'])) {
        if (candidate is String && candidate.isNotEmpty) {
          audioUrl = candidate;
          break;
        }
      }
    }
    final Uri? audio = Uri.tryParse(audioUrl);
    if (audio == null ||
        (audio.scheme != 'http' && audio.scheme != 'https') ||
        audio.host.isEmpty) {
      throw Exception('$name 没有返回可播放地址，可能需要登录或开通会员');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: audio.toString(),
      headers: <String, String>{'Referer': '$_site/'},
    );
  }

  List<Chapter> _chapters(_BookKey key, dynamic value) {
    return _list(value)
        .map((Map<String, dynamic> item) {
          final String chapterId = _string(item['id']);
          if (chapterId.isEmpty) return null;
          final String chapterUrl =
              '$_site/audio/${key.classId}-${key.id}-$chapterId.html';
          final bool free =
              _integer(item['control']) == 0 &&
              _integer(item['level']) == 0 &&
              _integer(item['ofen']) == 0;
          return Chapter(
            id: chapterUrl,
            title: _string(item['title']).trim().isEmpty
                ? '第 $chapterId 集'
                : _string(item['title']).trim(),
            url: chapterUrl,
            extra: <String, dynamic>{'isFree': free},
          );
        })
        .whereType<Chapter>()
        .toList();
  }

  Book? _book(Map<String, dynamic> item) {
    final String classId = _string(item['classid']);
    final String bookId = _string(item['id']);
    final String title = _string(item['title']).trim();
    if (classId.isEmpty || bookId.isEmpty || title.isEmpty) return null;
    final String url = '$_site/album-$classId-$bookId.html';
    return Book.create(
      sourceId: id,
      rawId: '$classId-$bookId',
      title: title,
      author: _string(item['player']),
      coverUrl: _string(item['titlepic']),
      description: _string(item['moviesay']),
      sourceUrl: url,
      category: _string(item['filetype']),
    );
  }

  _BookKey? _parseBookKey(String url) {
    final Match? match = RegExp(
      r'(?:album|audio)[-/](\d+)-(\d+)(?:-(\d+))?\.html',
    ).firstMatch(url);
    if (match == null) {
      final Match? idMatch = RegExp(r'^(\d+)-(\d+)$').firstMatch(url);
      if (idMatch == null) return null;
      return _BookKey(idMatch.group(1)!, idMatch.group(2)!);
    }
    return _BookKey(
      match.group(1)!,
      match.group(2)!,
      chapterId: match.group(3),
    );
  }

  Future<Map<String, dynamic>> _call(Map<String, String> parameters) async {
    final Map<String, dynamic> response = await _json(_uri(parameters));
    _checkResponse(response);
    return response;
  }

  Future<Map<String, dynamic>> _json(Uri uri) =>
      _http.getJson(uri, extraHeaders: <String, String>{'Referer': '$_site/'});

  Uri _uri(Map<String, String> parameters) =>
      Uri.parse(_api).replace(queryParameters: parameters);

  void _checkResponse(Map<String, dynamic> response) {
    if (_integer(response['code']) != 1) {
      final String message = _string(response['message']).isNotEmpty
          ? _string(response['message'])
          : _string(response['msg']);
      throw Exception('$name：${message.isEmpty ? '接口返回错误' : message}');
    }
  }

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

class _BookKey {
  const _BookKey(this.classId, this.id, {this.chapterId});

  final String classId;
  final String id;
  final String? chapterId;
}
