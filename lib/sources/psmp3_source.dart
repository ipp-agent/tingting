import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 评书随身听：Z-BlogPHP 站点，书目按「演员」分栏。
///
/// 书目 = `/<演员>-<书名>.html`，章节来自分卷页里 APlayer 初始化脚本的
/// `audio` 数组（`name` / `artist` / `url`）。音频走 `audio.psmp3.com`，
/// 播放时需要桌面站点 Referer。站内搜索被 Cloudflare 人机验证拦截，不提供搜索。
class Psmp3Source extends ContentSource {
  Psmp3Source({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  static const String _host = 'https://www.psmp3.com';

  /// 一个书目按回数分卷，每卷一张 APlayer 列表；上限避免异常页面狂发请求。
  static const int _maxParts = 12;

  static const Map<String, String> _artistSlugs = <String, String>{
    '单田芳': 'stf',
    '袁阔成': 'ykc',
    '田连元': 'tly',
    '刘兰芳': 'llf',
    '连丽如': 'llr',
    '张少佐': 'zsz',
    '田战义': 'tzy',
  };

  static final RegExp _bookPath = RegExp(r'^/([a-z]+)-([a-z0-9]+)\.html$');
  static final RegExp _partPath = RegExp(
    r'^/([a-z]+-[a-z0-9]+)/([a-z0-9-]+)\.html$',
  );
  static final RegExp _objectPattern = RegExp(r'\{[^{}]*\}');
  static final RegExp _namePattern = RegExp(
    '''name\\s*:\\s*["']([^"']*)["']''',
  );
  static final RegExp _artistPattern = RegExp(
    '''artist\\s*:\\s*["']([^"']*)["']''',
  );
  static final RegExp _urlPattern = RegExp('''url\\s*:\\s*["']([^"']*)["']''');

  @override
  String get id => 'psmp3';

  @override
  String get name => '评书随身听';

  @override
  double get rating => 4.5;

  @override
  String get description => '评书随身听（单田芳、袁阔成等）公开书目，按演员浏览；不支持站内搜索。';

  @override
  bool get supportsSearch => false;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => _artistSlugs.keys.toList();

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String name = category.trim();
    final String? slug = _artistSlugs[name];
    if (name.isNotEmpty && slug == null) {
      throw Exception('评书随身听没有这个分类：$name');
    }
    if (slug == null) {
      // 无分类时取首页「最近更新」，从每集的分栏链接里反推书目。
      final String body = await _http.getText(
        Uri.parse(page > 1 ? '$_host/page/$page.html' : '$_host/'),
      );
      final dom.Document document = _document(body, '首页');
      final List<Book> books = _booksFromGroups(document);
      if (books.isEmpty) throw Exception('评书随身听首页结构已变化：没有解析到书目');
      return books;
    }
    final String body = await _http.getText(
      Uri.parse(page > 1 ? '$_host/$slug/$page.html' : '$_host/$slug.html'),
    );
    final dom.Document document = _document(body, '分类页');
    final List<Book> books = _booksFromNav(document);
    if (books.isEmpty) throw Exception('评书随身听「$name」下没有解析到书目');
    return books;
  }

  /// 首页每集条目里带一条书目链接（`div.fenli > a`），去重后即书目列表。
  List<Book> _booksFromGroups(dom.Document document) {
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final dom.Element anchor in document.querySelectorAll(
      '.fenli a[href]',
    )) {
      final Book? book = _book(anchor, title: anchor.text.trim());
      if (book == null || !seen.add(book.rawId)) continue;
      books.add(book);
    }
    return books;
  }

