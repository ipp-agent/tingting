import 'dart:convert';

import '../../models.dart';
import '../../services/http_client.dart';
import '../../services/text_utils.dart';
import '../source.dart';

/// Native implementation of the ShunSources 心理FM source.
class ShunXinliFmSource extends ContentSource {
  ShunXinliFmSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://fm.xinli001.com';
  static const List<(String, String)> _moods = <(String, String)>[
    ('烦躁', 'fret'),
    ('悲伤', 'sad'),
    ('孤独', 'alone'),
    ('已弃疗', 'hehe'),
    ('减压', 'relax'),
    ('无奈', 'helpless'),
    ('快乐', 'happy'),
    ('感动', 'moved'),
    ('迷茫', 'confused'),
  ];
  static const List<(String, String)> _places = <(String, String)>[
    ('睡前', 'bed'),
    ('旅行', 'trip'),
    ('散步', 'walk'),
    ('坐车', 'bus'),
    ('独处', 'one'),
    ('失恋', 'miss'),
    ('失眠', 'sleepless'),
    ('无聊', 'boring'),
    ('随便', 'casual'),
  ];

  final AppHttpClient _http;
  List<Book>? _homeCache;
  DateTime? _homeCachedAt;

  @override
  String get id => 'shun_xinli_fm';

  @override
  String get name => '心理FM';

  @override
  String get description =>
      '壹心理情感电台，可搜索节目、主播并按心情或场景浏览。';

  @override
  String get group => '电台';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => <String>[
    '最新',
    '最热',
    for (final (String name, String _) in _moods) name,
    for (final (String name, String _) in _places) name,
  ];

  static String _decode(String raw) => TextUtils.stripHtml(raw)
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _pk(String url) =>
      RegExp(r'(?:pk=|/)(\d+)$').firstMatch(url)?.group(1) ?? '';

  Uri _uri(String path) => Uri.parse('$_site$path');

  Map<String, String> get _headers => <String, String>{
    'Referer': '$_site/',
    'X-Requested-With': 'XMLHttpRequest',
  };

  Future<String> _getText(String path) async {
    final String text = await _http.getText(
      _uri(path),
      extraHeaders: _headers,
    );
    if (text.contains('renderData') && text.contains('arg1')) {
      throw Exception('心理FM 当前的人机验证无法自动通过，请稍后重试');
    }
    return text;
  }

  Future<Map<String, dynamic>> _getJson(String path) async {
    final dynamic decoded = jsonDecode(await _getText(path));
    if (decoded is! Map<String, dynamic>) {
      throw Exception('心理FM 返回了无法识别的数据');
    }
    return decoded;
  }

  List<Book> _parseList(String html) {
    final RegExp pattern = RegExp(
      r'<a href="/(\d+)" data-pk="\d+" class="broadcast"><img src="([^"]*)"[^>]*></a>[\s\S]*?class="broadcast broadcast_title">([^<]*)</a>\s*<span>主播\s*([^<]*)</span>',
    );
    final Set<String> seen = <String>{};
    final List<Book> books = <Book>[];
    for (final RegExpMatch match in pattern.allMatches(html)) {
      final String pk = match.group(1)!;
      if (!seen.add(pk)) continue;
      final String cover = (match.group(2) ?? '').replaceFirst(
        RegExp(r'![0-9a-z]+$', caseSensitive: false),
        '',
      );
      books.add(
        Book.create(
          sourceId: id,
          rawId: pk,
          title: _decode(match.group(3) ?? ''),
          author: _decode(match.group(4) ?? ''),
          coverUrl: cover,
          sourceUrl: '$_site/$pk',
        ),
      );
    }
    return books;
  }

