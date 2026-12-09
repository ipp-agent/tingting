import 'dart:convert';

import 'package:xml/xml.dart' as xml;

import '../models.dart';
import '../services/http_client.dart';
import 'source.dart';

/// 用 WebDAV PROPFIND 把 NAS / 网盘里的音频目录变成书。
class WebDavSource extends ContentSource {
  WebDavSource({AppHttpClient? httpClient})
      : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;
  SourceContext _context = const SourceContext();

  static const Set<String> audioExtensions = <String>{
    'mp3', 'm4a', 'aac', 'wma', 'ogg', 'oga', 'flac', 'opus', 'wav', 'mp4',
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
    final document = xml.XmlDocument.parse(response.body);
    final grouped = <String, List<Chapter>>{};
    final names = <String, String>{};

    for (final node in document.findAllElements('response')) {
      final hrefText = _text(node, 'href');
      if (hrefText.isEmpty) continue;
      final audioUrl = base.resolve(Uri.decodeFull(hrefText)).toString();
      final path = Uri.parse(audioUrl).path;
      final segment = path.split('/').where((String s) => s.isNotEmpty).toList();
      if (segment.isEmpty) continue;
      final name = Uri.decodeFull(segment.last);
      final extension = name.contains('.') ? name.split('.').last.toLowerCase() : '';
      if (!audioExtensions.contains(extension)) continue;

      final folder = segment.length > 1
          ? Uri.decodeFull(segment[segment.length - 2])
          : 'WebDAV 音频';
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
      grouped.putIfAbsent(folder, () => <Chapter>[]).add(chapter);
      names[folder] = folder;
    }

    return grouped.entries.map((MapEntry<String, List<Chapter>> entry) {
      final chapters = entry.value
        ..sort((Chapter a, Chapter b) => a.title.compareTo(b.title));
      return Book.create(
        sourceId: id,
        rawId: entry.key,
        title: names[entry.key] ?? entry.key,
        author: 'WebDAV',
        sourceUrl: _context.webdavUrl,
        category: '本地音频',
        chapters: chapters,
      );
    }).toList();
  }

  static String _text(xml.XmlElement parent, String localName) {
    for (final element in parent.descendants.whereType<xml.XmlElement>()) {
      if (element.name.local == localName) return element.text.trim();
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
        .where((Book book) =>
            book.title.toLowerCase().contains(query) ||
            book.chapters.any(
                (Chapter c) => c.title.toLowerCase().contains(query)))
        .toList();
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final url = chapter.url ?? '';
    if (url.isEmpty) throw Exception('WebDAV 章节没有地址');
    return Playable(kind: PlayableKind.audio, url: url, headers: _authHeaders);
  }
}
