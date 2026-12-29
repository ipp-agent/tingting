import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models.dart';
import '../services/http_client.dart';
import '../services/text_utils.dart';
import 'source.dart';

/// 悦听有声书：WordPress 主题列表页 + AudioIgniter 音频列表。
///
/// 书籍 = 一篇 WordPress 文章，章节来自详情页里每个播放器的公开曲目接口
/// `https://www.ytysxs.com/?audioigniter_playlist_id=<id>`。
/// 站内搜索会要求人机验证，因此不提供搜索，只做分类浏览与链接导入。
class YtysxsSource extends ContentSource {
  YtysxsSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  final AppHttpClient _http;

  static const String _host = 'https://www.ytysxs.com';

  /// 详情页最多展开多少个播放器，避免异常页面触发大量请求。
  static const int _maxPlaylists = 20;

  static const Map<String, String> _categorySlugs = <String, String>{
    '仙俠': 'xianxia',
    '玄幻': 'xuanhuan',
    '歷史': 'lishi',
    '言情': 'yanqing',
    '都市': 'dushi',
    '靈異': 'kbly',
    '科幻': 'kehuan',
  };

  @override
  String get id => 'ytysxs';

  @override
  String get name => '悦听有声书';

  @override
  double get rating => 4.0;

  @override
  String get description => '悦听有声书的公开书库，按分类浏览；站内搜索需人机验证，不支持搜索。';

  @override
  bool get supportsSearch => false;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => true;

  @override
  List<String> get categories => _categorySlugs.keys.toList();

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String name = category.trim();
    if (name.isNotEmpty && !_categorySlugs.containsKey(name)) {
      throw Exception('悦听有声书没有这个分类：$name');
    }
    final String body = await _http.getText(
      _listUri(_categorySlugs[name] ?? '', page),
    );
    final dom.Document document = _document(body, '分类页');
    final List<Book> books = _books(document, category: name);
    if (books.isEmpty) {
      throw Exception('悦听有声书页面结构已变化：$name 分类下没有解析到书目');
    }
    return books;
  }

  Uri _listUri(String slug, int page) {
    final String base = slug.isEmpty ? '/' : '/$slug/';
    final String path = page > 1 ? '${base}page/$page/' : base;
    return Uri.parse('$_host$path');
  }

  List<Book> _books(dom.Document document, {String category = ''}) {
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final dom.Element article in document.querySelectorAll('article')) {
      final dom.Element? link =
          article.querySelector('.grid-title a[href]') ??
          article.querySelector('h2 a[href]') ??
          article.querySelector('a[href]');
      if (link == null) continue;
      final String href = _absolute(link.attributes['href'] ?? '');
      final String? rawId = _bookId(href);
      if (rawId == null || !seen.add(rawId)) continue;
      final dom.Element? image = article.querySelector('img');
      final dom.Element? tag = article.querySelector('a[rel~="category"]');
      final dom.Element? time = article.querySelector('time');
      books.add(
        Book.create(
          sourceId: id,
          rawId: rawId,
          title: link.text.trim(),
          coverUrl: _imageUrl(article, image),
          description: '',
          sourceUrl: href,
          category: tag != null && tag.text.trim().isNotEmpty
              ? tag.text.trim()
              : category,
          extra: <String, dynamic>{
            'updated': time?.attributes['datetime'] ?? '',
          },
        ),
      );
    }
    return books;
  }

  static String? _bookId(String url) {
    final Match? match = RegExp(r'/(\d+)\.html').firstMatch(url);
    return match?.group(1);
  }

  /// 封面可能写在 `<img>` 上，也可能只写在懒加载容器的 `data-src` 上。
  static String _imageUrl(dom.Element article, dom.Element? image) {
    final String raw =
        (image?.attributes['data-src'] ??
                image?.attributes['data-original'] ??
                image?.attributes['src'] ??
                article.querySelector('[data-src]')?.attributes['data-src'] ??
                '')
            .trim();
    return TextUtils.fixUrl(raw);
  }

  @override
  Future<Book> detail(Book book) async {
    final String url = book.sourceUrl.isNotEmpty
        ? book.sourceUrl
        : '$_host/${book.rawId}.html';
    final String body = await _http.getText(_uri(url));
    final dom.Document document = _document(body, '详情页');

    final List<String> playlists = <String>[];
    for (final dom.Element node in document.querySelectorAll(
      '[data-tracks-url]',
    )) {
      final String value = (node.attributes['data-tracks-url'] ?? '').trim();
      if (value.isEmpty || playlists.contains(value)) continue;
      playlists.add(value);
    }

    final List<Chapter> chapters = <Chapter>[];
    final Set<String> seen = <String>{};
    for (final String playlist in playlists.take(_maxPlaylists)) {
      final List<dynamic> tracks = await _http.getJsonList(_uri(playlist));
      for (final dynamic raw in tracks) {
        if (raw is! Map<dynamic, dynamic>) continue;
        final String audio = '${raw['audio'] ?? ''}'.trim();
        if (audio.isEmpty || !seen.add(audio)) continue;
        final String title = '${raw['title'] ?? ''}'.trim();
        chapters.add(
          Chapter(
            id: audio,
            title: title.isEmpty ? audio : title,
            url: TextUtils.fixUrl(audio),
            extra: <String, dynamic>{
              'artist': '${raw['subtitle'] ?? ''}'.trim(),
              'cover': TextUtils.fixUrl('${raw['cover'] ?? ''}'),
              'playlist': playlist,
            },
          ),
        );
      }
    }
    if (chapters.isEmpty) {
      throw Exception('悦听有声书详情页没有解析到章节：${book.title}');
    }
    chapters.sort(
      (Chapter a, Chapter b) => TextUtils.naturalCompare(a.title, b.title),
    );

    final String title = _text(document.querySelector('h1.entry-title'));
    final String category = _text(document.querySelector('a[rel~="category"]'));
    return book.copyWith(
      title: title.isEmpty ? book.title : title,
      author: book.author,
      coverUrl: _meta(document, 'property', 'og:image'),
      description: _meta(document, 'name', 'description'),
      category: category.isEmpty ? book.category : category,
      chapters: chapters,
    );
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
    if (url == null) return null;
    final String? rawId = _bookId(url);
    if (rawId == null || !url.contains('ytysxs.com')) return null;
    return detail(
      Book.create(
        sourceId: id,
        rawId: rawId,
        title: '悦听有声书 $rawId',
        sourceUrl: url,
      ),
    );
  }

  dom.Document _document(String body, String what) {
    if (body.trim().isEmpty) {
      throw Exception('悦听有声书$what返回了空页面');
    }
    return html_parser.parse(body);
  }

  static String _text(dom.Element? element) =>
      element == null ? '' : element.text.trim();

  static String _meta(dom.Document document, String attr, String name) {
    final dom.Element? node = document.querySelector('meta[$attr="$name"]');
    return TextUtils.fixUrl((node?.attributes['content'] ?? '').trim());
  }

  String _absolute(String href) {
    if (href.startsWith('http')) return href;
    if (href.startsWith('//')) return 'https:$href';
    if (href.startsWith('/')) return '$_host$href';
    return '$_host/$href';
  }

  Uri _uri(String value) {
    final Uri? uri = Uri.tryParse(TextUtils.fixUrl(value));
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw Exception('悦听有声书地址无效：$value');
    }
    return uri;
  }
}
