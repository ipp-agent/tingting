import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart' as xml;

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// PROPFIND 响应中的一条资源记录，供单账号和多账号源复用。
class WebDavEntry {
  const WebDavEntry({
    required this.uri,
    required this.displayName,
    required this.contentLength,
    required this.lastModified,
    required this.isCollection,
  });

  final Uri uri;
  final String displayName;
  final String contentLength;
  final String lastModified;
  final bool isCollection;
}

/// WebDAV URI 和路径处理。所有路径比较都使用编码后的 URI path，显示时才解码。
class WebDavPath {
  const WebDavPath._();

  static String normalize(String path) {
    var value = path;
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static Uri asDirectory(Uri uri) {
    if (uri.path.isEmpty || uri.path.endsWith('/')) return uri;
    return uri.replace(path: '${uri.path}/');
  }

  /// 把账号根目录拼到 WebDAV 服务地址下；前导斜杠不会跳到站点根目录。
  static Uri resolveRoot(Uri base, String rootPath) {
    final Uri rootBase = asDirectory(base);
    final String relative = rootPath
        .trim()
        .split('/')
        .where((String segment) => segment.isNotEmpty)
        .join('/');
    if (relative.isEmpty) return rootBase;
    return asDirectory(rootBase.resolve('$relative/'));
  }

  /// 返回 entry 相对 base 的片段；越出账号根目录时返回 null。
  static List<String>? relativeSegments(Uri base, Uri entry) {
    if (base.scheme != entry.scheme ||
        base.host != entry.host ||
        base.port != entry.port) {
      return null;
    }
    final String basePath = normalize(base.path);
    final String entryPath = normalize(entry.path);
    if (entryPath == basePath) return <String>[];
    final String prefix = basePath.isEmpty ? '/' : '$basePath/';
    if (!entryPath.startsWith(prefix)) return null;
    return entryPath
        .substring(prefix.length)
        .split('/')
        .where((String segment) => segment.isNotEmpty)
        .toList();
  }

  static String resourceKey(Uri uri) {
    final String port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}$port'
        '${normalize(uri.path)}';
  }

  static String decodeSegment(String value) {
    try {
      return Uri.decodeFull(value);
    } catch (_) {
      return value;
    }
  }
}

/// 可复用的 WebDAV XML 解析器，不依赖账号或 UI 状态。
class WebDavXml {
  const WebDavXml._();

  static List<WebDavEntry> parse(String body, {required Uri base}) {
    xml.XmlDocument document;
    try {
      document = xml.XmlDocument.parse(body);
    } on FormatException catch (error) {
      throw Exception('WebDAV 返回的 XML 无法解析：${error.message}');
    }
    final List<WebDavEntry> entries = <WebDavEntry>[];
    for (final xml.XmlElement node
        in document.descendants.whereType<xml.XmlElement>()) {
      if (node.name.local != 'response') continue;
      try {
        final String href = _text(node, 'href');
        if (href.isEmpty) continue;
        // href 已是合法 URI 引用，不能先 decodeFull，否则 # ? % 会被误解析。
        final Uri uri = base.resolve(href);
        entries.add(
          WebDavEntry(
            uri: uri,
            displayName: _text(node, 'displayname'),
            contentLength: _text(node, 'getcontentlength'),
            lastModified: _text(node, 'getlastmodified'),
            isCollection: href.endsWith('/') || _isCollection(node),
          ),
        );
      } catch (_) {
        // 单条响应损坏时跳过，不影响同目录中的其他资源。
      }
    }
    return entries;
  }

  static bool _isCollection(xml.XmlElement node) {
    for (final xml.XmlElement element
        in node.descendants.whereType<xml.XmlElement>()) {
      if (element.name.local == 'collection') return true;
    }
    return false;
  }

  static String _text(xml.XmlElement parent, String localName) {
    for (final xml.XmlElement element
        in parent.descendants.whereType<xml.XmlElement>()) {
      if (element.name.local == localName) return element.innerText.trim();
    }
    return '';
  }
}

/// 用 WebDAV PROPFIND 把 NAS / 网盘里的音频目录变成书。
class WebDavSource extends ContentSource {
  @override
  String get group => '本地与网盘';

  @override
  bool get isPersonalResource => true;

  WebDavSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;
  SourceContext _context = const SourceContext();

