import 'dart:convert';

import '../models.dart';
import '../services/http_client.dart';
import 'source.dart';

/// Internet Archive（archive.org）数据源。
///
/// - 搜索 / 分类：`advancedsearch.php`（无需鉴权）；
/// - 目录：`metadata/{identifier}`，从文件列表里挑 MP3 作为章节；
/// - 播放：`https://archive.org/download/{id}/{file}` 直链，可缓存。
///
/// 条目覆盖 LibriVox 有声书、Old Time Radio 老电台等公有领域音频。
class ArchiveSource extends ContentSource {
  ArchiveSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  @override
  String get id => 'archive';

  @override
  String get name => 'Internet Archive';

  @override
  String get description => '公版有声书、老电台与历史录音的公有领域馆藏';

  @override
  String get group => '在线内容';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => const <String>['有声书', '老电台', '历史录音'];

  static const String _host = 'https://archive.org';

  static const Map<String, String> _categoryQueries = <String, String>{
    '有声书': 'collection:librivoxaudio',
    '老电台': 'mediatype:audio AND subject:"Old Time Radio"',
    '历史录音': 'mediatype:audio AND collection:audio_music',
  };

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = '$keyword AND mediatype:audio';
    return _search(query, '搜索：$keyword', page);
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String? query = _categoryQueries[category];
    if (query == null) return const <Book>[];
    return _search(query, category, page);
  }

  Future<List<Book>> _search(String query, String category, int page) async {
    final Uri uri = Uri.parse(
      '$_host/advancedsearch.php?q=${Uri.encodeQueryComponent(query)}'
      '&fl%5B%5D=identifier&fl%5B%5D=title&fl%5B%5D=creator&fl%5B%5D=description'
      '&rows=20&page=$page&output=json',
    );
    final String body = await _http.getText(uri);
    final dynamic decoded = jsonDecode(body);
    final List<dynamic> docs = _path(decoded, <Object>['response', 'docs']);
    final List<Book> books = <Book>[];
    for (final dynamic doc in docs) {
      if (doc is! Map<String, dynamic>) continue;
      final Book? book = _bookFrom(doc, category);
      if (book != null) books.add(book);
    }
    return books;
  }

  Book? _bookFrom(Map<String, dynamic> doc, String category) {
    final String identifier = (doc['identifier'] ?? '').toString();
    final String title = _firstOf(doc['title']);
    if (identifier.isEmpty || title.isEmpty) return null;
    return Book.create(
      sourceId: id,
      rawId: identifier,
      title: title,
      author: _firstOf(doc['creator']),
      coverUrl: '$_host/services/img/$identifier',
      description: _firstOf(doc['description'], maxLength: 160),
      category: category,
    );
  }

  @override
  Future<Book> detail(Book book) async {
    final Uri uri = Uri.parse('$_host/metadata/${book.rawId}');
    final String body = await _http.getText(uri);
    final dynamic decoded = jsonDecode(body);

    final Map<String, dynamic> metadata = _mapOf(decoded['metadata']);
    final List<dynamic> files = _listOf(decoded['files']);

    // 同一文件常有 VBR / 128Kbps / Ogg 多份，只挑一种 MP3 格式，避免重复章节。
    const String preferred = 'VBR MP3';
    final List<Map<String, dynamic>> mp3 = <Map<String, dynamic>>[
      for (final dynamic raw in files)
        if (raw is Map<String, dynamic> &&
            (raw['format']?.toString().contains('MP3') ?? false))
          raw,
    ];
    final String chosenFormat =
        mp3.any((Map<String, dynamic> file) => file['format'] == preferred)
        ? preferred
        : (mp3.isEmpty ? '' : mp3.first['format'].toString());
    final List<Map<String, dynamic>> chosen =
        mp3
            .where(
              (Map<String, dynamic> file) => file['format'] == chosenFormat,
            )
            .toList()
          ..sort(
            (Map<String, dynamic> a, Map<String, dynamic> b) =>
                (a['name'] ?? '').toString().compareTo(
                  (b['name'] ?? '').toString(),
                ),
          );

    final List<Chapter> chapters = <Chapter>[
      for (final Map<String, dynamic> file in chosen)
        Chapter(
          id: file['name'].toString(),
          title: _chapterTitle(file['name'].toString()),
          url:
              '$_host/download/${book.rawId}/${Uri.encodeFull(file['name'].toString())}',
          duration: _parseLength(file['length']?.toString()),
        ),
    ];

    return book.copyWith(
      title: _firstOf(metadata['title'], fallback: book.title),
      author: _firstOf(metadata['creator'], fallback: book.author),
      description: _firstOf(
        metadata['description'],
        fallback: book.description,
      ),
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    return Playable(kind: PlayableKind.audio, url: chapter.url ?? '');
  }

  String _chapterTitle(String fileName) {
    final String base = fileName.split('/').last;
    return base
        .replaceFirst(RegExp(r'\.mp3$', caseSensitive: false), '')
        .replaceAll('_', ' ');
  }

  /// `length` 可能是「2738.55」（秒）或「45:38」（分:秒）。
  Duration? _parseLength(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    if (raw.contains(':')) {
      final List<String> parts = raw.split(':');
      if (parts.length == 2) {
        return Duration(
          minutes: int.tryParse(parts[0]) ?? 0,
          seconds: int.tryParse(parts[1]) ?? 0,
        );
      }
      return null;
    }
    final double? seconds = double.tryParse(raw);
    return seconds == null ? null : Duration(seconds: seconds.round());
  }

  String _firstOf(dynamic value, {String fallback = '', int maxLength = 200}) {
    String result;
    if (value is List) {
      result = value.isEmpty ? '' : value.first.toString();
    } else {
      result = value?.toString() ?? '';
    }
    // IA 的描述常带 HTML 标记，展示前去掉并折叠空白。
    result = result
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (result.length > maxLength) {
      result = '${result.substring(0, maxLength)}…';
    }
    return result.isEmpty ? fallback : result;
  }

  List<dynamic> _listOf(dynamic value) =>
      value is List ? value : const <dynamic>[];

  Map<String, dynamic> _mapOf(dynamic value) =>
      value is Map<String, dynamic> ? value : <String, dynamic>{};

  List<dynamic> _path(dynamic root, List<Object> keys) {
    dynamic current = root;
    for (final Object key in keys) {
      if (current is! Map<String, dynamic>) return const <dynamic>[];
      current = current[key];
    }
    return _listOf(current);
  }
}
