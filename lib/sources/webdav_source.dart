import 'dart:convert';

import 'package:xml/xml.dart' as xml;

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 用 WebDAV PROPFIND 把 NAS / 网盘里的音频目录变成书。
class WebDavSource extends ContentSource {
  @override
  String get group => '本地与网盘';

  WebDavSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;
  SourceContext _context = const SourceContext();

  static const Set<String> audioExtensions = <String>{
    'mp3',
    'm4a',
    'aac',
    'wma',
    'ogg',
    'oga',
    'flac',
    'opus',
    'wav',
    'mp4',
  };

  @override
  String get id => 'webdav';

  @override
  String get name => 'WebDAV / NAS';

  @override
  String get description => '用 WebDAV 地址读取自己 NAS 或网盘里的音频，每个目录算一本书。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  void configure(SourceContext context) {
    _context = context;
  }

  Map<String, String> get _authHeaders {
    if (_context.webdavUser.isEmpty && _context.webdavPassword.isEmpty) {
      return <String, String>{};
    }
    final token = base64Encode(
      utf8.encode('${_context.webdavUser}:${_context.webdavPassword}'),
    );
    return <String, String>{'Authorization': 'Basic $token'};
  }

  Future<List<Book>> _load() async {
    if (_context.webdavUrl.trim().isEmpty) return <Book>[];
    final base = Uri.parse(_context.webdavUrl.trim());
    final response = await _http.request(
      'PROPFIND',
      base,
      extraHeaders: <String, String>{
        ..._authHeaders,
        'Depth': 'infinity',
        'Content-Type': 'application/xml; charset=utf-8',
      },
    );
    if (response.statusCode != 207 && response.statusCode != 200) {
      throw Exception('WebDAV 返回 HTTP ${response.statusCode}');
    }
    xml.XmlDocument document;
    try {
      document = xml.XmlDocument.parse(response.body);
    } on FormatException catch (error) {
      throw Exception('WebDAV 返回的 XML 无法解析：${error.message}');
    }
    final basePath = _normalizePath(base.path);
    final grouped = <String, List<Chapter>>{};
    final titles = <String, String>{};

    for (final node in document.findAllElements('response')) {
      try {
        final hrefText = _text(node, 'href');
        if (hrefText.isEmpty) continue;
        // href 本身已是合法 URI 引用，原样交给 resolve；
        // 先 decodeFull 会把含 # ? % 空格的文件名解析错，甚至抛 FormatException。
        final entryUri = base.resolve(hrefText);
        final audioUrl = entryUri.toString();
        var relativePath = _normalizePath(entryUri.path);
        if (basePath.isNotEmpty &&
            (relativePath == basePath ||
                relativePath.startsWith('$basePath/'))) {
          relativePath = relativePath.substring(basePath.length);
        }
        final segments = relativePath
            .split('/')
            .where((String segment) => segment.isNotEmpty)
            .toList();
        if (segments.isEmpty) continue;

        final name = _decodeSegment(segments.last);
        final dot = name.lastIndexOf('.');
        if (dot < 0) continue;
        final extension = name.substring(dot + 1).toLowerCase();
        if (!audioExtensions.contains(extension)) continue;

        // 一级子目录是一本书；rawId 用完整相对路径，避免不同父目录同名子目录串书。
        final parentSegments = segments.sublist(0, segments.length - 1);
        final folderId = parentSegments.isEmpty
            ? '.'
            : parentSegments.join('/');
        final folderName = parentSegments.isEmpty
            ? 'WebDAV 音频'
            : _decodeSegment(parentSegments.last);

        final displayName = _text(node, 'displayname');
        final chapter = Chapter(
          id: audioUrl,
          title: displayName.isEmpty ? name : displayName,
          url: audioUrl,
          extra: <String, dynamic>{
            'size': _text(node, 'getcontentlength'),
            'modified': _text(node, 'getlastmodified'),
          },
        );
        grouped.putIfAbsent(folderId, () => <Chapter>[]).add(chapter);
        titles[folderId] = folderName;
      } catch (_) {
        // 单个 PROPFIND 条目异常时跳过，不影响其他音频。
      }
    }

    return grouped.entries.map((MapEntry<String, List<Chapter>> entry) {
      final chapters = entry.value
        ..sort(
          (Chapter a, Chapter b) => TextUtils.naturalCompare(a.title, b.title),
        );
      return Book.create(
        sourceId: id,
        rawId: entry.key,
        title: titles[entry.key] ?? entry.key,
        author: 'WebDAV',
        sourceUrl: _context.webdavUrl,
        category: '本地音频',
        chapters: chapters,
      );
    }).toList();
  }

  /// 去掉末尾的 `/`，便于计算相对路径前缀。
  static String _normalizePath(String path) {
    var value = path;
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static String _decodeSegment(String value) {
    try {
      return Uri.decodeFull(value);
    } catch (_) {
      return value;
    }
  }

  static String _text(xml.XmlElement parent, String localName) {
    for (final element in parent.descendants.whereType<xml.XmlElement>()) {
      if (element.name.local == localName) return element.innerText.trim();
    }
    return '';
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) => _load();

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final query = keyword.trim().toLowerCase();
    final books = await _load();
    if (query.isEmpty) return books;
    return books
        .where(
          (Book book) =>
              book.title.toLowerCase().contains(query) ||
              book.chapters.any(
                (Chapter c) => c.title.toLowerCase().contains(query),
              ),
        )
        .toList();
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final url = chapter.url ?? '';
    if (url.isEmpty) throw Exception('WebDAV 章节没有地址');
    return Playable(kind: PlayableKind.audio, url: url, headers: _authHeaders);
  }
}