  Future<List<Book>> _home() async {
    final DateTime now = DateTime.now();
    final List<Book>? cached = _homeCache;
    final DateTime? cachedAt = _homeCachedAt;
    if (cached != null &&
        cachedAt != null &&
        now.difference(cachedAt) < const Duration(hours: 3)) {
      return cached;
    }
    final List<Book> loaded = _parseList(
      await _getText('/fragment?t=${now.millisecondsSinceEpoch}&n=lastest'),
    );
    _homeCache = loaded;
    _homeCachedAt = now;
    return loaded;
  }

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    if (page > 1 || keyword.trim().isEmpty) return <Book>[];
    return _parseList(
      await _getText('/search?q=${Uri.encodeQueryComponent(keyword.trim())}'),
    );
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String name = category.trim().isEmpty ? '最新' : category.trim();
    if (name == '最新') return (await _home()).take(20).toList();
    if (name == '最热') {
      final List<Book> all = await _home();
      final List<Book> hot = all.skip(20).toList();
      final int start = (page - 1).clamp(0, hot.length).toInt();
      final int end = (start + 30).clamp(0, hot.length).toInt();
      return hot.sublist(start, end);
    }
    (String, String)? tag;
    for (final (String tagName, String code) in <(String, String)>[
      ..._moods,
      ..._places,
    ]) {
      if (tagName == name) {
        tag = (tagName, code);
        break;
      }
    }
    if (tag == null) throw Exception('心理FM 没有这个分类：$name');
    final int currentPage = page < 1 ? 1 : page;
    final String pageValue = currentPage == 1 ? tag.$2 : '$currentPage';
    return _parseList(
      await _getText(
        '/tagshow?p=${tag.$2}&page=$pageValue&n=${Uri.encodeQueryComponent(name)}',
      ),
    );
  }

  Future<Map<String, dynamic>> _info(String pk) async {
    final Map<String, dynamic> json = await _getJson(
      '/broadcast?pk=${Uri.encodeQueryComponent(pk)}',
    );
    final dynamic data = json['data'];
    if (data is! Map<String, dynamic> ||
        '${data['id'] ?? ''}'.trim().isEmpty) {
      throw Exception('心理FM 没有找到这期节目');
    }
    return data;
  }

  static String _episodeUrl(String pk) => '$_site/broadcast?pk=$pk';

  @override
  Future<Book> detail(Book book) async {
    final String pk = _pk(book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl);
    if (pk.isEmpty) throw Exception('无法识别心理FM节目编号');
    final Map<String, dynamic> info = await _info(pk);
    final String title = _decode('${info['title'] ?? ''}');
    final List<Chapter> chapters = <Chapter>[
      Chapter(
        id: pk,
        title: title.isEmpty ? book.title : title,
        url: _episodeUrl(pk),
      ),
    ];
    final String selectionId = '${info['jingxuan_id'] ?? ''}';
    if (selectionId.isNotEmpty) {
      final Map<String, dynamic> queueJson = await _getJson(
        '/broadcast-pk-list?pk=$pk&id=${Uri.encodeQueryComponent(selectionId)}',
      );
      final dynamic queue = queueJson['data'];
      if (queue is List) {
        final List<String> ids = queue
            .map((dynamic item) => '$item')
            .where(
              (String item) =>
                  RegExp(r'^\d+$').hasMatch(item) && item != pk,
            )
            .toList();
        for (int start = 0; start < ids.length; start += 5) {
          final List<String> batch = ids.skip(start).take(5).toList();
          final List<String> texts = await Future.wait(
            batch.map((String item) => _getText('/broadcast?pk=$item')),
          );
          for (int index = 0; index < batch.length; index++) {
            try {
              final dynamic decoded = jsonDecode(texts[index]);
              final String episodeTitle = _decode(
                '${_path(decoded, 'data.title') ?? ''}',
              );
              if (episodeTitle.isNotEmpty) {
                chapters.add(
                  Chapter(
                    id: batch[index],
                    title: episodeTitle,
                    url: _episodeUrl(batch[index]),
                  ),
                );
              }
            } on FormatException {
              continue;
            }
          }
        }
      }
    }
    return book.copyWith(
      title: title.isEmpty ? book.title : title,
      author: _decode('${info['speak'] ?? ''}'),
      coverUrl: '${info['cover'] ?? ''}'.replaceFirst(
        RegExp(r'![0-9a-z]+$', caseSensitive: false),
        '',
      ),
      description: _decode('${info['content'] ?? ''}'),
      chapters: chapters,
      extra: <String, dynamic>{
        ...book.extra,
        if (chapters.length > 1) 'status': '连播 ${chapters.length} 期',
      },
    );
  }

  static dynamic _path(dynamic value, String path) {
    dynamic current = value;
    for (final String segment in path.split('.')) {
      if (current is Map) {
        current = current[segment];
      } else {
        return null;
      }
    }
    return current;
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String pk = _pk(chapter.url ?? '');
    if (pk.isEmpty) throw Exception('无法识别心理FM节目编号');
    final Map<String, dynamic> info = await _info(pk);
    String url = '${info['url'] ?? ''}'.trim();
    if (url.isEmpty) throw Exception('这期心理FM节目没有提供音频地址');
    url = url.replaceFirst(RegExp(r'^http:'), 'https:');
    return Playable(
      kind: PlayableKind.audio,
      url: url,
      headers: <String, String>{'Referer': '$_site/'},
    );
  }
}
