import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../../models.dart';
import '../../services/http_client.dart';
import '../source.dart';

class ShunTingshuwangSource extends ContentSource {
  ShunTingshuwangSource({AppHttpClient? httpClient})
    : _http = httpClient ?? AppHttpClient();

  static const String _site = 'https://m.tingshuwang.cc/';
  static const Map<String, String> _categoryPaths = <String, String>{
    '全部': '',
    '连载': 'lianzai/',
    '完结': 'wanjie/',
    '玄幻武侠': 'xuanhuanwuxia/',
    '恐怖悬疑': 'kongbuxuanyi/',
    '都市言情': 'dushiyanqing/',
    '职场商战': 'zhichangshangzhan/',
    '推理小说': 'tuilixiaoshuo/',
    '军事历史': 'junshilishi/',
    '网游竞技': 'wangyoujingji/',
    '综艺娱乐': 'zongyiyule/',
  };

  final AppHttpClient _http;

  @override
  String get id => 'shun_tingshuwang';

  @override
  String get name => '听书网';

  @override
  String get description => '有声小说目录、章节与公开音频直链。';

  @override
  String get group => '听书';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => true;

  @override
  bool get supportsImport => false;

  @override
  List<String> get categories => _categoryPaths.keys.toList(growable: false);

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    final String query = keyword.trim();
    if (query.isEmpty || page > 1) return <Book>[];
    final Uri uri = Uri.parse(_site).resolve(
      'so/${Uri.encodeComponent(query)}/',
    );
    return _parseBooks(html_parser.parse(await _get(uri)), uri);
  }

  @override
  Future<List<Book>> catalog({String category = '', int page = 1}) async {
    final String categoryName = category.trim().isEmpty
        ? _categoryPaths.keys.first
        : category.trim();
    final String? path = _categoryPaths[categoryName];
    if (path == null) throw Exception('$name 不支持分类：$categoryName');
    final int targetPage = page < 1 ? 1 : page;
    Uri uri = Uri.parse('$_site/book/${path}index.html');
    for (int currentPage = 1; currentPage < targetPage; currentPage++) {
      final dom.Document previous = html_parser.parse(await _get(uri));
      final dom.Element? next = _nextPage(previous);
      final String href = next?.attributes['href'] ?? '';
      if (href.isEmpty) return <Book>[];
      uri = uri.resolve(href);
    }
    return _parseBooks(html_parser.parse(await _get(uri)), uri, categoryName);
  }

  List<Book> _parseBooks(
    dom.Document document,
    Uri page, [
    String category = '',
  ]) {
    final List<Book> books = <Book>[];
    final Set<String> seen = <String>{};
    for (final dom.Element item in document.querySelectorAll(
      'ul.m-book-list > li',
    )) {
      final dom.Element? link = item.querySelector('h5 a[href]');
      final String title = link?.text.trim() ?? '';
      final String href = link?.attributes['href'] ?? '';
      if (title.isEmpty || href.isEmpty) continue;
      final Uri bookUri = page.resolve(href);
      if (!seen.add(bookUri.toString())) continue;
      final String image =
          item.querySelector('.cover img')?.attributes['src'] ?? '';
      books.add(
        Book.create(
          sourceId: id,
          rawId: bookUri.toString(),
          title: title,
          author: item.querySelector('.author a')?.text.trim() ?? '',
          coverUrl: image.isEmpty ? '' : page.resolve(image).toString(),
          description: item.querySelector('p.intro')?.text.trim() ?? '',
          sourceUrl: bookUri.toString(),
          category: category,
        ),
      );
    }
    return books;
  }

  dom.Element? _nextPage(dom.Document document) {
    for (final dom.Element link in document.querySelectorAll(
      '.mpages a.next[href]',
    )) {
      return link;
    }
    return null;
  }

  @override
  Future<Book> detail(Book book) async {
    final Uri uri = Uri.parse(
      book.sourceUrl.isEmpty ? book.rawId : book.sourceUrl,
    );
    final dom.Document document = html_parser.parse(await _get(uri));
    final String title =
        document.querySelector('h1.bookname')?.text.trim() ?? book.title;
    final List<Chapter> chapters = <Chapter>[];
    for (final dom.Element anchor in document.querySelectorAll(
      'ul.chapter-list-data > li > a[href]',
    )) {
      final String href = anchor.attributes['href'] ?? '';
      if (href.isEmpty) continue;
      String chapterTitle = anchor.text.trim();
      if (title.isNotEmpty && chapterTitle.startsWith(title)) {
        chapterTitle = chapterTitle.substring(title.length).trim();
      }
      final Uri chapterUri = uri.resolve(href);
      chapters.add(
        Chapter(
          id: chapterUri.toString(),
          title: chapterTitle.isEmpty ? anchor.text.trim() : chapterTitle,
          url: chapterUri.toString(),
        ),
      );
    }
    chapters.sort((Chapter a, Chapter b) {
      return _chapterNumber(a).compareTo(_chapterNumber(b));
    });
    if (chapters.isEmpty) throw Exception('$name 没有解析到章节');
    final String cover =
        document.querySelector('.book-details .cover img')?.attributes['src'] ??
        '';
    final String intro =
        document.querySelector('.book-intro')?.text.trim() ?? '';
    return book.copyWith(
      title: title,
      author: document.querySelector('.book-details .author a')?.text.trim(),
      coverUrl: cover.isEmpty ? null : uri.resolve(cover).toString(),
      description: intro,
      chapters: chapters,
    );
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    final Uri uri = Uri.parse(chapter.url ?? '');
    final String html = await _get(uri);
    final Match? audioMatch = RegExp(
      r'''videourl\s*:\s*['"]([^'"]*)['"]''',
      caseSensitive: false,
    ).firstMatch(html);
    final Match? typeMatch = RegExp(
      r'''videotype\s*:\s*['"]([^'"]*)['"]''',
      caseSensitive: false,
    ).firstMatch(html);
    final String audioUrl = audioMatch?.group(1)?.trim() ?? '';
    final Uri? audioUri = Uri.tryParse(audioUrl);
    if (audioUri == null ||
        !audioUri.hasScheme ||
        (audioUri.scheme != 'http' && audioUri.scheme != 'https') ||
        typeMatch?.group(1)?.toLowerCase() == 'tc') {
      throw Exception('$name 这一集没有提供可直接播放的音频');
    }
    return Playable(
      kind: PlayableKind.audio,
      url: audioUri.toString(),
      mimeType: 'audio/mpeg',
      headers: <String, String>{'Referer': _site},
    );
  }

  Future<String> _get(Uri uri) async {
    return _http.getText(
      uri,
      extraHeaders: <String, String>{'Referer': _site},
    );
  }

  static int _chapterNumber(Chapter chapter) {
    final Match? match = RegExp(r'/(\d+)\.html(?:$|[?#])').firstMatch(
      chapter.url ?? '',
    );
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }
}