  /// 分类页顶部导航列出该演员的全部书目。
  List<Book> _booksFromNav(dom.Document document) {
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final dom.Element anchor in document.querySelectorAll(
      '.list-nav a[href]',
    )) {
      final String title = (anchor.attributes['title'] ?? '').trim();
      final Book? book = _book(anchor, title: title);
      if (book == null || !seen.add(book.rawId)) continue;
      books.add(book);
    }
    return books;
  }

  Book? _book(dom.Element anchor, {required String title}) {
    final String href = _absolute(anchor.attributes['href'] ?? '');
    final String? path = _pathOf(href);
    if (path == null) return null;
    final Match? match = _bookPath.firstMatch(path);
    if (match == null) return null;
    final String rawId = '${match.group(1)}-${match.group(2)}';
    final String artist = _artistOf(rawId);
    return Book.create(
      sourceId: id,
      rawId: rawId,
      title: title.isEmpty ? rawId : title,
      author: artist,
      sourceUrl: href,
      category: artist,
      extra: <String, dynamic>{'slug': rawId},
    );
  }

  static String _artistOf(String rawId) {
    final String prefix = rawId.split('-').first;
    for (final MapEntry<String, String> entry in _artistSlugs.entries) {
      if (entry.value == prefix) return entry.key;
    }
    return '';
  }

  @override
  Future<Book> detail(Book book) async {
    final String slug = '${book.extra['slug'] ?? book.rawId}';
    final String url = book.sourceUrl.isNotEmpty
        ? book.sourceUrl
        : '$_host/$slug.html';
    final String body = await _http.getText(_uri(url));
    final dom.Document document = _document(body, '详情页');

    final List<String> parts = <String>[];
    for (final dom.Element anchor in document.querySelectorAll('h2 a[href]')) {
      final String href = _absolute(anchor.attributes['href'] ?? '');
      final String? path = _pathOf(href);
      if (path == null) continue;
      final Match? match = _partPath.firstMatch(path);
      if (match == null || match.group(1) != slug) continue;
      if (parts.contains(href)) continue;
      parts.add(href);
    }

    final List<Chapter> chapters = <Chapter>[];
    final Set<String> seen = <String>{};
    for (final String part in parts.take(_maxParts)) {
      final String partBody = await _http.getText(_uri(part));
      for (final _Track track in _tracks(partBody)) {
        if (track.url.isEmpty || !seen.add(track.url)) continue;
        chapters.add(
          Chapter(
            id: track.url,
            title: track.name.isEmpty ? track.url : track.name,
            url: track.url,
            extra: <String, dynamic>{'artist': track.artist, 'part': part},
          ),
        );
      }
    }
    if (chapters.isEmpty) {
      throw Exception('评书随身听详情页没有解析到章节：${book.title}');
    }
    chapters.sort(
      (Chapter a, Chapter b) => TextUtils.naturalCompare(a.title, b.title),
    );

    final String title = _text(document.querySelector('.sitemap a:last-child'));
    return book.copyWith(
      title: title.isEmpty ? book.title : title,
      description: _meta(document, 'name', 'description'),
      chapters: chapters,
      extra: <String, dynamic>{
        ...book.extra,
        'slug': slug,
        'parts': parts.length,
      },
    );
  }

  /// 从分卷页的 APlayer 初始化脚本里取曲目，`audio: [{name, artist, url}]`。
  List<_Track> _tracks(String page) {
    final List<_Track> tracks = <_Track>[];
    int cursor = 0;
    while (true) {
      final int start = page.indexOf('new APlayer(', cursor);
      if (start < 0) break;
      final int end = page.indexOf('</script>', start);
      final String block = page.substring(start, end < 0 ? page.length : end);
      cursor = end < 0 ? page.length : end;
      final int listStart = block.indexOf('audio');
      final String region = listStart < 0 ? block : block.substring(listStart);
      for (final Match match in _objectPattern.allMatches(region)) {
        final String item = match.group(0) ?? '';
        final String url = TextUtils.fixUrl(
          _urlPattern.firstMatch(item)?.group(1) ?? '',
        );
        if (url.isEmpty) continue;
        tracks.add(
          _Track(
            name: (_namePattern.firstMatch(item)?.group(1) ?? '').trim(),
            artist: (_artistPattern.firstMatch(item)?.group(1) ?? '').trim(),
            url: url,
          ),
        );
      }
    }
    return tracks;
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final String url = TextUtils.fixUrl(
      '${chapter.extra['audio'] ?? chapter.url ?? ''}',
    );
    if (url.isEmpty) throw Exception('该章节没有可播放的音频地址');
    return Playable(
      kind: PlayableKind.audio,
      url: url,
      mimeType: 'audio/mpeg',
      headers: <String, String>{
        'Referer': '$_host/',
        'User-Agent': AppHttpClient.effectiveUserAgent,
      },
    );
  }

  @override
  Future<Book?> importLink(String input) async {
    final String? url = TextUtils.extractUrl(input);
    if (url == null || !url.contains('psmp3.com')) return null;
    final String? path = _pathOf(url);
    if (path == null) return null;
    final Match? book = _bookPath.firstMatch(path);
    final Match? part = _partPath.firstMatch(path);
    final String? slug = book != null
        ? '${book.group(1)}-${book.group(2)}'
        : part?.group(1);
    if (slug == null) return null;
    return detail(
      Book.create(
        sourceId: id,
        rawId: slug,
        title: slug,
        author: _artistOf(slug),
        sourceUrl: '$_host/$slug.html',
        extra: <String, dynamic>{'slug': slug},
      ),
    );
  }

  dom.Document _document(String body, String what) {
    if (body.trim().isEmpty) {
      throw Exception('评书随身听$what返回了空页面');
    }
    return html_parser.parse(body);
  }

  static String _text(dom.Element? element) =>
      element == null ? '' : element.text.trim();

  static String _meta(dom.Document document, String attr, String name) {
    final dom.Element? node = document.querySelector('meta[$attr="$name"]');
    return (node?.attributes['content'] ?? '').trim();
  }

  String _absolute(String href) {
    if (href.startsWith('http')) return href;
    if (href.startsWith('//')) return 'https:$href';
    if (href.startsWith('/')) return '$_host$href';
    return '$_host/$href';
  }

  /// 取 URL 的 path 部分，拒绝站外链接。
  String? _pathOf(String url) {
    final Uri? uri = Uri.tryParse(TextUtils.fixUrl(url));
    if (uri == null || uri.host.isEmpty) return null;
    if (!uri.host.endsWith('psmp3.com')) return null;
    return uri.path;
  }

  Uri _uri(String value) {
    final Uri? uri = Uri.tryParse(TextUtils.fixUrl(value));
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw Exception('评书随身听地址无效：$value');
    }
    return uri;
  }
}

class _Track {
  const _Track({required this.name, required this.artist, required this.url});

  final String name;
  final String artist;
  final String url;
}