  static const int recursiveDepthLimit = 8;
  static const int recursiveEntryLimit = 2000;
  static const int recursiveDirectoryLimit = 500;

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
    final String token = base64Encode(
      utf8.encode('${_context.webdavUser}:${_context.webdavPassword}'),
    );
    return <String, String>{'Authorization': 'Basic $token'};
  }

  Uri get _baseUri {
    final String value = _context.webdavUrl.trim();
    if (value.isEmpty) throw StateError('WebDAV 地址为空');
    return WebDavPath.asDirectory(Uri.parse(value));
  }

  Future<List<Book>> _load() async {
    if (_context.webdavUrl.trim().isEmpty) return <Book>[];
    final Uri base = _baseUri;
    final List<WebDavEntry> entries = await _listEntries(base);
    final Map<String, List<Chapter>> grouped = <String, List<Chapter>>{};
    final Map<String, String> titles = <String, String>{};

    for (final WebDavEntry entry in entries) {
      if (entry.isCollection) continue;
      try {
        final List<String>? segments = WebDavPath.relativeSegments(
          base,
          entry.uri,
        );
        if (segments == null || segments.isEmpty) continue;
        final String name = WebDavPath.decodeSegment(segments.last);
        final int dot = name.lastIndexOf('.');
        if (dot < 0) continue;
        final String extension = name.substring(dot + 1).toLowerCase();
        if (!audioExtensions.contains(extension)) continue;

        final List<String> parentSegments = segments.sublist(
          0,
          segments.length - 1,
        );
        final String folderId = parentSegments.isEmpty
            ? '.'
            : parentSegments.join('/');
        final String folderName = parentSegments.isEmpty
            ? 'WebDAV 音频'
            : WebDavPath.decodeSegment(parentSegments.last);
        final String audioUrl = entry.uri.toString();
        final Chapter chapter = Chapter(
          id: audioUrl,
          title: entry.displayName.isEmpty ? name : entry.displayName,
          url: audioUrl,
          extra: <String, dynamic>{
            'size': entry.contentLength,
            'modified': entry.lastModified,
          },
        );
        grouped.putIfAbsent(folderId, () => <Chapter>[]).add(chapter);
        titles[folderId] = folderName;
      } catch (_) {
        // 单个 PROPFIND 条目异常时跳过，不影响其他音频。
      }
    }

    return grouped.entries.map((MapEntry<String, List<Chapter>> entry) {
      final List<Chapter> chapters = entry.value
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

  Future<List<WebDavEntry>> _listEntries(Uri base) async {
    final response = await _propfind(base, 'infinity');
    if (_isMultiStatus(response.statusCode)) {
      return WebDavXml.parse(response.body, base: base);
    }
    if (!_mayRejectInfinity(response.statusCode)) {
      throw Exception('WebDAV 返回 HTTP ${response.statusCode}');
    }
    return _listRecursively(base);
  }

  Future<List<WebDavEntry>> _listRecursively(Uri base) async {
    final List<_PendingDirectory> pending = <_PendingDirectory>[
      _PendingDirectory(base, 0),
    ];
    final Set<String> visitedDirectories = <String>{
      WebDavPath.resourceKey(base),
    };
    final Set<String> visitedResources = <String>{};
    final List<WebDavEntry> audioEntries = <WebDavEntry>[];
    var entryCount = 0;
    var pendingIndex = 0;

    while (pendingIndex < pending.length && entryCount < recursiveEntryLimit) {
      final _PendingDirectory current = pending[pendingIndex++];
      final response = await _propfind(current.uri, '1');
      if (!_isMultiStatus(response.statusCode)) {
        throw Exception('WebDAV 返回 HTTP ${response.statusCode}');
      }
      final List<WebDavEntry> entries = WebDavXml.parse(
        response.body,
        base: current.uri,
      );
      for (final WebDavEntry entry in entries) {
        if (WebDavPath.resourceKey(entry.uri) ==
            WebDavPath.resourceKey(current.uri)) {
          continue;
        }
        if (!visitedResources.add(WebDavPath.resourceKey(entry.uri))) continue;
        entryCount++;
        if (entryCount > recursiveEntryLimit) break;
        final List<String>? segments = WebDavPath.relativeSegments(
          base,
          entry.uri,
        );
        if (segments == null || segments.isEmpty) continue;
        if (entry.isCollection) {
          if (current.depth >= recursiveDepthLimit ||
              visitedDirectories.length >= recursiveDirectoryLimit) {
            continue;
          }
          final Uri directory = WebDavPath.asDirectory(entry.uri);
          if (visitedDirectories.add(WebDavPath.resourceKey(directory))) {
            pending.add(_PendingDirectory(directory, current.depth + 1));
          }
          continue;
        }
        final String name = WebDavPath.decodeSegment(segments.last);
        final int dot = name.lastIndexOf('.');
        if (dot >= 0 &&
            audioExtensions.contains(name.substring(dot + 1).toLowerCase())) {
          audioEntries.add(entry);
        }
      }
    }
    return audioEntries;
  }

  Future<http.Response> _propfind(Uri uri, String depth) {
    return _http.request(
      'PROPFIND',
      uri,
      extraHeaders: <String, String>{
        ..._authHeaders,
        'Depth': depth,
        'Content-Type': 'application/xml; charset=utf-8',
      },
    );
  }

  static bool _isMultiStatus(int statusCode) =>
      statusCode == 207 || statusCode == 200;

  static bool _mayRejectInfinity(int statusCode) => const <int>{
    400,
    403,
    405,
    409,
    412,
    415,
    422,
    500,
    501,
  }.contains(statusCode);

  /// 保存账号前使用：只有指定根目录的 PROPFIND 成功才返回。
  Future<void> testConnection() async {
    final response = await _propfind(_baseUri, '0');
    if (!_isMultiStatus(response.statusCode)) {
      throw Exception('WebDAV 返回 HTTP ${response.statusCode}');
    }
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) => _load();

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim().toLowerCase();
    final List<Book> books = await _load();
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
    final String url = chapter.url ?? '';
    if (url.isEmpty) throw Exception('WebDAV 章节没有地址');
    return Playable(kind: PlayableKind.audio, url: url, headers: _authHeaders);
  }
}

class _PendingDirectory {
  const _PendingDirectory(this.uri, this.depth);

  final Uri uri;
  final int depth;
}
